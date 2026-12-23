require "file_utils"
require "../spec_helper"

private struct PublishedPage
  include JSON::Serializable

  getter canonical_url : String
  @[JSON::Field(key: "sections")]
  getter list_of_sections : Array(String)
end

describe SiteContent do
  it "distinguishes the verified starter from a newer framework in Markdown and JSON" do
    # A checked-in fixture can share the live catalog's cache timestamp in a build image.
    root = File.join(Dir.tempdir, "starter-#{Random::Secure.hex(6)}")
    Dir.mkdir_p(root)
    Dir.cd(root) do
      snapshot = ReleaseSnapshot.new(1, "2026-12-22T21:00:00Z", [
        spec_release("Amber Framework", "amberframework/amber", "v2.0.0-beta.24", "2026-12-22T20:42:58Z", prerelease: true),
        spec_release("Amber CLI", "amberframework/amber_cli", "v2.0.29", "2026-12-22T20:17:34Z"),
      ])
      Dir.mkdir_p("config")
      File.write(ReleaseCatalog::PATH, snapshot.to_json)
      Dir.mkdir_p("docs/v2/getting-started")
      File.write("docs/v2/getting-started/installation.md", "---\nwritten_for: {amber: 2.0.0-beta.23, amber_cli: 2.0.29}\n---\n")

      markdown = SiteContent.markdown("index", "/").should be_a(String)
      json = PublishedPage.from_json(SiteContent.json("index", "/").should be_a(String))
      {markdown, json.list_of_sections.join("\n")}.each do |text|
        text.should contain("The latest framework release is Amber 2.0.0-beta.24.")
        text.should contain("The latest CLI release is Amber CLI 2.0.29.")
        text.should contain("The verified Amber CLI 2.0.29 starter pins Amber 2.0.0-beta.23.")
      end
    end
  ensure
    FileUtils.rm_rf(root) if root
  end

  it "publishes Markdown and JSON for every registered public page" do
    SiteContent::PAGES.each_key do |slug|
      canonical_path = slug == "index" ? "/" : (slug.in?({"amber", "grant", "gemma"}) ? "/characters/#{slug}" : "/#{slug}")

      markdown = SiteContent.markdown(slug, canonical_path).should be_a(String)
      markdown.should start_with("# ")
      markdown.should contain("Canonical page: https://amberframework.org#{canonical_path}")

      json = PublishedPage.from_json(SiteContent.json(slug, canonical_path).should be_a(String))
      json.canonical_url.should eq("https://amberframework.org#{canonical_path}")
      json.list_of_sections.should_not be_empty
    end
  end

  it "does not invent content for an unknown page" do
    SiteContent.markdown("missing", "/missing").should be_nil
    SiteContent.json("missing", "/missing").should be_nil
  end
end
