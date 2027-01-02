require "file_utils"
require "../spec_helper"
require "../../scripts/version_references/version_reference_audit"

# Writes a small site tree under a temporary folder, runs the audit on it, and
# removes the folder afterwards.
def audit_site(files : Hash(String, String)) : Array(VersionReferenceAudit::Finding)
  root = File.join(Dir.tempdir, "version-audit-#{Random::Secure.hex(6)}")
  files.each do |relative_path, text|
    full_path = File.join(root, relative_path)
    Dir.mkdir_p(File.dirname(full_path))
    File.write(full_path, text)
  end
  VersionReferenceAudit.audit(root, spec_release_index)
ensure
  FileUtils.rm_rf(root) if root
end

DOCS_PAGE_HEADER = "---\ntitle: Example\nwritten_for: {amber: 2.0.0-beta.10, amber_cli: 2.0.10}\ncites: [2.0.0-beta.6]\n---\n"

describe VersionReferenceAudit do
  it "catches a planted literal and names the file, line, literal and fix" do
    list_of_findings = audit_site({"docs/v2/example.md" => "#{DOCS_PAGE_HEADER}# Example\n\nInstall Amber 2.0.0-beta.18 today.\n"})

    list_of_findings.size.should eq(1)
    finding = list_of_findings.first
    finding.path.should eq("docs/v2/example.md")
    finding.line_number.should eq(8)
    finding.subject.should eq(%(version literal "2.0.0-beta.18"))
    finding.to_s.should contain("{{release:KEY}}")
    finding.to_s.should contain("written_for")
  end

  it "passes tokens, declared history in any spelling, and untracked versions" do
    body = "Install {{release:amber}} with CLI {{release:amber_cli.tag}}.\n" \
           "Written against v2.0.0-beta.10 and beta.10; CLI 2.0.10; benchmarks on beta.6.\n" \
           "Crystal 1.21.0 and Amber 1.5.0 are not tracked by the catalog.\n"
    audit_site({"docs/v2/example.md" => DOCS_PAGE_HEADER + body}).should be_empty
  end

  it "reports an unknown token and an unknown written_for project" do
    page = "---\ntitle: Example\nwritten_for: {amberr: 2.0.0-beta.10}\n---\nUse {{release:amberr}}.\n"
    list_of_subjects = audit_site({"docs/v2/example.md" => page}).map(&.subject)

    list_of_subjects.should contain(%(declaration names unknown project "amberr"))
    list_of_subjects.should contain("unknown release token {{release:amberr}}")
  end

  it "allows only tokens and helpers in views, with the exceptions file as the escape" do
    view = %(<span>Amber 2.0.0-beta.18</span>\n<span>Since beta.3</span>\n<span><%= current_release("amber").version %></span>\n)
    exceptions = "- file: src/views/home/example.ecr\n  phrase: Since beta.3\n  reason: Historical fact.\n"
    list_of_findings = audit_site({"src/views/home/example.ecr" => view, "scripts/version_literal_exceptions.yml" => exceptions})

    list_of_findings.map(&.subject).should eq([%(version literal "2.0.0-beta.18")])
    list_of_findings.first.line_number.should eq(1)
    list_of_findings.first.advice.should contain("current_release")
  end

  it "checks a published blog post against its posts.yml declaration" do
    posts = "title: Beta 2\nfile: blog/2026/07/31/beta.md\nsummary: Amber 2.0.0-beta.2 is out.\nwritten_for: {amber: 2.0.0-beta.2}\n" \
            "---\ntitle: Later\nfile: blog/2026/08/01/later.md\nsummary: CLI 2.0.3 ships.\n"
    list_of_findings = audit_site({
      "blog/posts.yml"           => posts,
      "blog/2026/07/31/beta.md"  => "# Beta 2\n\nAmber 2.0.0-beta.2 supersedes beta.1.\n",
      "blog/2026/08/01/later.md" => "# Later\n\nNothing versioned.\n",
      "blog/2026/01/01/draft.md" => "Unlisted draft names 2.0.0-beta.99.\n",
    })

    list_of_findings.map { |finding| {finding.path, finding.line_number, finding.subject} }.should eq([
      {"blog/posts.yml", 8, %(version literal "2.0.3")},
      {"blog/2026/07/31/beta.md", 3, %(version literal "beta.1")},
    ])
  end

  it "scopes an exception to its phrase, not the whole file" do
    view = "<span>Since beta.3</span>\n<span>Amber beta.3 is latest</span>\n"
    exceptions = "- file: src/views/home/example.ecr\n  phrase: Since beta.3\n  reason: Historical fact.\n"
    list_of_findings = audit_site({"src/views/home/example.ecr" => view, "scripts/version_literal_exceptions.yml" => exceptions})

    list_of_findings.map { |finding| {finding.line_number, finding.subject} }.should eq([{2, %(version literal "beta.3")}])
  end

  it "tracks prerelease versions of 0.x projects and other spellings of a beta" do
    body = "Micrate 0.16.0-beta.2 is out.\nAlso 2.0.0.beta.19, 2.0.0-beta19, 2.0.0-BETA.19 and Beta.19.\n"
    list_of_subjects = audit_site({"docs/v2/example.md" => DOCS_PAGE_HEADER + body}).map(&.subject)

    list_of_subjects.should eq([
      %(version literal "0.16.0-beta.2"),
      %(version literal "2.0.0.beta.19"),
      %(version literal "2.0.0-beta19"),
      %(version literal "2.0.0-BETA.19"),
      %(version literal "Beta.19"),
    ])
  end

  it "checks a tracked version shape even when an untracked name stands before it" do
    body = "Amber with SQLite 2.0.0-beta.19 is the latest.
