# frozen_string_literal: true

require "rubygems"

module HgbRelease
  GEM_FILES = %w[
    exe/hgb exe/hirb exe/launch.rb
    lib/hgb.rb lib/hgb/config.rb lib/hgb/rake_task.rb
  ].freeze
  PLATFORMS = {
    "macos-arm64" => "arm64-darwin",
    "linux-arm64" => "aarch64-linux",
    "linux-x86_64" => "x86_64-linux"
  }.freeze

  manifest = File.read(File.expand_path("../../package.blood", __dir__))
  VERSION = manifest[/^\s*version:\s*"([^"]+)"/, 1]
  unless VERSION&.match?(/\A\d+\.\d+\.\d+(?:-[a-zA-Z0-9]+(?:[.-][a-zA-Z0-9]+)*)?\z/)
    abort "missing or invalid hgb version in package.blood"
  end
  GEM_VERSION = Gem::Version.new(VERSION).to_s
  if ENV["GITHUB_REF_TYPE"] == "tag" && ENV["GITHUB_REF_NAME"] != "v#{VERSION}"
    abort "release tag #{ENV['GITHUB_REF_NAME'].inspect} does not match package.blood (expected v#{VERSION})"
  end
  abort "hgb packaging requires Ruby 3.0+ on PATH" if Gem.ruby_version < Gem::Version.new("3.0")

  def self.platform(host)
    PLATFORMS.fetch(host) { abort "unsupported release host: #{host}" }
  end

  def self.filename(host)
    "hgb-#{GEM_VERSION}-#{platform(host)}.gem"
  end

  def self.verify(spec, host)
    abort "wrong gem name: #{spec.name}" unless spec.name == "hgb"
    abort "wrong gem version: #{spec.version}" unless spec.version.to_s == GEM_VERSION
    abort "wrong hgb version in gem" unless spec.metadata["hgb_version"] == VERSION
    abort "wrong gem platform: #{spec.platform}" unless spec.platform.to_s == platform(host)
    abort "wrong gem executables" unless spec.executables.sort == %w[hgb hirb]
    abort "wrong gem load path" unless spec.require_paths == ["lib"]
  end

  def self.verify_package(directory, host)
    require "rubygems/package"
    file = File.join(directory, filename(host))
    spec = Gem::Package.new(file).spec
    verify(spec, host)
    archive = "hgb-#{host}.tar.gz"
    digest = File.read(File.join(directory, "#{archive}.sha256")).split.first
    expected = GEM_FILES + ["libexec/#{digest}.tar.gz"]
    unless digest&.match?(/\A[0-9a-f]{64}\z/) && spec.files.sort == expected.sort
      abort "unexpected payload or wrong native archive for #{file}"
    end
    file
  end
end

if $PROGRAM_NAME == __FILE__
  case ARGV.shift
  when "version"
    puts HgbRelease::VERSION
  when "platform"
    platform = HgbRelease.platform(ARGV.fetch(0))
    abort "expected #{platform}, running on #{Gem::Platform.local}" unless Gem::Platform.new(platform) === Gem::Platform.local
    puts platform
  when "filename"
    puts HgbRelease.filename(ARGV.fetch(0))
  when "verify"
    puts HgbRelease.verify_package(*ARGV)
  when "installed"
    HgbRelease.verify(Gem::Specification.find_by_name("hgb"), ARGV.fetch(0))
  when "verify-all"
    directory = ARGV.fetch(0)
    expected = HgbRelease::PLATFORMS.keys.map { |host| HgbRelease.verify_package(directory, host) }
    abort "unexpected release gems" unless Dir.glob(File.join(directory, "*.gem")).sort == expected.sort
  else
    abort "expected version, platform HOST, filename HOST, verify DIRECTORY HOST, installed HOST, or verify-all DIRECTORY"
  end
end
