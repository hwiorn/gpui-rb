# frozen_string_literal: true

require "minitest/autorun"
require "open3"
require "json"

class WorkloadTest < Minitest::Test
  def test_bounded_reads_and_small_incremental_frames
    output, error, status = Open3.capture3(RbConfig.ruby, File.expand_path("../script/bench_table.rb", __dir__))
    assert status.success?, error
    summary = JSON.parse(output)
    assert_equal 100_000, summary.fetch("rows")
    assert_equal 1_000, summary.fetch("updates")
    assert_equal 32_000, summary.fetch("reader_calls")
    assert_equal 1_000, summary.fetch("patched_children")
    assert_operator summary.fetch("patch_bytes"), :<, summary.fetch("snapshot_bytes") * 1_000
    assert_operator summary.fetch("elapsed_ms"), :>, 0
  end
end
