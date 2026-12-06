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

    list_of_subjects.should contain(%(written_for names unknown project "amberr"))
    list_of_subjects.should contain("unknown release token {{release:amberr}}")
  end

  it "allows only tokens and helpers in views, with the exceptions file as the escape" do
    view = %(<span>Amber 2.0.0-beta.18</span>\n<span>Since beta.3</span>\n<span><%= current_release("amber").version %></span>\n)
    exceptions = "- file: src/views/home/example.ecr\n  literal: beta.3\n  reason: Historical fact.\n"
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

  it "passes the repository as committed" do
    list_of_findings = VersionReferenceAudit.audit(".")
    list_of_findings.should be_empty, list_of_findings.join("\n")
  end
end
