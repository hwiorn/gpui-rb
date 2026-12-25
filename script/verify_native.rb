# frozen_string_literal: true
require_relative "native"

abort "usage: ruby script/verify_native.rb FILE.gem [--full]" unless ARGV.size == 1 || (ARGV.size == 2 && ARGV.last == "--full")
path = File.realpath(ARGV.first)
package = Gem::Package.new(path)
versions = Native.verify_package(package, Native.platform, ARGV.last == "--full" ? Native.required_abis(Native.platform) : nil)
spec = package.spec
abi = RUBY_VERSION.split(".").first(2).join(".")
abort "incompatible Ruby" unless RUBY_ENGINE == "ruby" && versions.include?(abi)
Dir.mktmpdir do |dir|
  dir = File.realpath(dir)
  system("gem", "install", "--local", "--no-document", "--ignore-dependencies", "--install-dir", dir, path, exception: true)
  env = { "GEM_PATH" => ([dir] + Gem.path).join(File::PATH_SEPARATOR), "BUNDLE_GEMFILE" => nil, "RUBYLIB" => nil, "RUBYOPT" => nil }
  installed = File.join(dir, "gems", spec.full_name)
  notices = File.binread(File.join(installed, Native::NOTICES))
  abort "installed notices differ" unless Digest::SHA256.hexdigest(notices) == spec.metadata.fetch("gpui_notices_sha256")
  Native.validate_notices(JSON.parse(notices), Native.platform)
  checksums = versions.map do |version|
    binary = File.join(installed, "lib", "gpui", version, "gpui_native.#{RbConfig::CONFIG.fetch('DLEXT')}")
    Native.check_binary(binary, Native.platform)
    Native.check_private_paths(binary)
    Native.audit_darwin(binary) if Native.platform.end_with?("-darwin")
    Digest::SHA256.file(binary).hexdigest
  end
  abort "duplicate ABI artifacts" unless checksums.uniq == checksums
  system(env, RbConfig.ruby, "-e", <<~'RUBY', installed, exception: true)
    require "gpui"
    require "gpui/gpui_native"
    abi = RUBY_VERSION.split(".").first(2).join(".")
    lib = File.join(ARGV.fetch(0), "lib", "gpui", abi, "gpui_native.#{RbConfig::CONFIG.fetch('DLEXT')}")
    abort "unexpected extension" unless $LOADED_FEATURES.include?(lib)
    load "test/native_schema.rb"
  RUBY
  system(env, RbConfig.ruby, "test/installed.rb", dir, exception: true)
end
puts "Verified #{spec.full_name} on Ruby #{RUBY_VERSION}"
