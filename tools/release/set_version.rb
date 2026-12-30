# frozen_string_literal: true

require "rubygems"

module HgbRelease
  ROOT = File.expand_path("../..", __dir__)
  VERSION_PATTERN = /\A(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)(?:-[a-zA-Z0-9]+(?:[.-][a-zA-Z0-9]+)*)?\z/

  def self.version
    ARGV.fetch(0) { abort "usage: ruby tools/release/set_version.rb VERSION" }
  end

  def self.gem_version(version)
    Gem::Version.new(version).to_s
  end

  def self.update(path, rules)
    full = File.join(ROOT, path)
    text = File.read(full)
    rules.each do |pattern, replacement|
      count = text.gsub!(pattern, replacement)
      abort "#{path}: no install command matched #{pattern.inspect}" unless count
    end
    File.write(full, text)
    puts "Updated #{path}"
  end

  def self.run
    version = self.version
    abort "invalid hgb VERSION: expected MAJOR.MINOR.PATCH or MAJOR.MINOR.PATCH-prerelease" unless version.match?(VERSION_PATTERN)
    gem_version = gem_version(version)
    tag = "v#{version}"

    File.write(File.join(ROOT, "VERSION"), "#{version}\n")
    puts "Updated VERSION"

    gem = [/gem install hgb(?: -v [0-9A-Za-z.-]+)?/, "gem install hgb -v #{gem_version}"]
    release_installer = [
      %r{releases/download/v[0-9A-Za-z.-]+/install\.sh},
      "releases/download/#{tag}/install.sh"
    ]
    pinned_flag = [/sh -s -- --version v[0-9A-Za-z.-]+/, "sh -s -- --version #{tag}"]
    just_release = [/\bjust release [0-9A-Za-z.-]+/, "just release #{version}"]

    update("docs/development.md", [gem, release_installer, pinned_flag, just_release])
  end
end

HgbRelease.run if $PROGRAM_NAME == __FILE__
