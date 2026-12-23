# Run from the repository root with Ubuntu's archive keyring as the argument.
require "digest"
require "open3"
require "tmpdir"

module ToolchainSnapshot
  SIGNER = "F6ECB3762474EDA9D21B7022871920D1991BC93C"

  def self.check_lock(lock, packages)
    raise "Empty toolchain lock" if lock.empty?

    lock.each_line do |line|
      package, version, digest, extra = line.split
      raise "Invalid package pin: #{line.strip}" if extra || !digest&.match?(/\A[0-9a-f]{64}\z/)
      actual = packages[[package, version]]
      raise "Missing package: #{package}=#{version}" unless actual
      raise "SHA256 mismatch: #{package}=#{version}" unless digest == actual
    end
  end

  def self.read_index(path, wanted, packages)
    IO.popen(["xz", "-dc", path]) do |index|
      index.each_line("\n\n") do |record|
        package = record[/^Package: (.+)$/, 1]
        next unless wanted.include?(package)

        version = record[/^Version: (.+)$/, 1]
        packages[[package, version]] = record[/^SHA256: (.+)$/, 1]
      end
    end
    raise "Cannot decompress #{path}" unless $?.success?
  end

  def self.verify(keyring)
    installer = File.read("scripts/install_pinned_toolchain.sh")
    base = installer[%r{^snapshot=(https://snapshot\.ubuntu\.com/ubuntu/\d{8}T\d{6}Z)$}, 1]
    raise "Missing dated Ubuntu snapshot" unless base

    lock = File.read("config/toolchain_packages.lock")
    wanted = lock.lines.map { |line| line.split.first }
    packages = {}
    Dir.mktmpdir do |folder|
      %w[noble noble-updates noble-security].each do |suite|
        url = "#{base}/dists/#{suite}"
        release = File.join(folder, "InRelease")
        system("curl", "-fsSL", "--retry", "3", "#{url}/InRelease", "-o", release, exception: true)
        status, result = Open3.capture2("gpgv", "--keyring", File.expand_path(keyring), "--status-fd", "1", release)
        unless result.success? && status.include?("VALIDSIG #{SIGNER} ") && File.readlines(release).include?("Suite: #{suite}\n")
          raise "Invalid signed release: #{suite}"
        end

        %w[main universe].each do |component|
          relative = "#{component}/binary-amd64/Packages.xz"
          path = File.join(folder, "Packages.xz")
          expected = File.read(release)[/^ ([a-f0-9]{64}) +\d+ #{Regexp.escape(relative)}$/, 1]
          system("curl", "-fsSL", "--retry", "3", "#{url}/#{relative}", "-o", path, exception: true)
          raise "Invalid index: #{suite}/#{relative}" unless Digest::SHA256.file(path).hexdigest == expected

          read_index(path, wanted, packages)
        end
      end
    end
    check_lock(lock, packages)
    puts "#{wanted.size} pinned versions and SHA256 digests verified against #{base}"
  end
end

ToolchainSnapshot.verify(ARGV.fetch(0)) if $PROGRAM_NAME == __FILE__
