# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2019-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../lib/sibit/key'
require_relative '../lib/sibit/tx'
require_relative 'test__helper'

# Sibit::Tx test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2019-2026 Yegor Bugayenko
# License:: MIT
class TestTx < Minitest::Test
  def test_creates_empty_transaction
    assert_equal(0, Sibit::Tx.new.inputs.length, 'new tx should have no inputs')
  end

  def test_adds_output
    tx = Sibit::Tx.new
    tx.add_output(10_000, '1JvCsJtLmCxEk7ddZFnVkGXpr9uhxZPmJi')
    assert_equal(1, tx.outputs.length, 'tx should have one output')
  end

  def test_output_has_correct_value
    tx = Sibit::Tx.new
    tx.add_output(50_000, '1JvCsJtLmCxEk7ddZFnVkGXpr9uhxZPmJi')
    assert_equal(50_000, tx.outputs[0].value, 'output value does not match')
  end

  def test_output_generates_script
    tx = Sibit::Tx.new
    tx.add_output(10_000, '1JvCsJtLmCxEk7ddZFnVkGXpr9uhxZPmJi')
    assert(
      tx.outputs[0].script_hex.start_with?('76a914'),
      'script does not start with OP_DUP OP_HASH160'
    )
  end

  def test_adds_input
    tx = Sibit::Tx.new
    tx.add_input(
      hash: 'fc8fb1a526aef220b54a66bbb3e0549bf34db4f25e1aebc3feb87e86d341e65d',
      index: 0,
      script: '76a914c14b1e5c95a4687da3f7c932bf39a3a89bdb3fa988ac',
      key: Sibit::Key.new('fd2333686f49d8647e1ce8d5ef39c304520b08f3c756b67068b30a3db217dcb2')
    )
    assert_equal(1, tx.inputs.length, 'tx should have one input')
  end

  def test_input_stores_previous_output_hash
    tx = Sibit::Tx.new
    hash = 'fc8fb1a526aef220b54a66bbb3e0549bf34db4f25e1aebc3feb87e86d341e65d'
    tx.add_input(
      hash: hash, index: 0,
      script: '76a914c14b1e5c95a4687da3f7c932bf39a3a89bdb3fa988ac', key: Sibit::Key.new('fd2333686f49d8647e1ce8d5ef39c304520b08f3c756b67068b30a3db217dcb2')
    )
    assert_equal(hash, tx.inputs[0].hash, 'input hash does not match')
  end

  def test_input_stores_previous_output_index
    tx = Sibit::Tx.new
    tx.add_input(
      hash: 'fc8fb1a526aef220b54a66bbb3e0549bf34db4f25e1aebc3feb87e86d341e65d',
      index: 2,
      script: '76a914c14b1e5c95a4687da3f7c932bf39a3a89bdb3fa988ac',
      key: Sibit::Key.new('fd2333686f49d8647e1ce8d5ef39c304520b08f3c756b67068b30a3db217dcb2')
    )
    assert_equal(2, tx.inputs[0].prev_out_index, 'input index does not match')
  end

  def test_hash_reverses_txid_bytes_not_nibbles
    tx = Sibit::Tx.new
    tx.add_output(10_000, '1JvCsJtLmCxEk7ddZFnVkGXpr9uhxZPmJi')
    assert_equal(
      'a6188127f7d857b46b8ba2e88f6f62a7f62dd5c700d1751486079f26bbfe7095',
      tx.hash,
      'txid must be the byte-reversed double-SHA256, not a nibble reversal'
    )
  end

  def test_payload_stays_stable_across_calls
    tx = Sibit::Tx.new
    tx.add_input(
      hash: 'fc8fb1a526aef220b54a66bbb3e0549bf34db4f25e1aebc3feb87e86d341e65d',
      index: 0,
      script: '76a914c14b1e5c95a4687da3f7c932bf39a3a89bdb3fa988ac',
      key: Sibit::Key.new('fd2333686f49d8647e1ce8d5ef39c304520b08f3c756b67068b30a3db217dcb2')
    )
    tx.add_output(10_000, '1JvCsJtLmCxEk7ddZFnVkGXpr9uhxZPmJi')
    assert_equal(tx.payload, tx.payload, 'payload must be signed once, not re-signed per call')
  end

  def test_hash_stays_stable_across_calls
    tx = Sibit::Tx.new
    tx.add_input(
      hash: 'fc8fb1a526aef220b54a66bbb3e0549bf34db4f25e1aebc3feb87e86d341e65d',
      index: 0,
      script: '76a914c14b1e5c95a4687da3f7c932bf39a3a89bdb3fa988ac',
      key: Sibit::Key.new('fd2333686f49d8647e1ce8d5ef39c304520b08f3c756b67068b30a3db217dcb2')
    )
    tx.add_output(10_000, '1JvCsJtLmCxEk7ddZFnVkGXpr9uhxZPmJi')
    assert_equal(tx.hash, tx.hash, 'txid must identify one transaction, not change on every call')
  end

  def test_hash_excludes_witness_for_segwit
    tx = Sibit::Tx.new
    tx.add_input(
      hash: 'fc8fb1a526aef220b54a66bbb3e0549bf34db4f25e1aebc3feb87e86d341e65d',
      index: 0,
      script: '0014c14b1e5c95a4687da3f7c932bf39a3a89bdb3fa9',
      key: Sibit::Key.new('fd2333686f49d8647e1ce8d5ef39c304520b08f3c756b67068b30a3db217dcb2')
    )
    tx.add_output(10_000, '1JvCsJtLmCxEk7ddZFnVkGXpr9uhxZPmJi')
    assert_equal(
      'bc8d1f3c1aed799c25168d7c1fa75b435cf5f22a7349641734a6f2bbe8564dd7',
      tx.hash,
      'segwit txid must be the legacy-form hash, not the wtxid'
    )
  end

  def test_generates_transaction_hash
    tx = Sibit::Tx.new
    tx.add_input(
      hash: 'fc8fb1a526aef220b54a66bbb3e0549bf34db4f25e1aebc3feb87e86d341e65d',
      index: 0,
      script: '76a914c14b1e5c95a4687da3f7c932bf39a3a89bdb3fa988ac',
      key: Sibit::Key.new('fd2333686f49d8647e1ce8d5ef39c304520b08f3c756b67068b30a3db217dcb2')
    )
    tx.add_output(10_000, '1JvCsJtLmCxEk7ddZFnVkGXpr9uhxZPmJi')
    assert_match(/^[0-9a-f]{64}$/, tx.hash, 'tx hash format is invalid')
  end

  def test_generates_hex_payload
    tx = Sibit::Tx.new
    tx.add_input(
      hash: 'fc8fb1a526aef220b54a66bbb3e0549bf34db4f25e1aebc3feb87e86d341e65d',
      index: 0,
      script: '76a914c14b1e5c95a4687da3f7c932bf39a3a89bdb3fa988ac',
      key: Sibit::Key.new('fd2333686f49d8647e1ce8d5ef39c304520b08f3c756b67068b30a3db217dcb2')
    )
    tx.add_output(10_000, '1JvCsJtLmCxEk7ddZFnVkGXpr9uhxZPmJi')
    assert_match(/^[0-9a-f]+$/, tx.hex, 'tx hex format is invalid')
  end

  def test_in_returns_inputs
    tx = Sibit::Tx.new
    tx.add_input(
      hash: 'fc8fb1a526aef220b54a66bbb3e0549bf34db4f25e1aebc3feb87e86d341e65d',
      index: 0,
      script: '76a914c14b1e5c95a4687da3f7c932bf39a3a89bdb3fa988ac',
      key: Sibit::Key.new('fd2333686f49d8647e1ce8d5ef39c304520b08f3c756b67068b30a3db217dcb2')
    )
    assert_equal(tx.inputs, tx.in, 'in method should return inputs')
  end

  def test_out_returns_outputs
    tx = Sibit::Tx.new
    tx.add_output(10_000, '1JvCsJtLmCxEk7ddZFnVkGXpr9uhxZPmJi')
    assert_equal(tx.outputs, tx.out, 'out method should return outputs')
  end

  def test_supports_multiple_outputs
    tx = Sibit::Tx.new
    tx.add_input(
      hash: 'fc8fb1a526aef220b54a66bbb3e0549bf34db4f25e1aebc3feb87e86d341e65d',
      index: 0,
      script: '76a914c14b1e5c95a4687da3f7c932bf39a3a89bdb3fa988ac',
      key: Sibit::Key.new('fd2333686f49d8647e1ce8d5ef39c304520b08f3c756b67068b30a3db217dcb2')
    )
    tx.add_output(10_000, '1JvCsJtLmCxEk7ddZFnVkGXpr9uhxZPmJi')
    tx.add_output(20_000, '1BvBMSEYstWetqTFn5Au4m4GFg7xJaNVN2')
    assert_equal(2, tx.outputs.length, 'tx should have two outputs')
  end

  def test_input_prev_out_returns_binary_hash
    tx = Sibit::Tx.new
    tx.add_input(
      hash: 'fc8fb1a526aef220b54a66bbb3e0549bf34db4f25e1aebc3feb87e86d341e65d',
      index: 0,
      script: '76a914c14b1e5c95a4687da3f7c932bf39a3a89bdb3fa988ac',
      key: Sibit::Key.new('fd2333686f49d8647e1ce8d5ef39c304520b08f3c756b67068b30a3db217dcb2')
    )
    assert_equal(32, tx.inputs[0].prev_out.length, 'prev_out should be 32 bytes')
  end

  def test_output_script_ends_with_checksig
    tx = Sibit::Tx.new
    tx.add_output(10_000, '1JvCsJtLmCxEk7ddZFnVkGXpr9uhxZPmJi')
    assert(
      tx.outputs[0].script_hex.end_with?('88ac'),
      'script does not end with OP_EQUALVERIFY OP_CHECKSIG'
    )
  end

  def test_output_generates_p2sh_script
    tx = Sibit::Tx.new
    tx.add_output(10_000, '36sxuNPT13FFmRPVJ5h9fBjXwB7cvZTnfY')
    assert_equal(
      'a91438eaaeee66e2d15f50e96a96e389db9ca467d58f87',
      tx.outputs[0].script_hex,
      'P2SH address cannot be encoded as a P2PKH script'
    )
  end

  def test_rejects_unknown_address_version
    tx = Sibit::Tx.new
    tx.add_output(10_000, 'CXCWzGeaY7ApHokRuF7L5Qygkw7qQzrzJw')
    assert_raises(Sibit::Error, 'unsupported address version cannot be silently encoded') do
      tx.outputs[0].script_hex
    end
  end

  def test_rejects_target_with_broken_checksum
    tx = Sibit::Tx.new
    tx.add_output(10_000, '1KvCsJtLmCxEk7ddZFnVkGXpr9uhxZPmJi')
    assert_raises(Sibit::Error, 'a mistyped Base58 address cannot be silently accepted') do
      tx.outputs[0].script_hex
    end
  end

  def test_rejects_target_that_decodes_too_short
    tx = Sibit::Tx.new
    tx.add_output(10_000, '1A')
    assert_raises(Sibit::Error, 'a truncated Base58 address cannot build a valid script') do
      tx.outputs[0].script_hex
    end
  end

  def test_output_generates_segwit_script
    tx = Sibit::Tx.new
    tx.add_output(10_000, 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4')
    assert(
      tx.outputs[0].script_hex.start_with?('0014'),
      'segwit script must start with OP_0 PUSH20'
    )
  end

  def test_encodes_taproot_as_higher_witness
    tx = Sibit::Tx.new
    tx.add_output(10_000, 'bc1pqqqsyqcyq5rqwzqfpg9scrgwpugpzysnzs23v9ccrydpk8qarc0sg5tmnz')
    assert_equal(
      '5120000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f',
      tx.outputs[0].script_hex,
      'taproot address must encode as witness v1, not v0'
    )
  end

  def test_rejects_wrong_checksum_variant
    tx = Sibit::Tx.new
    tx.add_output(10_000, 'bc1qqqqsyqcyq5rqwzqfpg9scrgwpugpzysnqslask')
    assert_raises(Sibit::Error, 'a v0 address with a bech32m checksum cannot be accepted') do
      tx.outputs[0].script_hex
    end
  end

  def test_rejects_witness_program_wrong_length
    tx = Sibit::Tx.new
    tx.add_output(10_000, 'bc1qqqqsyqcyq5rqwzqfpg9scrgwpugpzysnzs23v9ccrydpk8qarcgj48wy')
    assert_raises(Sibit::Error, 'a 31-byte witness v0 program cannot build a valid script') do
      tx.outputs[0].script_hex
    end
  end

  def test_output_segwit_script_has_correct_length
    tx = Sibit::Tx.new
    tx.add_output(10_000, 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4')
    assert_equal(
      44, tx.outputs[0].script_hex.length,
      'P2WPKH script must be 22 bytes (44 hex chars)'
    )
  end

  def test_rejects_testnet_p2pkh_on_mainnet
    tx = Sibit::Tx.new(network: :mainnet)
    tx.add_output(10_000, 'mySAAMyKaEPVXE7FGpksaBk9i9WQt3QKi8')
    assert_raises(Sibit::Error, 'a testnet P2PKH address cannot be paid silently on mainnet') do
      tx.outputs[0].script_hex
    end
  end

  def test_rejects_testnet_p2sh_on_mainnet
    tx = Sibit::Tx.new(network: :mainnet)
    tx.add_output(10_000, '2MxSAy7KUcVkbyD22yDK2H8io9XKnewGGr3')
    assert_raises(Sibit::Error, 'a testnet P2SH address cannot be paid silently on mainnet') do
      tx.outputs[0].script_hex
    end
  end

  def test_rejects_testnet_segwit_on_mainnet
    tx = Sibit::Tx.new(network: :mainnet)
    tx.add_output(10_000, 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx')
    assert_raises(Sibit::Error, 'a testnet Bech32 address cannot be paid silently on mainnet') do
      tx.outputs[0].script_hex
    end
  end

  def test_rejects_mainnet_p2pkh_on_testnet
    tx = Sibit::Tx.new(network: :testnet)
    tx.add_output(10_000, '1JvCsJtLmCxEk7ddZFnVkGXpr9uhxZPmJi')
    assert_raises(Sibit::Error, 'a mainnet P2PKH address cannot be paid silently on testnet') do
      tx.outputs[0].script_hex
    end
  end

  def test_rejects_mainnet_segwit_on_testnet
    tx = Sibit::Tx.new(network: :testnet)
    tx.add_output(10_000, 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4')
    assert_raises(Sibit::Error, 'a mainnet Bech32 address cannot be paid silently on testnet') do
      tx.outputs[0].script_hex
    end
  end

  def test_accepts_testnet_p2pkh_on_testnet
    tx = Sibit::Tx.new(network: :testnet)
    tx.add_output(10_000, 'mySAAMyKaEPVXE7FGpksaBk9i9WQt3QKi8')
    assert(
      tx.outputs[0].script_hex.start_with?('76a914'),
      'a testnet P2PKH address must build a P2PKH script on testnet'
    )
  end

  def test_accepts_testnet_p2sh_on_testnet
    tx = Sibit::Tx.new(network: :testnet)
    tx.add_output(10_000, '2MxSAy7KUcVkbyD22yDK2H8io9XKnewGGr3')
    assert(
      tx.outputs[0].script_hex.start_with?('a914'),
      'a testnet P2SH address must build a P2SH script on testnet'
    )
  end

  def test_accepts_testnet_segwit_on_testnet
    tx = Sibit::Tx.new(network: :testnet)
    tx.add_output(10_000, 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx')
    assert(
      tx.outputs[0].script_hex.start_with?('0014'),
      'a testnet Bech32 address must build a witness script on testnet'
    )
  end

  def test_accepts_regtest_segwit_on_regtest
    tx = Sibit::Tx.new(network: :regtest)
    tx.add_output(10_000, 'bcrt1qw508d6qejxtdg4y5r3zarvary0c5xw7kygt080')
    assert(
      tx.outputs[0].script_hex.start_with?('0014'),
      'a regtest Bech32 address must build a witness script on regtest'
    )
  end

  def test_accepts_uppercase_segwit
    tx = Sibit::Tx.new
    tx.add_output(10_000, 'BC1QW508D6QEJXTDG4Y5R3ZARVARY0C5XW7KV8F3T4')
    assert(
      tx.outputs[0].script_hex.start_with?('0014'),
      'an uppercase Bech32 address must build a witness script'
    )
  end

  def test_rejects_mixed_segwit
    %w[
      bC1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4
      BC1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4
      bc1Qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4
    ].each do |addr|
      tx = Sibit::Tx.new
      tx.add_output(10_000, addr)
      assert_raises(Sibit::Error, "a mixed-case Bech32 address #{addr} cannot build a script") do
        tx.outputs[0].script_hex
      end
    end
  end
end
