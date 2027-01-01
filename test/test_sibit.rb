# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2019-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require 'json'
require 'stringio'
require 'webmock/minitest'
require_relative '../lib/sibit'
require_relative '../lib/sibit/bestof'
require_relative '../lib/sibit/blockchain'
require_relative '../lib/sibit/fake'
require_relative '../lib/sibit/firstof'
require_relative 'test__helper'

# A blockchain API that serves a fixed set of UTXOs and remembers the
# transaction pushed to it, for asserting how pay() selected its inputs.
class FakeChain
  attr_reader :pushed

  def initialize(utxos)
    @utxos = utxos
  end

  def utxos(_sources)
    @utxos
  end

  def push(hex)
    @pushed = hex
  end
end

# Sibit.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2019-2026 Yegor Bugayenko
# License:: MIT
class TestSibit < Minitest::Test
  def test_fetch_current_price
    stub_request(
      :get, 'https://blockchain.info/ticker'
    ).to_return(body: '{"USD" : {"15m" : 5160.04}}')
    price = Sibit.new.price
    refute_nil(price)
    assert_in_delta(5160.04, price, 0.001, price)
  end

  def test_accepts_provider_array
    assert_equal(4_000, Sibit.new(api: [Sibit::Fake.new]).price('USD'))
  end

  def test_tries_provider_array_in_order
    calls = []
    first = Object.new
    first.define_singleton_method(:price) do |currency|
      calls << currency
      raise(Sibit::Error, 'unavailable')
    end
    second = Object.new
    second.define_singleton_method(:price) do |currency|
      calls == ['USD'] && currency == 'USD' ? 4_000 : 0
    end
    assert_equal(4_000, Sibit.new(api: [first, second]).price('USD'))
  end

  def test_reports_empty_provider_array
    assert_raises(Sibit::Error) { Sibit.new(api: []).price('USD') }
  end

  def test_preserves_single_provider
    assert_equal(4_000, Sibit.new(api: Sibit::Fake.new).price('USD'))
  end

  def test_preserves_basic_object_provider
    provider = Class.new(BasicObject) do
      def price(_currency)
        42
      end
    end.new
    assert_equal(42, Sibit.new(api: provider).price('USD'))
  end

  def test_accepts_basic_object_provider_in_array
    provider = Class.new(BasicObject) do
      def price(_currency)
        42
      end
    end.new
    assert_equal(42, Sibit.new(api: [provider]).price('USD'))
  end

  def test_generate_key
    pkey = Sibit.new(api: Sibit::Fake.new).generate
    refute_nil(pkey)
    assert_match(/^[0-9a-f]{64}$/, pkey)
  end

  def test_generate_key_and_prints
    require('logger')
    require('stringio')
    strio = StringIO.new
    key = Sibit.new(log: Logger.new(strio), api: Sibit::Fake.new).generate
    assert_includes(strio.string, 'private key generated')
    assert_includes(strio.string, key[0..2])
    refute_includes(strio.string, key)
  end

  def test_creates_segwit_address
    sibit = Sibit.new(api: Sibit::Fake.new)
    pkey = sibit.generate
    address = sibit.create(pkey)
    refute_nil(address)
    assert_match(/^bc1q[0-9a-z]+$/, address, 'P2WPKH address must match bech32')
    assert_equal(address, sibit.create(pkey))
  end

  def test_get_balance
    stub_request(
      :get,
      'https://blockchain.info/rawaddr/1MZT1fa6y8H9UmbZV6HqKF4UY41o9MGT5f?limit=0'
    ).to_return(body: '{"final_balance": 100}')
    balance = Sibit.new.balance('1MZT1fa6y8H9UmbZV6HqKF4UY41o9MGT5f')
    assert_kind_of(Integer, balance)
    assert_equal(100, balance)
  end

  def test_get_latest_block
    stub_request(:get, 'https://blockchain.info/latestblock').to_return(
      body: '{"hash": "0000000000000538200a48202ca6340e983646ca088c7618ae82d68e0c76ef5a"}'
    )
    assert_equal(
      '0000000000000538200a48202ca6340e983646ca088c7618ae82d68e0c76ef5a',
      Sibit.new.latest
    )
  end

  def test_send_payment
    stub_request(
      :get, 'https://api.blockchain.info/mempool/fees'
    ).to_return(body: '{"regular":300,"priority":200,"limits":{"max":88}}')
    stub_request(
      :get, 'https://blockchain.info/ticker'
    ).to_return(body: '{"USD" : {"15m" : 5160.04}}')
    json = {
      unspent_outputs: [
        {
          tx_hash: 'fc8fb1a526aef220b54a66bbb3e0549bf34db4f25e1aebc3feb87e86d341e65d',
          tx_hash_big_endian: '5de641d3867eb8fec3eb1a5ef2b44df39b54e0b3bb664ab520f2ae26a5b18ffc',
          tx_output_n: 0,
          script: '0014c48a1737b35a9f9d9e3b624a910f1e22f7e80bbc',
          confirmations: 1,
          value: 100_000
        }
      ]
    }
    stub_request(
      :get,
      'https://blockchain.info/unspent?active=bc1qcj9pwdant20em83mvf9fzrc7ytm7szau5ysh9x&limit=1000'
    ).to_return(body: JSON.pretty_generate(json))
    stub_request(:post, 'https://blockchain.info/pushtx').to_return(status: 200)
    sibit = Sibit.new(api: Sibit::FirstOf.new([Sibit::Blockchain.new]))
    tx = sibit.pay(
      '0.0001BTC', 'S+',
      ['fd2333686f49d8647e1ce8d5ef39c304520b08f3c756b67068b30a3db217dcb2'],
      sibit.create(sibit.generate), sibit.create(sibit.generate)
    )
    refute_nil(tx)
    assert_operator(tx.length, :>, 30, tx)
  end

  def test_retry_with_reordered_utxos_conflicts
    src = 'fd2333686f49d8647e1ce8d5ef39c304520b08f3c756b67068b30a3db217dcb2'
    script = '0014c48a1737b35a9f9d9e3b624a910f1e22f7e80bbc'
    one = { hash: 'aa' * 32, index: 0, script: script, value: 100_000, confirmations: 6 }
    two = { hash: 'bb' * 32, index: 0, script: script, value: 100_000, confirmations: 6 }
    first = FakeChain.new([one, two])
    second = FakeChain.new([two, one])
    target = Sibit.new.create(Sibit.new.generate)
    change = Sibit.new.create(Sibit.new.generate)
    Sibit.new(api: first).pay(50_000, 1000, [src], target, change, price: 5000.0)
    Sibit.new(api: second).pay(50_000, 1000, [src], target, change, price: 5000.0)
    refute_empty(
      outpoints(first.pushed) & outpoints(second.pushed),
      'a retry with reordered UTXOs must reuse an input so the network rejects the double-spend'
    )
  end

  def test_spends_from_uncompressed_wif
    wif = '5HueCGU8rMjxEXxiPuD5BDku4MkFqeZyd4dZ1jvhTVqvbTLvyTJ'
    script = '76a914a65d1a239d4ec666643d350c7bb8fc44d288112888ac'
    utxo = { hash: 'cc' * 32, index: 0, script: script, value: 100_000, confirmations: 6 }
    chain = FakeChain.new([utxo])
    Sibit.new(api: chain).pay(
      50_000, 1000, [wif],
      'bc1qcj9pwdant20em83mvf9fzrc7ytm7szau5ysh9x',
      'bc1qmy63mjadtw8nhzl69ukdepwzsyvv4yex5qlmkd',
      base58: true, price: 5000.0
    )
    assert_includes(
      chain.pushed,
      '04d0de0aaeaefad02b8bdc8a01a1b8b11c696bd3d66a2c5f10780d95b7df42645c' \
      'd85228a6fb29940e858e7e55842ae2bd115d1ed7cc0e82d934e929c97648cb0a',
      'the input must be signed with the uncompressed public key that matches its P2PKH address'
    )
  end

  def test_send_payment_with_xl_minus_fee
    stub_request(
      :get, 'https://api.blockchain.info/mempool/fees'
    ).to_return(body: '{"regular":300,"priority":200,"limits":{"max":100}}')
    stub_request(
      :get, 'https://blockchain.info/ticker'
    ).to_return(body: '{"USD" : {"15m" : 5160.04}}')
    json = {
      unspent_outputs: [
        {
          tx_hash: 'fc8fb1a526aef220b54a66bbb3e0549bf34db4f25e1aebc3feb87e86d341e65d',
          tx_hash_big_endian: '5de641d3867eb8fec3eb1a5ef2b44df39b54e0b3bb664ab520f2ae26a5b18ffc',
          tx_output_n: 0,
          script: '0014c48a1737b35a9f9d9e3b624a910f1e22f7e80bbc',
          confirmations: 1,
          value: 100_000
        }
      ]
    }
    stub_request(
      :get,
      'https://blockchain.info/unspent?active=bc1qcj9pwdant20em83mvf9fzrc7ytm7szau5ysh9x&limit=1000'
    ).to_return(body: JSON.pretty_generate(json))
    stub_request(:post, 'https://blockchain.info/pushtx').to_return(status: 200)
    sibit = Sibit.new(api: Sibit::FirstOf.new([Sibit::Blockchain.new]))
    tx = sibit.pay(
      50_000, 'XL-',
      ['fd2333686f49d8647e1ce8d5ef39c304520b08f3c756b67068b30a3db217dcb2'],
      sibit.create(sibit.generate), sibit.create(sibit.generate)
    )
    refute_nil(tx, 'transaction hash must not be nil')
  end

  def test_fail_if_not_enough_funds
    stub_request(
      :get, 'https://blockchain.info/ticker'
    ).to_return(body: '{"USD" : {"15m" : 5160.04}}')
    stub_request(
      :get,
      'https://blockchain.info/unspent?active=bc1qcj9pwdant20em83mvf9fzrc7ytm7szau5ysh9x&limit=1000'
    ).to_return(body: JSON.pretty_generate({ unspent_outputs: [] }))
    sibit = Sibit.new(api: Sibit::Blockchain.new)
    target = sibit.create(sibit.generate)
    change = sibit.create(sibit.generate)
    assert_raises(Sibit::Error) do
      sibit.pay(
        '0.0001BTC', -5000,
        ['fd2333686f49d8647e1ce8d5ef39c304520b08f3c756b67068b30a3db217dcb2'],
        target, change
      )
    end
  end

  def test_refuses_when_funds_barely_exceed_amount
    json = {
      unspent_outputs: [
        {
          tx_hash: 'fc8fb1a526aef220b54a66bbb3e0549bf34db4f25e1aebc3feb87e86d341e65d',
          tx_hash_big_endian: '5de641d3867eb8fec3eb1a5ef2b44df39b54e0b3bb664ab520f2ae26a5b18ffc',
          tx_output_n: 0,
          script: '0014c48a1737b35a9f9d9e3b624a910f1e22f7e80bbc',
          confirmations: 1,
          value: 100_000
        }
      ]
    }
    stub_request(
      :get,
      'https://blockchain.info/unspent?active=bc1qcj9pwdant20em83mvf9fzrc7ytm7szau5ysh9x&limit=1000'
    ).to_return(body: JSON.pretty_generate(json))
    stub_request(:post, 'https://blockchain.info/pushtx').to_return(status: 200)
    sibit = Sibit.new(api: Sibit::FirstOf.new([Sibit::Blockchain.new]))
    assert_raises(Sibit::Error, 'cannot broadcast a near-zero-fee transaction') do
      sibit.pay(
        99_999, 100,
        ['fd2333686f49d8647e1ce8d5ef39c304520b08f3c756b67068b30a3db217dcb2'],
        sibit.create(sibit.generate), sibit.create(sibit.generate),
        price: 5000.0
      )
    end
  end

  def test_refuses_when_change_would_be_dust
    json = {
      unspent_outputs: [
        {
          tx_hash: 'fc8fb1a526aef220b54a66bbb3e0549bf34db4f25e1aebc3feb87e86d341e65d',
          tx_hash_big_endian: '5de641d3867eb8fec3eb1a5ef2b44df39b54e0b3bb664ab520f2ae26a5b18ffc',
          tx_output_n: 0,
          script: '0014c48a1737b35a9f9d9e3b624a910f1e22f7e80bbc',
          confirmations: 1,
          value: 100_000
        }
      ]
    }
    stub_request(
      :get,
      'https://blockchain.info/unspent?active=bc1qcj9pwdant20em83mvf9fzrc7ytm7szau5ysh9x&limit=1000'
    ).to_return(body: JSON.pretty_generate(json))
    stub_request(:post, 'https://blockchain.info/pushtx').to_return(status: 200)
    sibit = Sibit.new(api: Sibit::FirstOf.new([Sibit::Blockchain.new]))
    assert_raises(Sibit::Error, 'cannot broadcast a transaction with a dust change') do
      sibit.pay(
        99_500, 400,
        ['fd2333686f49d8647e1ce8d5ef39c304520b08f3c756b67068b30a3db217dcb2'],
        sibit.create(sibit.generate), sibit.create(sibit.generate),
        price: 5000.0
      )
    end
  end

  def test_refuses_to_sweep_when_fee_leaves_no_room
    stub_request(
      :get, 'https://api.blockchain.info/mempool/fees'
    ).to_return(body: '{"regular":6,"priority":5,"limits":{"max":10}}')
    json = {
      unspent_outputs: [
        {
          tx_hash: 'fc8fb1a526aef220b54a66bbb3e0549bf34db4f25e1aebc3feb87e86d341e65d',
          tx_hash_big_endian: '5de641d3867eb8fec3eb1a5ef2b44df39b54e0b3bb664ab520f2ae26a5b18ffc',
          tx_output_n: 0,
          script: '0014c48a1737b35a9f9d9e3b624a910f1e22f7e80bbc',
          confirmations: 1,
          value: 100_000
        }
      ]
    }
    stub_request(
      :get,
      'https://blockchain.info/unspent?active=bc1qcj9pwdant20em83mvf9fzrc7ytm7szau5ysh9x&limit=1000'
    ).to_return(body: JSON.pretty_generate(json))
    stub_request(:post, 'https://blockchain.info/pushtx').to_return(status: 200)
    sibit = Sibit.new(api: Sibit::FirstOf.new([Sibit::Blockchain.new]))
    assert_raises(Sibit::Error, 'cannot send the entire balance and still pay a fee') do
      sibit.pay(
        100_000, 'S',
        ['fd2333686f49d8647e1ce8d5ef39c304520b08f3c756b67068b30a3db217dcb2'],
        sibit.create(sibit.generate), sibit.create(sibit.generate),
        price: 5000.0
      )
    end
  end

  def test_balance_with_trust_sums_confirmed_utxos
    json = {
      unspent_outputs: [
        { tx_hash_big_endian: 'a' * 64, tx_output_n: 0, script: '', confirmations: 0, value: 11 },
        { tx_hash_big_endian: 'b' * 64, tx_output_n: 0, script: '', confirmations: 2, value: 22 },
        { tx_hash_big_endian: 'c' * 64, tx_output_n: 0, script: '', confirmations: 7, value: 44 }
      ]
    }
    stub_request(
      :get,
      'https://blockchain.info/unspent?active=1MZT1fa6y8H9UmbZV6HqKF4UY41o9MGT5f&limit=1000'
    ).to_return(body: JSON.pretty_generate(json))
    sibit = Sibit.new(api: Sibit::Blockchain.new)
    assert_equal(44, sibit.balance('1MZT1fa6y8H9UmbZV6HqKF4UY41o9MGT5f', trust: 3))
  end

  def test_balance_default_trust_uses_api_balance
    stub_request(
      :get,
      'https://blockchain.info/rawaddr/1MZT1fa6y8H9UmbZV6HqKF4UY41o9MGT5f?limit=0'
    ).to_return(body: '{"final_balance": 999}')
    assert_equal(999, Sibit.new.balance('1MZT1fa6y8H9UmbZV6HqKF4UY41o9MGT5f'))
  end

  def test_balance_rejects_negative_trust
    sibit = Sibit.new(api: Sibit::Fake.new)
    assert_raises(Sibit::Error) { sibit.balance('1MZT1fa6y8H9UmbZV6HqKF4UY41o9MGT5f', trust: -1) }
  end

  def test_send_payment_skips_utxo_below_trust
    stub_request(
      :get, 'https://api.blockchain.info/mempool/fees'
    ).to_return(body: '{"regular":300,"priority":200,"limits":{"max":88}}')
    stub_request(
      :get, 'https://blockchain.info/ticker'
    ).to_return(body: '{"USD" : {"15m" : 5160.04}}')
    json = {
      unspent_outputs: [
        {
          tx_hash: 'fc8fb1a526aef220b54a66bbb3e0549bf34db4f25e1aebc3feb87e86d341e65d',
          tx_hash_big_endian: '5de641d3867eb8fec3eb1a5ef2b44df39b54e0b3bb664ab520f2ae26a5b18ffc',
          tx_output_n: 0,
          script: '0014c48a1737b35a9f9d9e3b624a910f1e22f7e80bbc',
          confirmations: 1,
          value: 100_000
        }
      ]
    }
    stub_request(
      :get,
      'https://blockchain.info/unspent?active=bc1qcj9pwdant20em83mvf9fzrc7ytm7szau5ysh9x&limit=1000'
    ).to_return(body: JSON.pretty_generate(json))
    sibit = Sibit.new(api: Sibit::FirstOf.new([Sibit::Blockchain.new]))
    assert_raises(Sibit::Error) do
      sibit.pay(
        '0.0001BTC', 'S+',
        ['fd2333686f49d8647e1ce8d5ef39c304520b08f3c756b67068b30a3db217dcb2'],
        sibit.create(sibit.generate), sibit.create(sibit.generate),
        trust: 6
      )
    end
  end

  def test_scan
    api = Object.new
    def api.block(hash)
      {
        hash: hash,
        orphan: false,
        next: 'next',
        previous: 'previous',
        txns: [
          {
            hash: 'hash',
            outputs: [
              {
                address: 'addr',
                value: 123
              }
            ]
          }
        ]
      }
    end
    sibit = Sibit.new(api: api)
    found = false
    start = '00000000000000000008df8a6e1b61d1136803ac9791b8725235c9f780b4ed71'
    tail =
      sibit.scan(start) do |addr, tx, satoshi|
        assert_equal(123, satoshi)
        assert_equal('addr', addr)
        assert_equal('hash:0', tx)
        found = true
      end
    assert(found)
    assert_equal('next', tail)
  end

  private

  def outpoints(hex)
    io = StringIO.new([hex].pack('H*'))
    io.read(6)
    Array.new(io.read(1).unpack1('C')) do
      out = [io.read(32).reverse.unpack1('H*'), io.read(4).unpack1('V')]
      io.read(io.read(1).unpack1('C'))
      io.read(4)
      out
    end
  end
end
