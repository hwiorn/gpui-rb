Gem::Specification.new do |spec|
  spec.name = "gpui"
  spec.version = "0.0.1.pre.3"
  spec.authors = ["Tim Lee"]
  spec.email = ["hwiorn@gmail.com"]
  spec.summary = "Typed Ruby UI tree builder and native GPUI renderer"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2"
  spec.bindir = "bin"
  spec.executables = ["gpui"]
  spec.extensions = ["ext/gpui/Cargo.toml"]
  spec.add_dependency "json", ">= 2", "< 4"
  spec.add_dependency "rexml", "~> 3.4"
  spec.files = Dir["docs/coverage.md", "docs/api-map.md", "docs/release.md", "docs/notices.md", "docs/studio.md", "docs/elements.md",
                   "docs/element-methods.md", "docs/element-crate.md", "docs/native-sources.md",
                   "examples/*.rb", "examples/{gpui,awesome_gpui}/*.rb", "examples/gpui/media/*.{png,jpg,svg,gif}",
                   "examples/catalog.json", "examples/CATALOG.md", "bin/gpui", "CLI.md", "lib/**/*.rb",
                   "sig/**/*.rbs", "README.md", "LICENSE", "CREDITS.md",
                   "ext/gpui/LICENSE-APACHE", "ext/gpui/Cargo.{toml,lock}", "ext/gpui/build.rs",
                   "ext/gpui/windows/*", "ext/gpui/src/**/*.rs"]
end
