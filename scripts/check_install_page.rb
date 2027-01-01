# Compare the guide with the public formulas as data. Homebrew verifies the
# actual downloads when the install job runs the guide on a clean runner.
require "open3"
require "yaml"

module InstallPage
  PAGE = "docs/v2/getting-started/installation.md"
  GUIDES = %w[index beta-support getting-started/index getting-started/installation
              cli/index cli/new migration-guide/index guides/web-template/index
              guides/assets/index guides/assets/configuration guides/assets/import-maps].map { |slug| "docs/v2/#{slug}.md" }
  FORMULAS = {
    "crystal_alpha" => "crimson-knight/agent-crystal/agent-crystal",
    "minecart" => "amberframework/amber_cli/minecart",
    "amber_cli" => "amberframework/amber_cli/amber_cli"
  }
  INSTALL = [
    "brew tap crimson-knight/agent-crystal",
    "brew tap amberframework/amber_cli",
    "brew trust --formula #{FORMULAS.values.join(' ')}",
    "brew install #{FORMULAS.fetch('amber_cli')}"
  ]
  RECOVERY = [
    'git -C "$(brew --repo crimson-knight/agent-crystal)" checkout main',
    'git -C "$(brew --repo amberframework/amber_cli)" checkout main',
    "brew update",
    "brew upgrade #{FORMULAS.fetch('amber_cli')}"
  ]
  PAGES = %w[README.md public/llms.txt docs/**/*.md blog/**/*.{md,yml}
             site_content/**/*.{md,html} src/**/*.{cr,ecr} docs/versions.yml]

  def self.download(path)
    source, status = Open3.capture2("curl", "-fsSL", "--retry", "3", "https://raw.githubusercontent.com/#{path}")
    raise "Cannot read #{path}" unless status.success?
    source
  end

  def self.formula_version(source)
    explicit = source[/^  version "([^"]+)"/, 1]
    archive = source[%r{^  url ".*/(?:v|[\w-]+-)(\d+(?:\.\d+)+(?:-incremental-\d+)?)\.tar\.gz"}, 1]
    raise "Cannot identify formula release" unless archive && (!explicit || explicit == archive)
    archive
  end

  def self.check_page(path, text)
    text.each_line.with_index(1) do |line, number|
      if line.match?(/\b(?:checkout|switch|reset|restore|fetch)\b.*\b[0-9a-f]{7,40}\b|(?:\btaps?\b|_tap|homebrew-|brew --repo|amberframework\/amber_cli@|crimson-knight\/agent-crystal@)[^\n]*\b[0-9a-f]{7,40}\b/i)
        raise "#{path}:#{number}: fixed tap commit"
      end
      if line.match?(/HOMEBREW_NO_AUTO_UPDATE|brew\s+(?:trust\s+--tap\b|pin\s+.*(?:amber_cli|minecart|agent-crystal))/)
        raise "#{path}:#{number}: use released formulas"
      end
    end
    return unless path.start_with?("docs/v2/", "blog/", "site_content/") || path == "README.md"

    blocks = text.scan(/^```(?:bash|sh)\n(.*?)^```/m).flatten.map { |body| body.lines.map(&:strip).reject(&:empty?) }
    install_command = /brew\s+install\b.*(?:amber|crystal-alpha|shards-alpha|minecart|agent-crystal)/
    installs = blocks.select { |block| block.any? { |line| line.match?(install_command) } }
    if path == PAGE || text.match?(install_command)
      unless installs.size == 1 && installs.first.take(INSTALL.size) == INSTALL
        raise "#{path}: expected both taps, formula trust and the released CLI install in order"
      end
    end
    return unless path == PAGE

    raise "#{path}: restore both taps to main before upgrading" unless blocks.include?(RECOVERY)
    raise "#{path}: unexpected install commands" unless installs.first == INSTALL
  end

  def self.check_guide(path, page, cli, pins)
    written = YAML.safe_load(page[/^written_for: .+$/] || "{}").fetch("written_for", {})
    raise "#{path}: expected amber_cli #{cli}" unless written["amber_cli"] == cli
    %w[amber grant asset_pipeline].each do |key|
      pin = pins.fetch(key)
      version = pin.fetch("version")
      next unless key == "amber" || written.key?(key) || page.include?("  #{key}:\n")
      raise "#{path}: expected #{key} #{version}" unless written[key] == version
      page.scan(/^  #{key}:\n    github: .+\n    (.+)$/).flatten.each do |line|
        expected = "commit: #{pin.fetch('commit')} # v#{version}"
        raise "#{path}: expected #{key} #{expected}" unless line == expected
      end
    end
  end

  # Every link to a file or a release of a GitHub project opens, and the
  # heading it names stands in that file. `read` returns a file's text by
  # owner/repository/tag/path; a release is read through its shard.yml.
  def self.check_links(path, page, read = method(:download))
    page.scan(%r{https://github\.com/[^)\s]+}) do |link|
      address, heading = link.split("#", 2)
      project, file = address.delete_prefix("https://github.com/").split("/blob/", 2)
      project, tag = project.split("/releases/tag/", 2) unless file
      next unless file || tag
      begin
        text = read.call("#{project}/#{file || "#{tag}/shard.yml"}")
      rescue RuntimeError
        raise "#{path}: cannot open #{link}"
      end
      next unless heading
      titles = text.lines.select { |line| line.start_with?("#") }
      headings = titles.map { |title| title.downcase.gsub(/[^\w\- ]/, "").strip.tr(" ", "-") }
      raise "#{path}: no such heading: #{link}" unless headings.include?(heading)
    end
  end

  # The Crystal versions a guide names are those the CLI's starter asks for.
  def self.check_crystal(path, page, range)
    page.scan(/Crystal `([^`]+)`/).flatten.each do |named|
      raise "#{path}: expected Crystal #{range}" unless named == range
    end
  end

  def self.crystal_range(starter)
    YAML.safe_load(starter[/^crystal:.+/]).fetch("crystal")
  end

  def self.check_versions(page, versions)
    written = YAML.safe_load(page[/^written_for: .+$/] || "{}").fetch("written_for", {})
    versions.each do |key, version|
      unless written[key] == version && page.include?("{{release:#{key}}}")
        raise "#{PAGE}: expected #{key} #{version} and its release token"
      end
    end
    # A stale command comment must fail even if the right release appears elsewhere.
    page.scan(/(?<![\w.])v?((?:2\.\d+\.\d+|20\d\d\.\d+\.\d+\.\d+|1\.\d+\.\d+-incremental-\d+)(?:\.\d+)*)(?![\w-])/).flatten.each do |literal|
      raise "#{PAGE}: unexpected tool version #{literal}" unless versions.value?(literal)
    end
  end

  def self.check_starter(page, pins)
    %w[amber grant asset_pipeline mica beryl mysql].each do |key|
      pin = pins.fetch(key)
      commit = pin.fetch("commit")
      version = pin.fetch("version")
      if %w[amber grant asset_pipeline].include?(key)
        entry = page[/^  #{key}:\n    github: .+\n    commit: (.+)$/, 1]
        matches = entry == "#{commit} # v#{version}"
      else
        matches = page.match?(/^\| .*(?:#{key}).* \| `#{Regexp.escape(version)}` \| `#{commit}` \|$/i)
      end
      raise "#{PAGE}: expected #{key} #{version} at #{commit}" unless matches
    end
    checksum = pins.fetch("amber").fetch("checksum")
    unless page[/^grep -A3 '\^  amber:' shard.lock +# checksum: (.+)$/, 1] == checksum
      raise "#{PAGE}: expected Amber checksum #{checksum}"
    end
  end

  def self.check_installed(formula, version, output)
    return if output.strip.match?(/\A#{Regexp.escape(formula)} #{Regexp.escape(version)}(?:_\d+)?\z/)
    raise "Expected #{formula} #{version}, got #{output.strip}"
  end

  def self.released_versions(installed: false)
    FORMULAS.transform_values do |qualified|
      owner, tap, formula = qualified.split("/")
      version = formula_version(download("#{owner}/homebrew-#{tap}/main/Formula/#{formula}.rb"))
      if installed
        output, status = Open3.capture2("brew", "list", "--versions", qualified)
        raise "Cannot list #{qualified}" unless status.success?
        check_installed(formula, version, output)
      end
      version
    end
  end

  def self.starter_pins(cli)
    YAML.safe_load(download("amberframework/amber_cli/v#{cli}/scripts/pinned_releases.lock.yml"))
  end

  def self.verify(installed: false)
    Dir.glob(PAGES).each { |path| check_page(path, File.read(path)) }
    page = File.read(PAGE)
    versions = released_versions(installed: installed)
    check_versions(page, versions)
    pins = starter_pins(versions.fetch("amber_cli"))
    check_starter(page, pins)
    crystal = crystal_range(download("amberframework/amber_cli/v#{versions.fetch("amber_cli")}/src/amber_cli/templates/app/shard.yml.ecr"))
    read = Hash.new { |files, file| files[file] = download(file) }
    GUIDES.each do |path|
      guide = File.read(path)
      check_guide(path, guide, versions.fetch("amber_cli"), pins)
      check_crystal(path, guide, crystal)
      check_links(path, guide, read.method(:[]))
    end
    puts "Install page matches released formulas: #{versions.values.join(', ')}"
  end
end

InstallPage.verify(installed: ARGV.include?("--installed")) if $PROGRAM_NAME == __FILE__
