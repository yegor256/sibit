# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2019-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require 'json'
require 'qbash'
require 'webmock/minitest'
require_relative '../lib/sibit'
require_relative '../lib/sibit/bin'
require_relative '../lib/sibit/blockchain'
require_relative '../lib/sibit/blockchair'
require_relative '../lib/sibit/cex'
require_relative '../lib/sibit/cryptoapis'
require_relative '../lib/sibit/dry'
require_relative '../lib/sibit/fake'
require_relative '../lib/sibit/firstof'
require_relative '../lib/sibit/http'
require_relative '../lib/sibit/httpproxy'
require_relative '../lib/sibit/mempool'
require_relative '../lib/sibit/sochain'
require_relative 'test__helper'

# Tests for the CLI.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2019-2026 Yegor Bugayenko
# License:: MIT
class TestBin < Minitest::Test
  def test_pay_with_max_amount_uses_balance
    stub_request(:get, 'https://blockchain.info/ticker').to_return(body: '{"USD":{"15m":50000}}')
    stub_request(:get, 'https://api.blockchain.info/mempool/fees')
      .to_return(body: '{"regular":100,"priority":150,"limits":{"max":200}}')
    stub_request(:get, 'https://blockchain.info/rawaddr/bc1qcj9pwdant20em83mvf9fzrc7ytm7szau5ysh9x?limit=0')
      .to_return(body: '{"final_balance":50000}')
    json = {
      unspent_outputs: [
        {
          tx_hash: 'fc8fb1a526aef220b54a66bbb3e0549bf34db4f25e1aebc3feb87e86d341e65d',
          tx_hash_big_endian: '5de641d3867eb8fec3eb1a5ef2b44df39b54e0b3bb664ab520f2ae26a5b18ffc',
          tx_output_n: 0,
          script: '0014c48a1737b35a9f9d9e3b624a910f1e22f7e80bbc',
          confirmations: 6,
          value: 50_000
        }
      ]
    }
    stub_request(:get, 'https://blockchain.info/unspent?active=bc1qcj9pwdant20em83mvf9fzrc7ytm7szau5ysh9x&limit=1000')
      .to_return(body: JSON.pretty_generate(json))
    stub_request(:post, 'https://blockchain.info/pushtx').to_return(status: 200)
    Sibit::Bin.start(
      [
        'pay', 'MAX', '1000',
        'fd2333686f49d8647e1ce8d5ef39c304520b08f3c756b67068b30a3db217dcb2',
        'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4',
        'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4', '--yes', '--quiet'
      ]
    )
    assert_requested(
      :get,
      'https://blockchain.info/rawaddr/bc1qcj9pwdant20em83mvf9fzrc7ytm7szau5ysh9x?limit=0',
      times: 1
    )
  end

  def test_pay_dry_does_not_push_transaction
    stub_request(:get, 'https://blockchain.info/ticker').to_return(body: '{"USD":{"15m":50000}}')
    stub_request(:get, 'https://api.blockchain.info/mempool/fees')
      .to_return(body: '{"regular":100,"priority":150,"limits":{"max":200}}')
    stub_request(:get, 'https://blockchain.info/rawaddr/bc1qcj9pwdant20em83mvf9fzrc7ytm7szau5ysh9x?limit=0')
      .to_return(body: '{"final_balance":50000}')
    json = {
      unspent_outputs: [
        {
          tx_hash: 'fc8fb1a526aef220b54a66bbb3e0549bf34db4f25e1aebc3feb87e86d341e65d',
          tx_hash_big_endian: '5de641d3867eb8fec3eb1a5ef2b44df39b54e0b3bb664ab520f2ae26a5b18ffc',
          tx_output_n: 0,
          script: '0014c48a1737b35a9f9d9e3b624a910f1e22f7e80bbc',
          confirmations: 6,
          value: 50_000
        }
      ]
    }
    stub_request(:get, 'https://blockchain.info/unspent?active=bc1qcj9pwdant20em83mvf9fzrc7ytm7szau5ysh9x&limit=1000')
      .to_return(body: JSON.pretty_generate(json))
    stub_request(:post, 'https://blockchain.info/pushtx').to_return(status: 200)
    Sibit::Bin.start(
      [
        'pay', 'MAX', '1000',
        'fd2333686f49d8647e1ce8d5ef39c304520b08f3c756b67068b30a3db217dcb2',
        'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4',
        'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4', '--dry', '--quiet'
      ]
    )
    assert_not_requested(:post, 'https://blockchain.info/pushtx')
  end

  def test_generates_key_via_command_line
    assert_match(/^[0-9a-f]{64}$/, qbash('bin/sibit generate').strip, 'must print 64-char hex key')
  end

  def test_balance_via_sochain_api
    addr = 'bc1qcj9pwdant20em83mvf9fzrc7ytm7szau5ysh9x'
    stub = stub_request(:get, "https://sochain.com/api/v3/balance/BTC/#{addr}")
      .to_return(body: '{"data":{"confirmed":"0.0005"}}')
    Sibit::Bin.start(['balance', addr, '--api', 'sochain', '--quiet'])
    assert_requested(stub)
  end

  def test_latest_via_cryptoapis_api
    stub = stub_request(:get, 'https://rest.cryptoapis.io/blockchain-data/bitcoin/mainnet/blocks/last')
      .to_return(body: '{"data":{"item":{"hash":"00000000abc123"}}}')
    Sibit::Bin.start(['latest', '--api', 'cryptoapis', '--quiet'])
    assert_requested(stub)
  end

  def test_latest_via_mempool_api
    stub = stub_request(:get, 'https://mempool.space/api/blocks')
      .to_return(body: '[{"id":"00000000def456","height":3}]')
    Sibit::Bin.start(['latest', '--api', 'mempool', '--quiet'])
    assert_requested(stub)
  end

  def test_blockchair_balance_uses_env_key
    addr = '1GkQmKAmHtNfnD3LHhTkewJxKHVSta4m2a'
    stub = stub_request(:get, "https://api.blockchair.com/bitcoin/dashboards/address/#{addr}?key=envkey")
      .to_return(body: "{\"data\": {\"#{addr}\": {\"address\": {\"balance\": 7}}}}")
    ENV['SIBIT_BLOCKCHAIR_KEY'] = 'envkey'
    begin
      Sibit::Bin.start(['balance', addr, '--api', 'blockchair', '--quiet'])
    ensure
      ENV.delete('SIBIT_BLOCKCHAIR_KEY')
    end
    assert_requested(stub)
  end

  def test_sochain_balance_uses_env_key
    addr = '1GkQmKAmHtNfnD3LHhTkewJxKHVSta4m2a'
    stub = stub_request(:get, "https://sochain.com/api/v3/balance/BTC/#{addr}")
      .with(headers: { 'API-KEY' => 'soKey9' })
      .to_return(body: '{"data":{"confirmed":"0.00000003"}}')
    ENV['SIBIT_SOCHAIN_KEY'] = 'soKey9'
    begin
      Sibit::Bin.start(['balance', addr, '--api', 'sochain', '--quiet'])
    ensure
      ENV.delete('SIBIT_SOCHAIN_KEY')
    end
    assert_requested(stub)
  end

  def test_reports_proxy_from_env_variable
    assert_includes(
      qbash(
        'bin/sibit generate --verbose',
        env: { 'SIBIT_PROXY' => 'jeff:swordfish@proxy.example.com:8080' }
      ),
      'Proxy found in the SIBIT_PROXY env variable (37 symbols)',
      'dont report where the proxy address came from'
    )
  end

  def test_reports_proxy_from_command_line_option
    assert_includes(
      qbash('bin/sibit generate --verbose --proxy proxy.example.com:8080'),
      'Proxy found in the --proxy command line option (22 symbols)',
      'dont report the --proxy option'
    )
  end

  def test_reports_proxy_credentials_masked
    assert_includes(
      qbash('bin/sibit generate --verbose --proxy jeff:swordfish@proxy.example.com:8080'),
      'Using proxy at proxy.example.com:8080 as jeff, password *********',
      'dont report the proxy credentials'
    )
  end

  def test_fees_keeps_cents_for_fake_api
    assert_equal(
      [
        'S: 3000sat / $0.12',
        'M: 11250sat / $0.45',
        'L: 25000sat / $1.00',
        'XL: 50000sat / $2.00'
      ].join("\n"),
      qbash('bin/sibit fees --api=fake').strip
    )
  end

  def test_fees_keeps_cents_for_fractional_price
    stub_request(:get, 'https://blockchain.info/ticker').to_return(body: '{"USD":{"15m":12345.67}}')
    stub_request(:get, 'https://api.blockchain.info/mempool/fees')
      .to_return(body: '{"regular":36,"priority":100,"limits":{"max":200}}')
    lines = []
    logger = Object.new
    logger.define_singleton_method(:debug) { |msg| msg }
    logger.define_singleton_method(:info) { |msg| lines << msg }
    bin = Sibit::Bin.new(['fees', '--api=blockchain'])
    bin.define_singleton_method(:log) { logger }
    bin.invoke_command(Sibit::Bin.commands['fees'])
    assert_equal(
      [
        'S: 3000sat / $0.37',
        'M: 9000sat / $1.11',
        'L: 25000sat / $3.09',
        'XL: 50000sat / $6.17'
      ].join("\n"),
      lines.join("\n")
    )
  end
end
