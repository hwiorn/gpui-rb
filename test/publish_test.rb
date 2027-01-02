# frozen_string_literal: true

require "minitest/autorun"
require "net/http"
require_relative "../script/publish"

class PublishTest < Minitest::Test
  def test_names_include_source_and_candidate_platforms
    assert_equal(
      [
        "gpui-0.0.1.pre.1.gem",
        "gpui-0.0.1.pre.1-arm64-darwin.gem",
        "gpui-0.0.1.pre.1-x86_64-darwin.gem",
        "gpui-0.0.1.pre.1-x86_64-linux-gnu.gem",
        "gpui-0.0.1.pre.1-aarch64-linux-gnu.gem",
        "gpui-0.0.1.pre.1-x64-mingw-ucrt.gem",
        "gpui-0.0.1.pre.1-aarch64-mingw-ucrt.gem"
      ],
      Publisher.names("0.0.1.pre.1")
    )
  end

  def test_remote_returns_empty_hash_on_404
    response = Net::HTTPNotFound.new("1.1", "404", "Not Found")
    assert_equal({}, Publisher.remote(response))
  end

  def test_remote_parses_versions_on_200
    response = Net::HTTPOK.new("1.1", "200", "OK")
    body = JSON.generate([
      { "number" => "0.0.1.pre.1", "platform" => "ruby", "sha" => "aaa" },
      { "number" => "0.0.1.pre.1", "platform" => "arm64-darwin", "sha" => "bbb" }
    ])
    response.instance_variable_set(:@body, body)
    response.instance_variable_set(:@read, true)

    assert_equal(
      {
        "gpui-0.0.1.pre.1.gem" => "aaa",
        "gpui-0.0.1.pre.1-arm64-darwin.gem" => "bbb"
      },
      Publisher.remote(response)
    )
  end

  def test_remote_raises_on_server_error
    response = Net::HTTPInternalServerError.new("1.1", "500", "Internal Server Error")
    assert_raises(Net::HTTPFatalError) { Publisher.remote(response) }
  end
end
