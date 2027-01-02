# frozen_string_literal: true

require_relative "native"

# Only combine files already exercised by the source and native consumer jobs.
module Candidates
  PLATFORMS = %w[arm64-darwin x86_64-darwin x86_64-linux-gnu aarch64-linux-gnu x64-mingw-ucrt aarch64-mingw-ucrt].freeze
  module_function

  def checksum(dir, file)
    files = [file, "SHA256SUMS"]
    unless File.directory?(dir) && !File.symlink?(dir) && Dir.children(dir).sort == files.sort &&
           files.all? { |f| path = File.join(dir, f); File.file?(path) && !File.symlink?(path) && File.size?(path) }
      raise "unexpected artifact contents in #{dir}"
    end
    line = "#{Digest::SHA256.file(File.join(dir, file)).hexdigest}  #{file}\n"
    raise "incorrect checksum for #{file}" unless File.binread(File.join(dir, "SHA256SUMS")) == line

    line
  end

  def verify_source(package, spec)
    package.verify
    gem = package.spec
    unless gem.file_name == spec.file_name && gem.extensions == spec.extensions &&
           gem.platform == Gem::Platform::RUBY && package.contents.sort == spec.files.sort
      raise "unexpected source gem"
    end

    Dir.mktmpdir do |dir|
      package.extract_files(dir)
      changed = spec.files.reject { |name| FileUtils.identical?(name, File.join(dir, name)) }
      raise "source gem differs from the checkout: #{changed.join(', ')}" unless changed.empty?
    end
  end

  def assemble(input, output)
    targets = ["source", *PLATFORMS]
    raise "unexpected candidate set" unless Dir.children(input).sort == targets.map { |t| "gem-#{t}" }.sort

    spec = Native.spec
    files = targets.map do |target|
      dir = File.join(input, "gem-#{target}")
      file = target == "source" ? spec.file_name : "#{spec.full_name}-#{target}.gem"
      line = checksum(dir, file)
      path = File.join(dir, file)
      package = Gem::Package.new(path)
      if target == "source"
        verify_source(package, spec)
      else
        Native.verify_package(package, target, Native.required_abis(target))
      end
      [path, line]
    end

    Dir.mkdir(output)
    files.each { |path, _| FileUtils.cp(path, output) }
    File.write(File.join(output, "SHA256SUMS"), files.map(&:last).join)
  end
end

if $PROGRAM_NAME == __FILE__
  abort "usage: ruby script/candidates.rb" unless ARGV.empty?
  Candidates.assemble("artifacts", "dist")
end
