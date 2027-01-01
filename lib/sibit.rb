# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2019-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require 'ellipsized'
require 'loog'
require_relative 'sibit/base58'
require_relative 'sibit/blockchain'
require_relative 'sibit/coins'
require_relative 'sibit/firstof'
require_relative 'sibit/key'
require_relative 'sibit/script'
require_relative 'sibit/tx'
require_relative 'sibit/txbuilder'
require_relative 'sibit/version'

# Sibit main class.
#
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2019-2026 Yegor Bugayenko
# License:: MIT
class Sibit
  MIN_SATOSHI_PER_BYTE = 1

  # Constructor.
  #
  # You may provide the log you want to see the messages in. If you don't
  # provide anything, the console will be used. The object you provide
  # has to respond to the method +info+ or +puts+ in order to receive logging
  # messages.
  #
  # It is recommended to wrap the API in a RetriableProxy from
  # retriable_proxy gem and to configure it to retry on Sibit::Error:
  #
  #  RetriableProxy.for_object(api, on: Sibit::Error)
  #
  # This will help you avoid some temporary network issues.
  #
  # The +api+ argument can be an object or an array of objects. If an array
  # is provided, we will make an attempt to try them one by one, until
  # one of them succeeds.
  def initialize(log: Loog::NULL, api: Sibit::Blockchain.new(log: log))
    @log = log
    @api =
      case api
      when Array
        Sibit::FirstOf.new(api, log: log)
      else
        api
      end
  end

  # Current price of 1 BTC in USD (or another currency), float returned.
  def price(currency = 'USD')
    raise(Error, "Invalid currency #{currency.inspect}") unless /^[A-Z]{3}$/.match?(currency)
    @api.price(currency)
  end

  # Generates new Bitcoin private key and returns in Hash160 format.
  def generate
    key = Key.generate.priv
    @log.debug("Bitcoin private key generated: #{key.ellipsized(8)}...")
    key
  end

  # Creates Bitcoin address using the private key in Hash160 format.
  def create(pvt)
    raise(Error, 'Invalid private key (must be 64 hex chars)') unless /^[0-9a-f]{64}$/.match?(pvt)
    Key.new(pvt).bech32
  end

  # Gets the balance of the address, in satoshi. When +trust+ is greater
  # than zero, only UTXOs with at least that many confirmations are summed,
  # which requires the underlying API to support +utxos+.
  def balance(address, trust: 0)
    raise(Error, "Invalid address #{address.inspect}") unless /^[0-9a-zA-Z]+$/.match?(address)
    unless trust.is_a?(Integer) && !trust.negative?
      raise(Error, "Trust must be a non-negative Integer, got #{trust.inspect}")
    end
    return @api.balance(address) if trust.zero?
    @api.utxos([address]).sum { |u| (u[:confirmations] || 0) >= trust ? u[:value] : 0 }
  end

  # Get the height of the block.
  def height(hash)
    raise(Error, "Invalid block hash #{hash.inspect}") unless /^[0-9a-f]{64}$/.match?(hash)
    @api.height(hash)
  end

  # Get the hash of the next block.
  def next_of(hash)
    raise(Error, "Invalid block hash #{hash.inspect}") unless /^[0-9a-f]{64}$/.match?(hash)
    @api.next_of(hash)
  end

  # Get recommended fees, in satoshi per byte. The method returns
  # a hash: { S: 12, M: 45, L: 100, XL: 200 }
  def fees
    @api.fees
  end

  # Sends a payment and returns the transaction hash.
  #
  # If the payment can't be signed (the key is wrong, for example) or the
  # previous transaction is not found, or there is a network error, or
  # any other reason, you will get an exception. You may retry, but only
  # while no earlier attempt could have reached the network: inputs are
  # selected deterministically, so an immediate retry rebuilds a conflicting
  # transaction that the network rejects as a double-spend. Once an earlier
  # attempt might have confirmed, the wallet holds a fresh set of UTXOs and
  # a blind retry may pay the target twice; check the target address (or the
  # previous transaction hash) before re-sending.
  #
  # If there are more than 1000 UTXOs in the address where you are trying
  # to send bitcoins from, this method won't be helpful.
  #
  # +amount+: the amount either in satoshis or ending with 'BTC', like '0.7BTC'
  # +fee+: the miners fee in satoshis (as integer) or S/M/X/XL as a string
  # +sources+: the list of private bitcoin keys where the coins are now
  # +target+: the target address to send to
  # +change+: the address where the change has to be sent to
  # +network+: optional network override (:mainnet, :testnet, :regtest)
  # +price+: optional BTC price in USD (skips API fetch if provided)
  def pay(
    amount, fee, sources, target, change, skip_utxo: [], network: nil, base58: false,
    price: nil, trust: 0
  )
    unless amount.is_a?(Integer) || amount.is_a?(String)
      raise(Error, "The amount #{amount.inspect} must be Integer or String")
    end
    raise(Error, 'The amount must be positive') if amount.is_a?(Integer) && amount.negative?
    raise(Error, 'The sources must be an Array') unless sources.is_a?(Array)
    raise(Error, 'The target must be a String') unless target.is_a?(String)
    raise(Error, 'The change must be a String') unless change.is_a?(String)
    unless trust.is_a?(Integer) && !trust.negative?
      raise(Error, "Trust must be a non-negative Integer, got #{trust.inspect}")
    end
    p = price || price('USD')
    keys =
      sources.map do |k|
        raise(Error, 'Each source private key must be a String') unless k.is_a?(String)
        wif = /^[5KLc][1-9A-HJ-NP-Za-km-z]{50,51}$/.match?(k)
        unless /^[0-9a-f]{64}$/i.match?(k) || wif
          raise(Error, "Invalid private key format: #{k.inspect.ellipsized(8)}")
        end
        Key.new(k, network: network)
      end
    network = keys.first&.network || :mainnet
    sources =
      keys.to_h do |k|
        pub =
          if base58
            k.base58
          else
            k.bech32
          end
        @log.debug("Private key #{k.priv.ellipsized(8).inspect} is public as #{pub}:")
        [pub, k]
      end
    satoshi = satoshi(amount)
    builder = TxBuilder.new(network)
    unspent = 0
    size = 100
    utxos = @api.utxos(sources.keys).sort_by { |u| [u[:hash], u[:index]] }
    @log.debug("#{utxos.count} UTXOs found, these will be used (value/confirmations at tx_hash):")
    utxos.each do |utxo|
      if skip_utxo.include?(utxo[:hash])
        @log.debug("UTXO skipped: #{utxo[:hash]}")
        next
      end
      unless utxo[:confirmations]&.positive?
        @log.debug("UTXO with no confirmations: #{utxo[:hash]}")
        next
      end
      if utxo[:confirmations] < trust
        @log.debug("UTXO below trust=#{trust} (#{utxo[:confirmations]} conf): #{utxo[:hash]}")
        next
      end
      unspent += utxo[:value]
      builder.input do |i|
        i.prev_out(utxo[:hash])
        i.prev_out_index(utxo[:index])
        i.prev_out_script = script_hex(utxo[:script])
        i.prev_out_value(utxo[:value])
        address = Script.new(script_hex(utxo[:script])).address(network)
        k = sources[address]
        raise(Error, "UTXO arrived to #{address} is incorrect") unless k
        i.signature_key(k)
      end
      size += 180
      @log.debug("  #{num(utxo[:value], p)}/#{utxo[:confirmations]} at #{utxo[:hash]}")
      break if unspent > satoshi
    end
    if unspent < satoshi
      raise(Error, "Not enough funds to send #{num(satoshi, p)}, only #{num(unspent, p)} left")
    end
    f = mfee(fee, size)
    if f.negative?
      satoshi += f
      f = -f
    end
    raise(Error, "The fee #{f.abs} covers the entire amount") if satoshi.zero?
    raise(Error, "The fee #{f.abs} is bigger than the amount #{satoshi}") if satoshi.negative?
    builder.output(satoshi, target)
    tx = builder.tx(
      input_value: unspent,
      leave_fee: true,
      extra_fee: [f, Integer(size * MIN_SATOSHI_PER_BYTE)].max,
      change_address: change
    )
    @log.debug(
      [
        "A new Bitcoin transaction #{tx.hash} prepared:",
        "#{tx.in.count} input#{'s' if tx.in.count > 1}:",
        tx.inputs.map do |i|
          "  in: #{i.prev_out.unpack1('H*')}:#{i.prev_out_index}"
        end,
        "#{tx.out.count} output#{'s' if tx.out.count > 1}:",
        tx.outputs.map do |o|
          "  out: #{o.script_hex} / #{num(o.value, p)}"
        end,
        "Min fee: #{num(MIN_SATOSHI_PER_BYTE, p)} /byte",
        "Fee requested: #{num(f, p)} as \"#{fee}\"",
        "Fee actually paid: #{num(unspent - tx.outputs.sum(&:value), p)}",
        "Tx size: #{size} bytes",
        "Unspent: #{num(unspent, p)}",
        "Amount: #{num(satoshi, p)}",
        "Target address: #{target}",
        ("Change address: #{change}" if tx.out.count > 1)
      ].flatten.compact.join("\n")
    )
    @api.push(tx.to_payload.bth)
    tx.hash
  end

  # Gets the hash of the latest block.
  def latest
    @api.latest
  end

  # You call this method and provide a callback. You provide the hash
  # of the starting block. The method will go through the Blockchain,
  # fetch blocks and find transactions, one by one, passing them to the
  # callback provided. When finished, the method returns the hash of
  # a new block, not scanned yet or NIL if it's the end of Blockchain.
  #
  # The callback will be called with three arguments:
  # 1) Bitcoin address of the receiver, 2) transaction hash, 3) amount
  # in satoshi. The callback should return non-false if the transaction
  # found was useful.
  def scan(start, max: 4)
    raise(Error, "Invalid block hash #{start.inspect}") unless /^[0-9a-f]{64}$/.match?(start)
    raise(Error, "The max number must be above zero: #{max}") if max < 1
    block = start
    count = 0
    json = {}
    loop do
      json = @api.block(block)
      if json[:orphan]
        steps = 4
        @log.debug("Orphan block found at #{block}, moving #{steps} steps back...")
        steps.times do
          block = json[:previous]
          @log.debug("Moved back to #{block}")
          json = @api.block(block)
        end
        next
      end
      checked = 0
      outputs = 0
      json[:txns].each do |t|
        t[:outputs].each_with_index do |o, i|
          address = o[:address]
          outputs += 1
          hash = "#{t[:hash]}:#{i}"
          satoshi = o[:value]
          if yield(address, hash, satoshi)
            @log.debug("Bitcoin tx found at #{hash} for #{satoshi} sent to #{address}")
          end
        end
        checked += 1
      end
      count += 1
      @log.debug(
        "Checked #{checked} txns and #{outputs} outputs " \
        "in block #{block} (by #{json[:provider]})"
      )
      block = json[:next]
      begin
        if block.nil?
          @log.debug("The next_block is empty in #{json[:hash]}, this may be the end...")
          block = @api.next_of(json[:hash])
        end
      rescue Sibit::Error => e
        @log.debug("Failed to get the next_of(#{json[:hash]}), quitting: #{e.message}")
        break
      end
      if block.nil?
        @log.debug("The block #{json[:hash]} is definitely the end of Blockchain, we stop.")
        break
      end
      if count >= max
        @log.debug("Too many blocks (#{count}) in one go, let's get back to it next time")
        break
      end
    end
    @log.debug("Scanned from #{start} to #{json[:hash]} (#{count} blocks)")
    json[:hash]
  end

  private

  def num(satoshi, usd)
    format(
      '%<satoshi>ss/$%<dollars>0.2f',
      satoshi: satoshi.to_s.gsub(/\d(?=(...)+$)/, '\0,'),
      dollars: satoshi * usd / 100_000_000
    )
  end

  # Convert text to amount.
  def satoshi(amount)
    return amount if amount.is_a?(Integer)
    unless amount.is_a?(String)
      raise(Error, "Amount should either be a String or Integer, #{amount.class.name} provided")
    end
    return Coins.new(amount.gsub(/BTC$/, '')).satoshi if amount.end_with?('BTC')
    raise(Error, "Can't understand the amount #{amount.inspect}")
  end

  # Calculates a fee in satoshi for the transaction of the specified size.
  # The +fee+ argument could be a number in satoshi, in which case it will
  # be returned as is, or a string like "XL" or "S-", in which case the
  # fee will be calculated using the +size+ argument (which is the size
  # of the transaction in bytes).
  def mfee(fee, size)
    return fee if fee.is_a?(Integer)
    raise(Error, 'Fee should either be a String or Integer') unless fee.is_a?(String)
    mul = 1
    if fee.end_with?('+', '-')
      mul = -1 if fee.end_with?('-')
      fee = fee[0..-2]
    end
    sat = fees[fee.to_sym]
    raise(Error, "Can't understand the fee: #{fee.inspect}") if sat.nil?
    f = mul * sat * size
    @log.debug("Fee calculated as #{mul} * #{sat}s * #{size} = #{f}s")
    f
  end

  # Convert script to hex string if needed.
  def script_hex(script)
    return script if script.is_a?(String) && script.match?(/\A[0-9a-f]+\z/i)
    script.unpack1('H*')
  end
end
