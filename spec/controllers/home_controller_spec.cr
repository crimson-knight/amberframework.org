require "./spec_helper"
require "../../src/controllers/application_controller"
require "../../src/controllers/home_controller"

private def rendered_showcase_page(path : String) : String
  response = HTTP::Server::Response.new(IO::Memory.new)
  context = HTTP::Server::Context.new(HTTP::Request.new("GET", path), response)
  HomeController.new(context).showcase.to_s
end

describe HomeController do
  describe "#showcase" do
    it "shows Deck Designer as a live Amber V2 application with its evidence" do
      html = rendered_showcase_page("/showcase")

      html.should contain("<h2>Deck Designer</h2>")
      html.should contain("<b>deck-designer.agentc.consulting</b>")
      html.should contain("Amber V2 (2.0.0-beta.9), with Grant on SQLite holding the town list")
      html.should contain("101 pages rendered on the server with ECR, one per town")
      html.should contain("a strict Crystal core compiled to WebAssembly, 63% of the browser code, 303 KB gzipped, ready in 11 to 28 ms")
      html.should contain(%(href="https://deck-designer.agentc.consulting/" target="_blank" rel="noopener">Open the live app</a>))
      html.should contain(%(href="https://deck-designer.agentc.consulting/towns" target="_blank" rel="noopener">See the town pages</a>))
    end

    it "keeps the reference application and the submission invitation" do
      html = rendered_showcase_page("/showcase")

      html.should contain("<h2>Amber Framework.org</h2>")
      html.should contain("Built something with Amber?")
    end

    it "lists Deck Designer in the Markdown twin" do
      markdown = SiteContent.markdown("showcase", "/showcase")
      fail "the showcase page has no Markdown twin" unless markdown

      markdown.should contain("## Deck Designer")
      markdown.should contain("Amber V2 (2.0.0-beta.9) with Grant on SQLite")
      markdown.should contain("https://deck-designer.agentc.consulting/towns")
    end
  end
end
