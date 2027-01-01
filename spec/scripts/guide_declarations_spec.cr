require "../spec_helper"
require "../../scripts/version_references/version_reference_audit"

# A published text with what it declares about its versions.
private record DeclaredText, path : String, body : String, declaration : VersionDeclaration

private def declared_texts : Array(DeclaredText)
  list_of_texts = Dir.glob("docs/v2/**/*.md").sort.compact_map do |path|
    front_matter = File.read(path)[/\A---\n(.*?)^---$/m, 1]?
    DeclaredText.new(path, File.read(path), VersionDeclaration.from_yaml(front_matter)) if front_matter
  end
  Hash(String, VersionDeclaration).from_yaml(File.read(VersionReferenceAudit::DECLARATIONS_PATH)).each do |path, declaration|
    list_of_texts << DeclaredText.new(path, File.read(path), declaration)
  end
  File.read("blog/posts.yml").split(/^---\s*$/m).each do |entry|
    path = YAML.parse(entry)["file"]?.try(&.as_s?)
    list_of_texts << DeclaredText.new(path, File.read(path), VersionDeclaration.from_yaml(entry)) if path && File.exists?(path)
  end
  list_of_texts
end

# Every version the text declares, with its project (nil for a bare `cites` entry).
private def declared_versions(declaration : VersionDeclaration) : Array({String?, String})
  list_of_versions = [] of {String?, String}
  declaration.written_for.each { |key, version| list_of_versions << {key, version.lchop('v')} }
  declaration.list_of_cited_versions.each { |cited| list_of_versions << {cited.project_key, cited.version} }
  list_of_versions
end

# The newest release the text declares, from those the catalog still lists.
private def newest_declared_release(declaration : VersionDeclaration, snapshot : ReleaseSnapshot) : ReleaseRecord?
  list_of_releases = declared_versions(declaration).flat_map do |project_key, version|
    list_of_titles = CurrentReleases::TRACKED_PROJECTS.select { |key, _| project_key.nil? || key == project_key }.values.map(&.[:title])
    snapshot.releases.select { |release| release.project.in?(list_of_titles) && release.tag_name.lchop('v') == version }
  end
  list_of_releases.max_by?(&.published_at)
end

# Says why the day a text was written cannot be right, or nil. Days are UTC
# days, as in scripts/sync_site_releases.rb, which writes them.
private def wrong_date(declaration : VersionDeclaration, snapshot : ReleaseSnapshot, today : Time) : String?
  written_on = declaration.written_on
  return unless written_on
  return "written_on #{written_on.to_s("%F")} is later than today" if written_on > today

  release = newest_declared_release(declaration, snapshot)
  return unless release

  published_on = Time.parse_rfc3339(release.published_at).to_utc.at_beginning_of_day
  return if written_on >= published_on

  "written_on #{written_on.to_s("%F")} is before #{release.project} #{release.tag_name} was published on #{published_on.to_s("%F")}"
end

# The CLI versions the text names as the one it was generated, checked or written with.
private def cli_versions_used(body : String) : Array(String)
  body.scan(/(?:generated with|checked with|written against)\s+(?:>\s+)?(?:Amber\s+)?CLI\s+`([^`]+)`/i).map(&.[1])
end

private def newest_declared_cli(declaration : VersionDeclaration) : String?
  list_of_versions = declared_versions(declaration).compact_map { |project_key, version| version if project_key == "amber_cli" }
  list_of_versions.max_by? { |version| SemanticVersion.parse(version) }
end

describe "what a published text declares about its versions" do
  snapshot = ReleaseSnapshot.new(1, "2026-12-31T00:00:00Z", [
    spec_release("Amber CLI", "amberframework/amber_cli", "v2.0.34", "2026-12-30T02:10:33Z"),
    spec_release("Grant", "crimson-knight/grant", "v0.32.5", "2026-12-28T23:59:59Z"),
    spec_release("Gemma", "amberframework/gemma", "v2.0.33", "2026-12-31T08:00:00Z"),
  ])
  today = Time.utc(2027, 1, 1, 12)

  it "refuses a day before the newest declared release, and a day to come" do
    cli = "before Amber CLI v2.0.34 was published on 2026-12-30"
    grant = "before Grant v0.32.5 was published on 2026-12-28"
    {
      "written_for: {amber_cli: 2.0.34, grant: 0.32.5}\nwritten_on: 2026-12-30" => nil,
      "written_for: {amber_cli: 2.0.34, grant: 0.32.5}\nwritten_on: 2026-12-29" => "written_on 2026-12-29 is #{cli}",
      "written_for: {grant: v0.32.5}\nwritten_on: 2026-12-28"                   => nil,
      "written_for: {grant: v0.32.5}\nwritten_on: 2026-12-27"                   => "written_on 2026-12-27 is #{grant}",
      "cites: [\"amber_cli:2.0.34\"]\nwritten_on: 2026-12-26"                   => "written_on 2026-12-26 is #{cli}",
      "cites: [0.32.5]\nwritten_on: 2026-12-26"                                 => "written_on 2026-12-26 is #{grant}",
      "written_for: {amber_cli: 2.0.33}\nwritten_on: 2026-12-26"                => nil,
      "written_for: {amber_cli: 2.0.34}\nwritten_on: 2027-01-01"                => nil,
      "written_for: {amber_cli: 2.0.34}\nwritten_on: 2027-01-02"                => "written_on 2027-01-02 is later than today",
      "written_for: {amber_cli: 2.0.34}"                                        => nil,
    }.each do |source, expected|
      wrong_date(VersionDeclaration.from_yaml(source), snapshot, today).should eq(expected), source
    end
  end

  it "reads the CLI a text was generated, checked or written with" do
    cli_versions_used("The app generated with CLI `2.0.34` and, generated with\nAmber CLI `2.0.33`.\n").should eq(["2.0.34", "2.0.33"])
    cli_versions_used("> **Checked with Amber CLI `2.0.9`:** it was\n> written against\n> CLI `2.0.10`, not CLI `2.0.8`.\n").should eq(["2.0.9", "2.0.10"])
    newest_declared_cli(VersionDeclaration.from_yaml("written_for: {amber_cli: 2.0.9, amber: 2.0.0-rc.1}\ncites: [\"amber_cli:2.0.10\", 2.0.11]")).should eq("2.0.10")
  end

  it "holds for the date of every published text" do
    catalog = ReleaseCatalog.load
    list_of_texts = declared_texts
    list_of_problems = list_of_texts.compact_map do |text|
      problem = wrong_date(text.declaration, catalog, Time.utc)
      "#{text.path}: #{problem}" if problem
    end
    list_of_problems.should be_empty
    list_of_compared = list_of_texts.select { |text| text.declaration.written_on && newest_declared_release(text.declaration, catalog) }.map(&.path)
    # The release sync keeps these on the newest CLI, so each is compared.
    {"docs/v2/getting-started/installation.md", "docs/v2/migration-guide/index.md", "README.md"}.each { |path| list_of_compared.should contain(path) }
  end

  it "holds for every sentence that says which CLI made or checked an app" do
    list_of_sentences = declared_texts.flat_map do |text|
      cli_versions_used(text.body).map { |version| {text.path, version, newest_declared_cli(text.declaration)} }
    end
    list_of_sentences.map(&.first).should contain("docs/v2/migration-guide/index.md")
    list_of_sentences.reject { |_, version, newest| version == newest }.should be_empty
  end
end
