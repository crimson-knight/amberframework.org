require "./spec_helper"
require "../../src/controllers/application_controller"
require "../../src/controllers/home_controller"

private def rendered_showcase_page(path : String) : String
  response = HTTP::Server::Response.new(IO::Memory.new)
  context = HTTP::Server::Context.new(HTTP::Request.new("GET", path), response)
  HomeController.new(context).showcase.to_s
end

private def rendered_releases_page : String
  response = HTTP::Server::Response.new(IO::Memory.new)
  HomeController.new(HTTP::Server::Context.new(HTTP::Request.new("GET", "/releases"), response)).releases.to_s
end

describe HomeController do
  describe "#releases" do
    it "gives the sections of each release note ids of their own" do
      list_of_ids = rendered_releases_page.scan(/<h[1-6] id="([^"]+)"/).map(&.[1])

      list_of_ids.should_not be_empty
      list_of_ids.should eq(list_of_ids.uniq)
      list_of_ids.reject(&.matches?(/\Aamberframework\/amber(?:_cli)?\/v[^\/]+\/[^\/]+\z/)).should be_empty
    end
  end

  describe "#showcase" do
    it "shows Deck Designer as a live Amber V2 application with its evidence" do
      html = rendered_showcase_page("/showcase")

      html.should contain("<h2>Deck Designer</h2>")
      html.should contain("<b>deck-designer.agentc.consulting</b>")
      html.should contain("when checked on December 10, 2026, with Grant on SQLite holding the town list")
      html.should contain("101 pages rendered on the server by Crystal view components, one per town")
      html.should contain("a strict Crystal core compiled to WebAssembly, 63% of the browser code, 303 KB gzipped, ready in 11 to 28 ms")
      html.should contain(%(href="https://deck-designer.agentc.consulting/" target="_blank" rel="noopener">Open the live app</a>))
      html.should contain(%(href="https://deck-designer.agentc.consulting/towns" target="_blank" rel="noopener">See the town pages</a>))
    end

    it "places Deck Designer after the reference application and before the guide and benchmark cards" do
      html = rendered_showcase_page("/showcase")

      reference_application_at = html.index("<h2>Amber Framework.org</h2>")
      deck_designer_at = html.index("<h2>Deck Designer</h2>")
      pet_tracker_at = html.index("<h3>Pet Tracker</h3>")
      fail "the showcase page lost a section" unless reference_application_at && deck_designer_at && pet_tracker_at

      deck_designer_at.should be > reference_application_at
      pet_tracker_at.should be > deck_designer_at
    end

    it "lists Deck Designer in the Markdown twin" do
      markdown = SiteContent.markdown("showcase", "/showcase")
      fail "the showcase page has no Markdown twin" unless markdown

      markdown.should contain("## Deck Designer")
      markdown.should contain("when checked on December 10, 2026, with Grant on SQLite for the town list")
      markdown.should contain("101 town pages rendered on the server by Crystal view components")
      markdown.should contain("https://deck-designer.agentc.consulting/towns")
    end
  end
end
