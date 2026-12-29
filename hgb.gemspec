# frozen_string_literal: true

source_version = File.read("package.blood")[/version:\s*"([^"]+)"/, 1]
version = ENV.fetch("HGB_GEM_VERSION", source_version)
raise "package.blood is missing a version" unless version

Gem::Specification.new do |spec|
  spec.name = "hgb"
  spec.version = version
  spec.platform = Gem::Platform.new(ENV.fetch("HGB_GEM_PLATFORM"))
  spec.summary = "Ahead-of-time compiler for a practical subset of Ruby"
  spec.description = "hgb compiles Ruby programs to native executables using its bundled Blood toolchain."
  spec.authors = ["elcuervo"]
  spec.email = ["elcuervo@elcuervo.net"]
  spec.homepage = "https://hgb.dev/"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.0"
  spec.bindir = "exe"
  spec.executables = %w[hgb hirb]
  spec.files = %w[package.blood exe/hgb exe/hirb] + Dir["libexec/**/*"].select { |path| File.file?(path) }
  spec.require_paths = ["libexec"]
end
