require "tmpdir"
require "fileutils"
require_relative "sync_site_releases"

def refuses(message)
  yield
  abort "Accepted invalid release data"
rescue RuntimeError => error
  raise unless error.message == message
end

# Replay two previously published version pairs against copies of the real
# guides. Use distinguishable synthetic digests to catch mismatched examples.
def lock(beta, digit)
  %w[amber grant asset_pipeline mica beryl mysql].zip([beta, "0.31.0", "0.37.0", "0.10.6", "0.2.10", "0.22.0"])
    .each_with_index.to_h do |(key, version), index|
    hex = (digit + index).to_s(16)
    [key, {"version" => version, "commit" => hex * 40, "checksum" => "sha256-v2:#{hex * 64}"}]
  end
end

tools = {"amber_cli" => "2.0.28", "minecart" => "2025.11.25.13", "crystal_alpha" => "1.22.3-incremental-11"}
feed = SiteReleases::TOOLS.map do |key, project|
  {"project" => project, "tag_name" => "v#{tools.fetch(key)}", "published_at" => "2026-12-21T00:00:00Z"}
end
feed << feed.first.merge("tag_name" => "v2.0.27", "published_at" => "2026-12-13T00:00:00Z")
raise unless SiteReleases.catalog_versions(feed.reverse) == tools
pins = lock("2.0.0-beta.22", 1)
sums = {"crystal_alpha" => "a" * 64, "minecart" => "b" * 64, "amber_cli" => "c" * 64}
paths = InstallPage::GUIDES + [SiteReleases::DECLARATIONS]
pins["amber"]["version"] += ".1"
pins["gemma"] = {"version" => "0.8.0", "commit" => "e" * 40, "checksum" => "sha256-v2:#{"e" * 64}", "minimum_crystal" => "1.22.3"}
migration = "docs/v2/migration-guide/index.md"
history = File.read(migration)[/^## From beta.*?(?=^## From Amber 1.x)/m] or raise "Missing upgrade history"
# A beta.22 app can pin crystal-db directly alongside the CLI's shards.
direct_pins = {"grant" => "0.32.5", "db" => "0.15.0"}
upgrade = history.split.join(" ")
unless upgrade.include?("compare the version and checksum only for changed shards listed in " \
                        "[the CLI lock](https://github.com/amberframework/amber_cli/blob/v2.0.33/scripts/pinned_releases.lock.yml)")
  raise "The CLI lock cannot verify #{direct_pins.keys - pins.keys}"
end
unless upgrade.include?("If you pin crystal-db directly, compare the `db` version (`#{direct_pins['db']}`) and checksum with " \
                        "[Grant's released lock](https://github.com/crimson-knight/grant/blob/v#{direct_pins['grant']}/shard.lock)")
  raise "Missing crystal-db verification against Grant's lock"
end
# Amber brings in Mica by version, so an ordinary app's lock has no commit for it.
unless upgrade.include?("Where your `shard.lock` also records a commit, compare the full commit. Mica and Beryl usually have none,")
  raise "The upgrade asks for a commit that Mica's lock entry does not have"
end
Dir.mktmpdir do |dir|
  paths.each do |path|
    FileUtils.mkdir_p(File.join(dir, File.dirname(path)))
    FileUtils.cp(path, File.join(dir, path))
  end
  Dir.chdir(dir) do
    before = paths.map { |path| File.read(path) }
    refuses("amber_cli: catalog 2.0.28, formula 2.0.27") do
      SiteReleases.refresh(tools, tools.merge("amber_cli" => "2.0.27"), pins, sums)
    end
    %w[2.0.0-beta.22. 2.0.0-beta.22.1.2].each do |version|
      refuses("Invalid amber version") { SiteReleases.validate(tools, tools, lock(version, 1)) }
    end
    %w[commit checksum].each do |field|
      refuses("Invalid grant #{field}") do
        SiteReleases.refresh(tools, tools, pins.merge("grant" => pins["grant"].merge(field => pins["grant"][field].chop)), sums)
      end
    end
    # GitHub gave no digest, or a cut one, for a release the page must name.
    ["", "c" * 63].each do |checksum|
      refuses("Invalid amber_cli-darwin-arm64.tar.gz checksum") do
        SiteReleases.refresh(tools, tools, pins, sums.merge("amber_cli" => checksum))
      end
    end
    raise "Rejected input changed the guides" unless paths.map { |path| File.read(path) } == before
    SiteReleases.refresh(tools, tools, pins, sums)
    tools["amber_cli"] = "2.0.29"
    template = File.read("docs/v2/guides/web-template/index.md")
    raise "Missing Gemma pin" unless template.include?("commit: #{'e' * 40} # v0.8.0")
    raise "Stale Crystal floor" unless template.include?('crystal: ">= 1.22.3, < 2.0"')
    raise "Missing patch version" unless File.read("docs/v2/cli/new.md").include?("2.0.0-beta.22.1` in this example")
    pins = lock("2.0.0-beta.23", 7).merge("gemma" => pins.fetch("gemma").merge("commit" => "f" * 40))
    pins["mica"]["version"] = "0.10.5"
    updated = SiteReleases.refresh(tools, tools, pins, {"amber_cli" => "d" * 64}, today: "2026-12-22")
    raise "Missed #{paths - updated}" unless paths == updated
    paths.each do |path|
      text = File.read(path)
      raise path unless text.include?("amber: 2.0.0-beta.23, amber_cli: 2.0.29") && text.include?("written_on: 2026-12-22")
      raise "Stale CLI in #{path}" if text.include?("2.0.28")
      raise "Stale framework in #{path}" if text.include?("2.0.0-beta.22") && ![migration, InstallPage::PAGE].include?(path)
    end
    raise "Stale Gemma pin" unless File.read("docs/v2/guides/web-template/index.md").include?("commit: #{'f' * 40} # v0.8.0")
    page = File.read(InstallPage::PAGE)
    raise unless page.include?("| Mica | XML request bodies |") && page.include?("| Mica | `0.10.5`") && page.include?("cites: [0.10.5,")
    raise unless page.include?("v2.0.29/scripts/pinned_releases.lock.yml") && page.include?(pins["amber"]["checksum"])
    SiteReleases::ARCHIVES.each do |key, (repository, file)|
      raise "Stale #{key} archive" unless page.include?("=https://github.com/#{repository}/releases/download/v#{tools[key]}\n") &&
                                          page.include?("#{sums.merge('amber_cli' => 'd' * 64)[key]}  #{file}\n")
    end
    raise "Stale compiler folder" unless page.scan(%r{\$HOME/agent-crystal/([^/"\n]+)}).flatten == [tools["crystal_alpha"]] * 2
    raise "Asked for archives the page already names" unless SiteReleases.archive_checksums(page, tools).empty?
    raise unless File.read(migration).include?(history)
    raise unless File.read("docs/v2/cli/new.md").include?("`2.0.0-beta.23` in this example")
    raise "Second run changed files" unless SiteReleases.refresh(tools, tools, pins, {}, today: "2026-12-23").empty?
  end
end
puts "Two release refreshes, all starter guides, history, malformed pins and unchanged rerun passed"

# The scheduled workflow already collected these files with its GitHub token.
page = File.read(InstallPage::PAGE)
current = YAML.safe_load(page[/^written_for: .+$/]).fetch("written_for")
file = "amber_cli-darwin-arm64.tar.gz"
["  wrong=", "  # cli="].each do |replacement|
  refuses("#{InstallPage::PAGE}: expected one #{file} download and checksum") do
    SiteReleases.update_archives(page.sub("  cli=", replacement), current, {})
  end
end
["  prefix=", "export PATH="].each do |prefix|
  refuses("#{InstallPage::PAGE}: expected compiler prefix and PATH") do
    SiteReleases.update_archives(page.sub(prefix, "other="), current, {})
  end
end
Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    versions = current.merge("amber_cli" => "2.9.99")
    url = SiteReleases.archive_url("amber_cli", versions["amber_cli"])
    asset = {"asset_title" => file, "download_url" => "#{url}/#{file}", "github_reported_digest" => "sha256:#{'a' * 64}"}
    release = {"tag_name" => "v2.9.99", "list_of_assets" => [asset]}
    repo = {"repository" => "amberframework/amber_cli", "list_of_releases" => [release]}
    path = "public/release-tracker/current/snapshot.json"
    FileUtils.mkdir_p(File.dirname(path))
    [asset, asset.merge("download_url" => "wrong"), asset.merge("github_reported_digest" => "a" * 64),
     asset.merge("github_reported_digest" => nil), asset.merge("github_reported_digest" => "sha256:#{'a' * 63}")].each do |candidate|
      release["list_of_assets"] = [candidate]
      File.write(path, JSON.generate("repositories" => [repo]))
      if candidate == asset
        raise "Wrong snapshot checksum" unless SiteReleases.archive_checksums(page, versions) == {"amber_cli" => "a" * 64}
      else
        refuses("Invalid #{file} checksum") { SiteReleases.archive_checksums(page, versions) }
      end
    end
  end
end
# Each tool changes independently. A repeated rejection leaves the original page intact.
started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
page = File.read(InstallPage::PAGE)
keys = SiteReleases::ARCHIVES.keys
current = YAML.safe_load(page[/^written_for: .+$/]).fetch("written_for")
future = {"crystal_alpha" => "1.22.4-incremental-101", "minecart" => "2027.01.01.1", "amber_cli" => "2.1.100"}
states = [false, true].product([:valid, :missing, :cut], [:complete, :address, :checksum])
cases = successes = 0
states.repeated_permutation(3) do |combination|
  cases += 1
  text = page.dup
  versions = {}
  digests = {}
  expected = page.dup
  error = nil
  keys.zip(combination).each_with_index do |(key, (moved, digest, section)), index|
    _, file = SiteReleases::ARCHIVES.fetch(key)
    url = SiteReleases.archive_url(key, current.fetch(key))
    sum = page.lines.find { |line| line.end_with?("  #{file}\n") } or raise file
    version = versions[key] = (moved ? future : current).fetch(key)
    hex = (index + 1).to_s * 64
    digests[key] = digest == :cut ? hex.chop : hex unless digest == :missing
    text.sub!(url, "") if section == :address
    text.sub!(sum, "") if section == :checksum
    error ||= "#{InstallPage::PAGE}: expected one #{file} download and checksum" unless section == :complete
    next unless moved
    error ||= "Invalid #{file} checksum" unless digest == :valid
    expected.sub!(url, SiteReleases.archive_url(key, version))
    expected.sub!(sum, "#{hex}  #{file}\n")
    expected.gsub!("$HOME/agent-crystal/#{current[key]}", "$HOME/agent-crystal/#{version}") if key == "crystal_alpha"
  end
  original = text.dup
  2.times do |run|
    begin
      result = SiteReleases.update_archives(text.freeze, versions, run == 1 && !error ? {} : digests)
    rescue RuntimeError => exception
      raise unless exception.message == error && text == original
      next
    end
    raise "Accepted #{combination}: #{error}" if error
    raise "Wrong page for #{combination}, run #{run + 1}" unless result == expected
    text = result
  end
  successes += 1 unless error
end
raise "Incomplete walk" unless cases == 5832 && successes == 64
puts "%d cases twice, %d valid, %d refused, %.3f seconds" % [cases, successes, cases - successes, Process.clock_gettime(Process::CLOCK_MONOTONIC) - started]
