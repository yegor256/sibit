# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2019-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../lib/sibit'
require_relative '../lib/sibit/fake'
require_relative '../lib/sibit/firstof'
require_relative 'test__helper'

# Sibit::FirstOf test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2019-2026 Yegor Bugayenko
# License:: MIT
class TestFirstOf < Minitest::Test
  def test_not_array
    sibit = Sibit::FirstOf.new(Sibit::Fake.new)
    assert_equal(64, sibit.latest.length)
    assert_equal(12, sibit.fees[:S])
  end

  def test_one_apis
    sibit = Sibit::FirstOf.new([Sibit::Fake.new])
    assert_equal(64, sibit.latest.length)
    assert_equal(12, sibit.fees[:S])
  end

  def test_two_apis
    sibit = Sibit::FirstOf.new([Sibit::Fake.new, Sibit::Fake.new])
    assert_equal(64, sibit.latest.length)
    assert_equal(12, sibit.fees[:S])
  end

  def test_all_fail
    api = Class.new do
      def latest
        raise(Sibit::Error, 'intentionally')
      end
    end.new
    sibit = Sibit::FirstOf.new([api, api])
    assert_raises(Sibit::Error) do
      sibit.latest
    end
  end

  def test_basic_object_failure_uses_provider_position
    error =
      assert_raises(Sibit::Error) do
        Sibit::FirstOf.new([broken], verbose: true).price
      end
    assert_includes(error.message, 'API positions: 1')
  end

  def test_tries_next_after_basic_object_failure
    assert_equal(4_000, Sibit::FirstOf.new([broken, Sibit::Fake.new], verbose: true).price)
  end

  private

  def broken
    Class.new(BasicObject) do
      def price(_currency)
        ::Kernel.raise(::Sibit::Error, 'unavailable')
      end
    end.new
  end
end
