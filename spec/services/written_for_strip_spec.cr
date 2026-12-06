require "../spec_helper"

describe WrittenForStrip do
  it "shows the current release and a compare link when the page is older" do
    declaration = VersionDeclaration.new(written_for: {"amber" => "2.0.0-beta.10"}, written_on: Time.utc(2026, 11, 7))
    html = WrittenForStrip.new(declaration, spec_release_index).to_s

    html.should contain("Written for <strong>Amber 2.0.0-beta.10</strong>")
    html.should contain(%(Current release <a href="https://github.com/amberframework/amber/releases/tag/v2.0.0-beta.18">2.0.0-beta.18</a>))
    html.should contain(%(href="https://github.com/amberframework/amber/compare/v2.0.0-beta.10...v2.0.0-beta.18">What changed</a>))
    html.should contain(%(<time datetime="2026-11-07">November 7, 2026</time>))
    html.should_not contain("(current)")
  end

  it "says (current) and links nothing more when the page matches the current release" do
    declaration = VersionDeclaration.new(written_for: {"amber_cli" => "v2.0.21"})
    html = WrittenForStrip.new(declaration, spec_release_index).to_s

    html.should contain("Written for <strong>Amber CLI 2.0.21</strong> (current)")
    html.should_not contain("What changed")
    html.should_not contain("Current release")
  end

  it "lists one entry per declared project" do
    declaration = VersionDeclaration.new(written_for: {"amber" => "2.0.0-beta.18", "amber_cli" => "2.0.20"})
    html = WrittenForStrip.new(declaration, spec_release_index).to_s

    html.should contain("Amber 2.0.0-beta.18</strong> (current)")
    html.should contain("compare/v2.0.20...v2.0.21")
  end

  it "renders nothing for a page without written_for" do
    WrittenForStrip.new(VersionDeclaration.new, spec_release_index).to_s.strip.should eq("")
  end

  it "shows only the written-for version when the catalog has no release for the project" do
    html = WrittenForStrip.new(VersionDeclaration.new(written_for: {"grant" => "0.23.4"}), spec_release_index).to_s

    html.should contain("Written for <strong>Grant 0.23.4</strong>")
    html.should_not contain("Current release")
  end

  it "reads the declaration from docs front matter" do
    page = DocPage.from_yaml("title: Example\nwritten_for: {amber: 2.0.0-beta.10, amber_cli: 2.0.10}\nwritten_on: 2026-11-07\ncites: [2.0.0-beta.6]")
    declaration = page.version_declaration

    declaration.written_for.should eq({"amber" => "2.0.0-beta.10", "amber_cli" => "2.0.10"})
    declaration.written_on.should eq(Time.utc(2026, 11, 7))
    declaration.list_of_declared_versions.should eq(Set{"2.0.0-beta.10", "2.0.10", "2.0.0-beta.6"})
  end
  it "writes the strip as one line for the text copies of a page" do
    declaration = VersionDeclaration.new(written_for: {"amber" => "2.0.0-beta.10", "amber_cli" => "2.0.21"}, written_on: Time.utc(2026, 11, 7))
    WrittenForStrip.new(declaration, spec_release_index).plain_text.should eq(
      "Written for Amber 2.0.0-beta.10 (current release 2.0.0-beta.18), Amber CLI 2.0.21 (current) on November 7, 2026.")
    WrittenForStrip.new(VersionDeclaration.new, spec_release_index).plain_text.should be_nil
  end

  it "reads project-keyed cites" do
    declaration = VersionDeclaration.new(written_for: {"amber" => "2.0.0-beta.10"}, cites: ["micrate:0.16.0-beta.1", "v2.0.6"])
    declaration.list_of_cited_versions.should eq([
      VersionDeclaration::CitedVersion.new("micrate", "0.16.0-beta.1"),
      VersionDeclaration::CitedVersion.new(nil, "2.0.6"),
    ])
  end
end
