# frozen_string_literal: true

module GPUI
  module Checkout
    ROOT = File.expand_path("../..", __dir__)

    def self.source?
      File.file?(File.join(ROOT, "gpui.gemspec"))
    end

    def self.native_extension
      return unless source? && RUBY_ENGINE == "ruby"

      require "rbconfig"
      platform = RbConfig::CONFIG.fetch("arch").sub(/-darwin-?\d+\z/, "-darwin").sub(/-linux\z/, "-linux-gnu")
      abi = RUBY_VERSION.split(".").first(2).join(".")
      path = File.join(ROOT, "native", platform, abi, "gpui_native.#{RbConfig::CONFIG.fetch('DLEXT')}")
      path if File.file?(path)
    end

    def self.load_native
      return require "gpui/gpui_native" unless source?
      return if GPUI.respond_to?(:native_validate, true) # Explicitly preloaded development build.

      path = native_extension
      unless path
        raise LoadError, "GPUI native extension not found for Ruby #{RUBY_VERSION}. Run ruby script/native.rb compile in #{ROOT}."
      end
      require path
    end
  end
  private_constant :Checkout
end
