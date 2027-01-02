# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2019-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../lib/sibit/bech32'
require_relative 'test__helper'

# Sibit::Bech32 test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2019-2026 Yegor Bugayenko
# License:: MIT
class TestBech32 < Minitest::Test
  def test_decodes_p2wpkh_address
    assert_equal(
      '751e76e8199196d454941c45d1b3a323f1433bd6',
      Sibit::Bech32.new('bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4').witness, 'witness mismatch'
    )
  end

  def test_returns_version_zero
    assert_equal(
      0, Sibit::Bech32.new('bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4').version,
      'version must be 0 for P2WPKH'
    )
  end

  def test_decodes_uppercase_address
    assert_equal(
      '751e76e8199196d454941c45d1b3a323f1433bd6',
      Sibit::Bech32.new('BC1QW508D6QEJXTDG4Y5R3ZARVARY0C5XW7KV8F3T4').witness, 'uppercase must work'
    )
  end

  def test_rejects_invalid_checksum
    bech = Sibit::Bech32.new('bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t5')
    assert_raises(Sibit::Error) { bech.witness }
  end

  def test_rejects_missing_separator
    bech = Sibit::Bech32.new('bcqw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4')
    assert_raises(Sibit::Error) { bech.witness }
  end

  def test_rejects_invalid_character
    bech = Sibit::Bech32.new('bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3tb')
    assert_raises(Sibit::Error) { bech.witness }
  end

  def test_rejects_mixed_case
    %w[
      bC1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4
      Bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4
      BC1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4
      bc1QW508D6QEJXTDG4Y5R3ZARVARY0C5XW7KV8F3T4
      bc1Qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4
      BC1Qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4
    ].each do |addr|
      assert_raises(Sibit::Error, "mixed-case address #{addr} must be rejected") do
        Sibit::Bech32.new(addr).witness
      end
    end
  end

  def test_rejects_empty_address
    bech = Sibit::Bech32.new('')
    assert_raises(Sibit::Error) { bech.witness }
  end

  def test_rejects_short_address
    bech = Sibit::Bech32.new('bc1abc')
    assert_raises(Sibit::Error) { bech.witness }
  end

  def test_encodes_witness_to_mainnet_address
    assert_equal(
      'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4',
      Sibit::Bech32.encode('bc', 0, '751e76e8199196d454941c45d1b3a323f1433bd6'),
      'encoded address mismatch'
    )
  end

  def test_encodes_witness_to_testnet_address
    assert(
      Sibit::Bech32.encode(
        'tb', 0,
        '751e76e8199196d454941c45d1b3a323f1433bd6'
      ).start_with?('tb1q'), 'testnet address must start with tb1q'
    )
  end

  def test_encodes_taproot_with_modern_checksum
    assert_equal(
      'bc1p0xlxvlhemja6c4dqv22uapctqupfhlxm9h8z3k2e72q4k9hcz7vqzk5jj0',
      Sibit::Bech32.encode(
        'bc', 1,
        '79be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798'
      ),
      'taproot (witness v1) address must use the bech32m checksum'
    )
  end

  def test_encoded_taproot_round_trips_through_decoder
    prog = '79be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798'
    addr = Sibit::Bech32.encode('bc', 1, prog)
    assert_equal(
      prog, Sibit::Bech32.new(addr).witness,
      'encoded taproot address must decode back to the same witness program'
    )
  end
end
