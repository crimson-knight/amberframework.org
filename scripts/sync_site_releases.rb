require "json"
require "date"
require_relative "check_install_page"

# Keep the CLI's starter and its GitHub release separate from the latest
# releases of individual dependencies. They can ship on different days.
module SiteReleases
  PUBLISHER = "scripts/release_tracking/when_repositories_are_checked_then_publish_snapshot.py"
  DECLARATIONS = "scripts/version_declarations.yml"
  TOOLS = {"amber_cli" => "Amber CLI", "minecart" => "Minecart", "crystal_alpha" => "Crystal Alpha"}
  COMPANIONS = {"Mica" => "mica", "Beryl" => "beryl", "`mysql` (crimson-knight/crystal-mysql)" => "mysql"}

  # The three downloads of "Release archives for macOS 15" on the install page.
  ARCHIVES = {
    "crystal_alpha" => ["crimson-knight/crystal", "crystal-alpha-darwin-arm64.tar.gz"],
    "minecart" => ["crimson-knight/shards", "minecart-darwin-arm64.tar.gz"],
    "amber_cli" => ["amberframework/amber_cli", "amber_cli-darwin-arm64.tar.gz"]
  }

  def self.catalog_versions(releases)
    newest = releases.group_by { |entry| entry.fetch("project") }.transform_values do |entries|
      entries.max_by { |entry| entry.fetch("published_at") }.fetch("tag_name").delete_prefix("v")
    end
    TOOLS.transform_values { |project| newest.fetch(project) }
  end

  PIN_VERSION = /\d+\.\d+\.\d+(?:-(?:beta|rc)\.\d+(?:\.\d+)?)?/

  def self.validate(versions, formulas, pins)
    versions.each do |key, version|
      raise "#{key}: catalog #{version}, formula #{formulas.fetch(key)}" unless version == formulas.fetch(key)
    end
    keys = %w[amber grant asset_pipeline mica beryl mysql]
    keys << "gemma" if pins.key?("gemma")
    keys.each do |key|
      pin = pins.fetch(key)
      raise "Invalid #{key} commit" unless /\A[0-9a-f]{40}\z/.match?(pin.fetch("commit"))
      raise "Invalid #{key} version" unless /\A#{PIN_VERSION}\z/.match?(pin.fetch("version"))
      raise "Invalid #{key} checksum" unless /\Asha256-v2:[0-9a-f]{64}\z/.match?(pin.fetch("checksum"))
    end
  end

  def self.update_installation(text, pins)
    companions = COMPANIONS.values.map { |key| pins.fetch(key).fetch("version") }
    text = text.sub(/^cites: \[[^,\n]+, [^,\n]+, [^,\n]+, /, "cites: [#{companions.join(', ')}, ")
    COMPANIONS.each do |label, key|
      pin = pins.fetch(key)
      text = text.sub(/^\| #{Regexp.escape(label)} \| `[\d.]+` \| `[a-f0-9]{40}` \|$/, "| #{label} | `#{pin['version']}` | `#{pin['commit']}` |")
    end
    text.sub(/^(grep -A3 '\^  amber:' shard.lock +# checksum: ).+$/) { "#{$1}#{pins['amber']['checksum']}" }
  end

  def self.archive_url(key, version)
    "https://github.com/#{ARCHIVES.fetch(key).first}/releases/download/v#{version}"
  end

  # GitHub records the SHA-256 of every release file. Ask only for the releases
  # the page does not name yet.
  def self.archive_checksums(page, versions)
    changed = ARCHIVES.reject { |key, _| page.match?(/=#{Regexp.escape(archive_url(key, versions.fetch(key)))}$/) }
    changed.to_h do |key, (repository, file)|
      url = "https://api.github.com/repos/#{repository}/releases/tags/v#{versions.fetch(key)}"
      body, status = Open3.capture2("curl", "-fsSL", "--retry", "3", url)
      raise "Cannot read #{url}" unless status.success?
      asset = JSON.parse(body).fetch("assets").find { |entry| entry.fetch("name") == file }
      [key, asset ? asset["digest"].to_s.delete_prefix("sha256:") : ""]
    end
  end

  def self.update_archives(text, versions, checksums)
    ARCHIVES.each do |key, (repository, file)|
      address = %r{(=https://github\.com/#{repository}/releases/download/v)(.+)$}
      sum = /^[0-9a-f]{64}(  #{Regexp.escape(file)})$/
      raise "#{InstallPage::PAGE}: expected one #{file} download and checksum" unless text.scan(address).size == 1 && text.scan(sum).size == 1
      version = versions.fetch(key)
      next if text[address, 2] == version
      raise "Invalid #{file} checksum" unless /\A[0-9a-f]{64}\z/.match?(checksums[key].to_s)
      text = text.sub(address) { "#{$1}#{version}" }.sub(sum) { "#{checksums[key]}#{$1}" }
    end
    text.gsub(%r{(\$HOME/agent-crystal/)[^/"\n]+}) { "#{$1}#{versions.fetch('crystal_alpha')}" }
  end

  def self.update_guide(path, text, versions, pins, checksums, today)
    targets = pins.transform_values { |pin| pin.fetch("version") }.merge(versions)
    updated = text.sub(/^written_for: .+$/) do |line|
      line.gsub(/(\w+): ([\d.]+(?:-[\w.-]+)?)/) { "#{$1}: #{targets.fetch($1)}" }
    end
    # The CLI started bundling Gemma with its own compiler requirement.
    if pins.key?("gemma") && path.end_with?("/guides/web-template/index.md") && !updated.include?("  gemma:\n")
      updated.sub!(/^written_for: (.+)\}$/) { "written_for: #{$1}, gemma: #{targets.fetch('gemma')}}" }
      updated.sub!(/^  asset_pipeline:$/) { "  gemma:\n    github: crimson-knight/gemma\n    commit: #{pins['gemma']['commit']} # v#{targets['gemma']}\n  asset_pipeline:" }
    end
    # Only the direct upgrade and starter sections follow today's CLI.
    # Earlier migration instructions belong to the release they describe.
    start = path.end_with?("/migration-guide/index.md") ? updated.index("## From Amber 1.x to 2.0") : updated.index("\n# ")
    raise "Cannot locate starter section in #{path}" unless start
    body = updated[start..]
    cli = versions.fetch("amber_cli")
    body.gsub!(/(CLI `?|amber_cli\/blob\/v|docs\/releases\/)2\.\d+\.\d+/) { "#{$1}#{cli}" }
    {"Amber" => "amber", "Grant" => "grant", "asset_pipeline" => "asset_pipeline", "Asset Pipeline" => "asset_pipeline"}.each do |label, key|
      body.gsub!(/(#{label} `)#{PIN_VERSION}`/) { "#{$1}#{targets[key]}`" }
    end
    body.gsub!(/(for \(`)#{PIN_VERSION}(` in this example\))/) { "#{$1}#{targets['amber']}#{$2}" }
    body.gsub!(%r{grant/blob/v\d+\.\d+\.\d+/}) { "grant/blob/v#{targets['grant']}/" }
    if pins.key?("gemma")
      floors = %w[amber grant gemma asset_pipeline].map { |key| pins.fetch(key)["minimum_crystal"] }.compact
      raise "Invalid Crystal minimum" unless pins["gemma"]["minimum_crystal"] && floors.all? { |v| /\A\d+\.\d+\.\d+\z/.match?(v) }
      minimum = floors.max_by { |v| v.split(".").map(&:to_i) }
      body.gsub!(/>= \d+\.\d+\.\d+, < 2\.0/, ">= #{minimum}, < 2.0")
    end
    body.gsub!(/^(  (amber|grant|gemma|asset_pipeline):\n    github: .+\n    commit: ).+$/) do
      "#{$1}#{pins.fetch($2).fetch('commit')} # v#{targets.fetch($2)}"
    end
    updated = updated[0...start] + body
    if path == InstallPage::PAGE
      updated = update_archives(update_installation(updated, pins), versions, checksums)
    end
    updated.sub!(/^written_on: .+$/, "written_on: #{today}") if updated != text
    InstallPage.check_guide(path, updated, cli, pins)
    updated
  end

  def self.refresh(versions, formulas, pins, checksums, today: Time.now.utc.to_date)
    validate(versions, formulas, pins)
    changes = {}
    InstallPage::GUIDES.each do |path|
      text = File.read(path)
      updated = update_guide(path, text, versions, pins, checksums, today)
      InstallPage.check_page(path, updated)
      if path == InstallPage::PAGE
        InstallPage.check_versions(updated, versions)
        InstallPage.check_starter(updated, pins)
      end
      changes[path] = updated if updated != text
    end
    source = File.read(DECLARATIONS)
    declaration = "  written_for: {amber: #{pins['amber']['version']}, amber_cli: #{versions['amber_cli']}}"
    old = source[/^README\.md:\n(  written_for: .+)$/, 1] or raise "Missing README declaration"
    if old != declaration
      changes[DECLARATIONS] = source.sub(/^README\.md:\n  written_for: .+\n  written_on: .+$/, "README.md:\n#{declaration}\n  written_on: #{today}")
    end
    changes.each { |path, text| File.write(path, text) }
    changes.keys
  end

  def self.perform(guides_only: false)
    unless guides_only
      system("python3", PUBLISHER, "--changes-only", exception: true)
    end
    versions = catalog_versions(JSON.parse(File.read("config/github_releases.json")).fetch("releases"))
    formulas = InstallPage.released_versions
    pins = InstallPage.starter_pins(formulas.fetch("amber_cli"))
    checksums = archive_checksums(File.read(InstallPage::PAGE), versions)
    changes = refresh(versions, formulas, pins, checksums)
    puts "Updated #{changes.size} guide and declaration files"
    InstallPage.verify
    system("crystal-alpha", "run", "scripts/check_version_references.cr", exception: true) unless guides_only
  end
end

SiteReleases.perform(guides_only: ARGV == ["--guides-only"]) if $PROGRAM_NAME == __FILE__
