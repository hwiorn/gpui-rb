# frozen_string_literal: true

require "minitest/autorun"
require "yaml"
require "open3"
require "tmpdir"
require "bundler"
require_relative "../script/native"

class SurfaceWorkflowTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  HOSTS = {
    "arm64-darwin" => "macos-15", "x86_64-darwin" => "macos-15-intel",
    "x86_64-linux-gnu" => "ubuntu-24.04", "aarch64-linux-gnu" => "ubuntu-24.04-arm",
    "x64-mingw-ucrt" => "windows-2025", "aarch64-mingw-ucrt" => "windows-11-arm"
  }.freeze

  def workflow(name)
    YAML.safe_load_file(File.join(ROOT, ".github/workflows/#{name}.yml"))
  end

  def runs(job)
    job.fetch("steps").filter_map { |s| s["run"] }.join("\n")
  end

  # allium:GPUI/NativeChecks
  def test_pull_request_or_main_runs_only_headless_checks
    ci = workflow("ci")
    assert_equal %w[pull_request push workflow_call], ci.fetch("on").keys.sort
    assert_equal ["main"], ci.dig("on", "push", "branches")
    assert_equal ["test"], ci.fetch("jobs").keys
    job = ci.dig("jobs", "test")
    hosts = job.dig("strategy", "matrix", "include")
    assert_equal [%w[ubuntu-24.04 3.2], %w[ubuntu-24.04 3.4], %w[ubuntu-24.04 4.0], %w[macos-15 4.0]].sort,
                 hosts.map { |row| row.values_at("os", "ruby") }.sort
    assert_includes runs(job), "bundle exec ruby script/check.rb"
    refute_match(/GPUI_GUI_TESTS|lifecycle\.rb|script\/native\.rb|git push|gem push/, runs(job))
    assert job.fetch("steps").none? { |s| s["uses"].to_s.include?("upload-artifact") }
  end

  # allium:GPUI/NativeChecks
  def test_source_tests_validate_signatures_and_build_the_ruby_gem
    job = workflow("ci").fetch("jobs").fetch("test")
    assert_includes runs(job), "bundle exec rbs -I sig validate"
    assert_includes runs(job), "gem build gpui.gemspec"
    assert_includes runs(job), "bash script/ci_linux.sh build"
    assert_includes runs(job), "ffmpeg -version"
    assert_includes runs(job), "brew install ffmpeg"
    assert_includes runs(job), "apt-get install -y ffmpeg"
    deps = File.read(File.join(ROOT, "script/ci_linux.sh"))
    assert_includes deps, "libxkbcommon-x11-dev"
    assert_includes deps, "libwayland-dev"
    runner = File.read(File.join(ROOT, "script/check.rb"))
    assert_includes runner, "test/platform/{native,surface}_*.rb"
    lock = File.read(File.join(ROOT, "Gemfile.lock"))
    platforms = lock.split(/^PLATFORMS$/).last.split(/^DEPENDENCIES$/).first.split
    %w[ruby arm64-darwin x86_64-linux-gnu].each { |host| assert_includes platforms, host }
    assert_match(/^    prism \([\d.]+\)$/, lock, "Ruby 3.2 needs the source fallback")
  end

  # allium:GPUI/PlatformChecks
  def test_alpine_and_windows_build_and_load_the_extension
    data = workflow("platforms")
    assert_equal %w[push workflow_dispatch], data.fetch("on").keys.sort
    alpine, windows = data.fetch("jobs").values_at("alpine", "windows")
    assert_equal({ "x86_64-linux-musl" => "ubuntu-24.04", "aarch64-linux-musl" => "ubuntu-24.04-arm" },
                 alpine.dig("strategy", "matrix", "include").to_h { |row| row.values_at("platform", "os") })
    assert_includes runs(alpine), "sh script/ci_alpine.sh"
    script = File.read(File.join(ROOT, "script/ci_alpine.sh"))
    assert_includes script, "target-feature=-crt-static"
    assert_includes script, "script/check.rb"
    assert_match(/^export HOME=\/var\/[\w\/-]+$/, script, "a home of /root matches text inside the extension")
    assert_match(/check-host "\$PLATFORM".*native\.rb compile/m, script)
    assert_includes runs(alpine), "PLATFORM=${{ matrix.platform }}"
    assert_equal({ "x64-mingw-ucrt" => %w[windows-2025 x86_64-pc-windows-gnu],
                   "aarch64-mingw-ucrt" => %w[windows-11-arm aarch64-pc-windows-gnullvm] },
                 windows.dig("strategy", "matrix", "include").to_h { |row| [row["platform"], row.values_at("os", "rust")] })
    assert_match(/check-host \$\{\{ matrix\.platform \}\}.*native\.rb compile.*test\/native_demos\.rb/m, runs(windows))
    %w[json_store document].each { |name| assert_includes runs(windows), "test/#{name}_test.rb" }
    assert_includes runs(windows), "ucrt64/include", "the runner's LLVM does not know the headers of RubyInstaller"
  end

  # allium:GPUI/NativeChecks
  def test_read_only_workflows_do_not_leak_credentials_or_launch_the_desktop
    %w[ci native platforms].each do |name|
      data = workflow(name)
      assert_equal({ "contents" => "read" }, data.fetch("permissions"))
      data.fetch("jobs").each do |job_name, job|
        if name == "native" && job_name == "release"
          assert_equal({ "contents" => "write" }, job.fetch("permissions"))
          assert_equal "github.event_name == 'push' && startsWith(github.ref, 'refs/tags/v')", job.fetch("if")
          refute_match(/gem push|GPUI_GUI_TESTS|lifecycle\.rb|\bsecrets\./, runs(job))
          next
        end
        if name == "native" && %w[publish publish_existing].include?(job_name)
          assert_equal({ "contents" => "read", "id-token" => "write" }, job.fetch("permissions"))
          assert_equal "release", job.fetch("environment")
          expected_if = if job_name == "publish"
                          "github.event_name == 'push' && startsWith(github.ref, 'refs/tags/v')"
                        else
                          "github.event_name == 'workflow_dispatch' && inputs.publish_tag != ''"
                        end
          assert_equal expected_if, job.fetch("if")
          refute_match(/GPUI_GUI_TESTS|lifecycle\.rb|\bsecrets\./, runs(job))
          next
        end

        refute job.key?("permissions")
        next if job["uses"]

        assert_operator job.fetch("timeout-minutes"), :>, 0
        assert_equal false, job.dig("strategy", "fail-fast") if job["strategy"]
        checkout = job.fetch("steps").find { |s| s["uses"].to_s.start_with?("actions/checkout@") }
        assert_equal false, checkout.dig("with", "persist-credentials")
        refute_match(/gem push|gh release|GPUI_GUI_TESTS|lifecycle\.rb|\bsecrets\./, runs(job))
        job.fetch("steps").select { |s| s["uses"].to_s.start_with?("actions/upload-artifact@") }.each do |s|
          assert_equal "error", s.dig("with", "if-no-files-found")
        end
      end
    end
  end

  # allium:GPUI/NativeCandidates
  def test_native_candidate_matrix_pairs_each_abi_with_the_same_installed_runner
    native = workflow("native")
    assert_equal %w[push workflow_dispatch], native.fetch("on").keys.sort
    assert_equal ["v*"], native.dig("on", "push", "tags")
    jobs = native.fetch("jobs")
    assert_equal "./.github/workflows/ci.yml", jobs.dig("checks", "uses")
    assert_equal "gate", jobs.dig("checks", "needs")
    assert_equal "checks", jobs.dig("compile", "needs")
    %w[compile verify].each do |key|
      job = jobs.fetch(key)
      matrix = job.fetch("strategy").fetch("matrix")
      assert_equal Native::ABIS, matrix.fetch("ruby")
      assert_equal HOSTS, matrix.fetch("target").to_h { |t| [t.fetch("platform"), t.fetch("os")] }
      assert_equal HOSTS.size, matrix.fetch("target").size
      assert_equal %w[exclude ruby target], matrix.keys.sort
      skipped = matrix.fetch("exclude").group_by { |row| row.dig("target", "platform") }
                      .transform_values { |rows| rows.map { |row| row.fetch("ruby") } }
      unsupported = HOSTS.keys.to_h { |target| [target, Native::ABIS - Native.required_abis(target)] }
      assert_equal unsupported.reject { |_, abis| abis.empty? }, skipped
      assert_includes job.fetch("runs-on"), "matrix.target.os"
      assert_includes job.fetch("steps").map { |s| s.dig("with", "ruby-version") }.compact.join, "matrix.ruby"
    end
    assert_includes runs(jobs.fetch("compile")), "bash script/ci_linux.sh build"
    assert_includes runs(jobs.fetch("verify")), "bash script/ci_linux.sh runtime"
    assert_includes runs(jobs.fetch("compile")), "cargo fetch --locked"
    assert_includes runs(jobs.fetch("compile")), "ruby script/native.rb compile"
    assert_equal "compile", jobs.dig("package", "needs")
    assert_equal HOSTS.keys.sort, jobs.dig("package", "strategy", "matrix", "platform").sort
    assert_match(/native\.rb package "\$PLATFORM"$/, runs(jobs.fetch("package")), "each platform takes its own Rubies")
    rust = jobs.dig("compile", "strategy", "matrix", "target").to_h { |t| [t["platform"], t["rust"]] }.compact
    assert_equal({ "x64-mingw-ucrt" => "stable-x86_64-pc-windows-gnu",
                   "aarch64-mingw-ucrt" => "stable-aarch64-pc-windows-gnullvm" }, rust)
    assert_equal "package", jobs.dig("verify", "needs")
    assert_match(/Candidates\.checksum.*script\/verify_native\.rb .*--full/m, runs(jobs.fetch("verify")))
    refute_includes runs(jobs.fetch("verify")), "shasum", "the Windows runners do not have it"
    assert_equal "checks", jobs.dig("source", "needs")
    assert_match(/gem build gpui\.gemspec.*gem install .*--local.*test\/installed\.rb/m, runs(jobs.fetch("source")))
    assert_equal %w[source verify], jobs.dig("assemble", "needs").sort
    assert_includes runs(jobs.fetch("assemble")), "ruby script/candidates.rb"
    assert_equal %w[assemble publish release], jobs.select { |_, job|
      job.fetch("steps", []).any? { |step| step.dig("with", "name") == "verified-gems" }
    }.keys.sort
  end

  # allium:GPUI/NativeCandidates
  def test_runner_must_match_the_expected_abi_and_target_before_compiling_or_testing
    targets = workflow("native").fetch("jobs")
    %w[compile verify].each do |stage|
      job = targets.fetch(stage)
      assert_equal "${{ matrix.target.platform }}", job.dig("env", "PLATFORM")
      assert_equal "${{ matrix.ruby }}", job.dig("env", "ABI")
      commands = runs(job)
      check = commands.index('ruby script/native.rb check-host "$PLATFORM" "$ABI"')
      refute_nil check, "missing #{stage} host check"
      assert_operator check, :<, commands.index(stage == "compile" ? "ruby script/native.rb compile" : "Candidates.checksum")
    end
    abi = RUBY_VERSION.split(".").first(2).join(".")
    host = Native.platform
    [[host, abi, true], [host, "0.0", false], ["not-#{host}", abi, false]].each do |platform, expected, valid|
      _, err, status = Bundler.with_unbundled_env do
        Open3.capture3(RbConfig.ruby, "script/native.rb", "check-host", platform, expected, chdir: ROOT)
      end
      assert_equal valid, status.success?, err
      assert_match(/runner mismatch/, err) unless valid
    end
  end

  # allium:GPUI/NativeCandidates
  def test_reject_wrong_tag_before_a_single_build
    gate = runs(workflow("native").fetch("jobs").fetch("gate"))
    expected = "v#{Native.spec.version}"
    [%w[branch main], ["tag", expected], %w[tag v9.9.9], ["tag", "v$(false)"]].each do |type, name|
      env = { "GITHUB_REF_NAME" => name, "GITHUB_REF_TYPE" => type }
      _, err, status = Bundler.with_unbundled_env do
        Open3.capture3(env, "bash", "-eo", "pipefail", "-c", gate, chdir: ROOT)
      end
      assert_equal type == "branch" || name == expected, status.success?, "#{name}: #{err}"
    end
  end

  # allium:GPUI/NativeCandidates
  def test_verify_checksums_rejects_missing_extra_or_modified_artifacts
    require_relative "../script/candidates"

    assert_equal HOSTS.keys.sort, Candidates::PLATFORMS.sort
    assert_match(/verify_package\(package, target, Native\.required_abis\(target\)\)/, File.read("script/candidates.rb"))
    Dir.mktmpdir do |dir|
      file = Native.spec.file_name
      gem = File.join(dir, file)
      sum = File.join(dir, "SHA256SUMS")
      File.binwrite(gem, "candidate")
      assert_raises(RuntimeError) { Candidates.checksum(dir, file) }
      File.write(sum, "#{Digest::SHA256.file(gem).hexdigest}  #{file}\n")
      assert_equal File.read(sum), Candidates.checksum(dir, file)
      File.binwrite(gem, "modified")
      assert_raises(RuntimeError) { Candidates.checksum(dir, file) }
      File.binwrite(gem, "candidate")
      File.write(sum, "#{Digest::SHA256.file(gem).hexdigest}  ../#{file}\n")
      assert_raises(RuntimeError) { Candidates.checksum(dir, file) }
      File.write(sum, "#{Digest::SHA256.file(gem).hexdigest}  #{file}\n")
      File.binwrite(File.join(dir, "extra.gem"), "extra")
      assert_raises(RuntimeError) { Candidates.checksum(dir, file) }
      assert_raises(RuntimeError) { Candidates.assemble(dir, File.join(dir, "dist")) }
    end
  end

  # allium:GPUI/NativeCandidates
  def test_source_candidate_must_match_the_checkout_byte_for_byte
    require_relative "../script/candidates"

    Dir.mktmpdir do |dir|
      spec = Native.spec
      spec.files.each do |name|
        FileUtils.mkdir_p(File.join(dir, File.dirname(name)))
        FileUtils.cp(name, File.join(dir, name))
      end
      pack = lambda do
        capture_io { Dir.chdir(dir) { Gem::Package.build(spec.dup) } }
        Gem::Package.new(File.join(dir, spec.file_name))
      end
      Candidates.verify_source(pack.call, spec)
      File.write(File.join(dir, "lib/gpui.rb"), "# altered\n", mode: "a")
      error = assert_raises(RuntimeError) { Candidates.verify_source(pack.call, spec) }
      assert_match %r{lib/gpui\.rb}, error.message
    end
  end
end
