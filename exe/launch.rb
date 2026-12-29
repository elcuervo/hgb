# frozen_string_literal: true

# RubyGems' tar writer cannot represent the long paths in Blood's sealed
# std-store. Ship the original release archive and share install.sh's cache,
# without touching the user's active ~/.hgb/bin link.
module HgbLauncher
  def self.complete?(root)
    %w[bin/hgb bin/hirb libexec/hgb libexec/blood/blood].all? do |path|
      File.executable?(File.join(root, path))
    end
  end

  def self.install(archive, root)
    require "digest/sha2"
    require "fileutils"
    require "tmpdir"
    unless Digest::SHA256.file(archive).hexdigest == File.basename(root)
      abort "hgb: native archive checksum mismatch"
    end
    versions = File.dirname(root)
    FileUtils.mkdir_p(versions, mode: 0o700)
    Dir.mktmpdir(".install.", versions) do |stage|
      system("tar", "-xzf", archive, "-C", stage, exception: true)
      package = File.join(stage, "hgb")
      abort "hgb: incomplete native package" unless complete?(package)
      begin
        File.rename(package, root)
      rescue Errno::ENOTEMPTY, Errno::EEXIST
        # A concurrent first invocation may have finished the same install.
        raise unless complete?(root)
      end
    end
  end

  def self.run(command)
    dir = File.expand_path("../libexec", __dir__)
    archive = Dir.glob("*.tar.gz", base: dir).fetch(0)
    root = File.join(Dir.home, ".hgb", "versions", File.basename(archive, ".tar.gz"))
    install(File.join(dir, archive), root) unless complete?(root)
    executable = File.join(root, "bin", command)
    exec [executable, command], *ARGV
  end
end