" \
           "Amber on Mica 2.0.0-beta.19 is current.
" \
           "See Crystal 1.22.4-incremental-10, the latest compiler.
" \
           "Install the Amber CLI for Crystal 2.0.22.
" \
           "Amber beta 19 is out.
" \
           "As checked then, crystal-pg 0.26.0 and Mica 0.2.0 were used.
"
    list_of_subjects = audit_site({"docs/v2/example.md" => DOCS_PAGE_HEADER + body}).map(&.subject)

    list_of_subjects.should eq([
      %(version literal "2.0.0-beta.19"),
      %(version literal "2.0.0-beta.19"),
      %(version literal "1.22.4-incremental-10"),
      %(version literal "2.0.22"),
      %(version literal "beta 19"),
    ])
  end

  it "does not let a version declared for one project cover another project's name" do
    body = "As of then, Amber CLI 2.0.10 was used. Grant 2.0.10 was used too.\n"
    list_of_findings = audit_site({"docs/v2/example.md" => DOCS_PAGE_HEADER + body})

    list_of_findings.size.should eq(1)
    list_of_findings.first.subject.should contain(%(version literal "2.0.10" is declared for another project))
    list_of_findings.first.subject.should contain("Grant")
  end

  it "accepts a project-keyed cite only for that project" do
    page = "---\nwritten_for: {amber: 2.0.0-beta.10}\nwritten_on: 2026-11-07\ncites: [micrate:0.16.0-beta.1]\n---\n# Example\n\nIntro.\n\nAs checked then, Micrate 0.16.0-beta.1 was embedded. Grant 0.16.0-beta.1 was too.\n"
    list_of_findings = audit_site({"docs/v2/example.md" => page})

    list_of_findings.map(&.line_number).should eq([10])
    list_of_findings.first.subject.should contain("Grant")
  end

  it "requires declared versions in an opening or present-tense sentence to read as history" do
    page = "---\nwritten_for: {amber_cli: 2.0.10}\nwritten_on: 2026-11-07\n---\n# Example\n\n" \
           "> **Supported web path:** Amber CLI `2.0.10` includes Grant.\n\n" \
           "Amber CLI 2.0.10 is the latest CLI.\n\nThese steps were verified with Amber CLI 2.0.10.\n\nThe newest CLI is {{release:amber_cli}}.\n"
    list_of_findings = audit_site({"docs/v2/example.md" => page})

    list_of_findings.map { |finding| {finding.line_number, finding.subject} }.should eq([
      {7, %(declared version "2.0.10" is in a sentence that claims "Supported web path" without saying when)},
      {9, %(declared version "2.0.10" is in a sentence that claims "latest" without saying when)},
    ])
  end

  it "checks site_content pages and README against scripts/version_declarations.yml" do
    declarations = "site_content/roadmap.md:\n  written_for: {amber: 2.0.0-beta.6}\n  written_on: 2026-11-01\n"
    list_of_findings = audit_site({
      "scripts/version_declarations.yml" => declarations,
      "site_content/roadmap.md"          => "On November 1, 2026, beta.6 was the latest release.\nBeta.19 is the latest framework release.\n",
      "site_content/pioneers.html"       => "<p>Amber 2.0.0-beta.19 is live.</p>\n",
      "README.md"                        => "Runs on Amber `2.0.0-beta.6`.\n",
    })

    list_of_findings.map { |finding| {finding.path, finding.line_number, finding.subject} }.should eq([
      {"README.md", 1, %(version literal "2.0.0-beta.6")},
      {"site_content/pioneers.html", 1, %(version literal "2.0.0-beta.19")},
      {"site_content/roadmap.md", 2, %(version literal "Beta.19")},
    ])
  end

  it "flags a release token written with spaces" do
    list_of_subjects = audit_site({"docs/v2/example.md" => "#{DOCS_PAGE_HEADER}Install {{ release:amber }} today.\n"}).map(&.subject)
    list_of_subjects.should eq(["malformed release token {{ release:amber }}"])
  end

  it "knows the version shape of every tag in the release catalog" do
    snapshot = ReleaseCatalog.load
    CurrentReleases::TRACKED_PROJECTS.each do |key, project|
      ReleaseCatalog.for_project(snapshot, project[:title]).each do |release|
        canonical = VersionReferenceAudit.canonical_version(release.tag_name)
        VersionReferenceAudit::SHAPE_BY_PROJECT[key].matches?(canonical).should be_true, "#{key} tag #{release.tag_name} has a shape the check does not track"
      end
    end
  end

  it "knows an Amber release with a second number after its stage, such as v2.0.0-beta.26.1" do
    shape = VersionReferenceAudit::SHAPE_BY_PROJECT["amber"]
    %w[alpha beta rc pre dev].each do |stage|
      {"1", "26", "26.1", "2026.1234", "30.10"}.each do |numbers|
        shape.matches?(VersionReferenceAudit.canonical_version("v2.0.0-#{stage}.#{numbers}")).should be_true, "#{stage}.#{numbers}"
      end
    end
  end

  it "still refuses the near neighbors of such a release" do
    shape = VersionReferenceAudit::SHAPE_BY_PROJECT["amber"]
    list_of_neighbors = %w[
      2.0.0-beta.26.1.2 2.0.0-beta.26. 2.0.0-beta.26..1 2.0.0-beta.26-1 2.0.0-beta.26x1 2.0.0-beta.26.x 2.0.0-beta.26.1x
      2.0.0-beta.26.a 2.0.0-beta.a.1 2.0.0-beta..1 2.0.0-beta26.1 2.0.0-beta-26.1 2.0.0-betax26.1 2.0.0-gamma.26.1
      2.0.0.beta.26.1 2.0.0beta.26.1 2.0.1-beta.26.1 2.1.0-beta.26.1 1.0.0-beta.26.1 3.0.0-beta.26.1 12.0.0-beta.26.1
      20.0-beta.26.1 2.00-beta.26.1 2..0-beta.26.1 2.0.-beta.26.1 2..0.0-beta.26.1 2.0..0-beta.26.1 2-0.0-beta.26.1
      2.0-0-beta.26.1 2x0.0-beta.26.1 2.0x0-beta.26.1 2.0.0
    ] + ["2.0.0-beta.26.1\n", "2.0.0-beta.26.1\nx", "x\n2.0.0-beta.26.1"]
    list_of_neighbors.each { |version| shape.matches?(version).should be_false, version }
  end

  # Each row is the only example that notices one change of Amber's pattern.
  {
    {"2.0.0-rc.10000.1", true, "a first number of five digits"},
    {"2.0.0-rc.1.10000", true, "a second number of five digits"},
    {"2.0.0-beta.0.1", true, "zero as the first number"},
    {"2.0.0-beta.1.0", true, "zero as the second number"},
    {"2.0.0-.26.1", false, "a missing stage"},
    {"2.0.0-rc.2.A", false, "a capital letter as the second number"},
    {"2.0.0-rc.3_1", false, "an underscore between the numbers"},
    {"2.0.0-rc.3.-1", false, "a sign before the second number"},
    {"2.0.0-rc.1.2_3", false, "an underscore inside the second number"},
  }.each do |version, known, what|
    it "#{known ? "knows" : "refuses"} an Amber release with #{what}: #{version}" do
      VersionReferenceAudit::SHAPE_BY_PROJECT["amber"].matches?(version).should eq(known)
    end
  end

  it "passes the repository as committed" do
    list_of_findings = VersionReferenceAudit.audit(".")
    list_of_findings.should be_empty, list_of_findings.join("\n")
  end
end
