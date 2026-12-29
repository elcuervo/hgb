# frozen_string_literal: true

require_relative "tools/release/release"

platform = ENV.fetch("HGB_GEM_PLATFORM")
abort "unsupported gem platform: #{platform}" unless HgbRelease::PLATFORMS.value?(platform)

Gem::Specification.new do |spec|
  spec.name = "hgb"
  spec.version = HgbRelease::GEM_VERSION
  spec.metadata = { "hgb_version" => HgbRelease::VERSION }
  spec.platform = Gem::Platform.new(platform)
  spec.summary = "Ahead-of-time compiler for a practical subset of Ruby"
  spec.description = "hgb compiles Ruby programs to native executables using its bundled Blood toolchain."
  spec.authors = ["elcuervo"]
  spec.email = ["elcuervo@elcuervo.net"]
  spec.homepage = "https://hgb.dev/"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.0"
  spec.bindir = "exe"
  spec.executables = %w[hgb hirb]
  spec.files = %w[exe/hgb exe/hirb exe/launch.rb] + Dir["libexec/*.tar.gz"]
  spec.require_paths = ["libexec"]
end
