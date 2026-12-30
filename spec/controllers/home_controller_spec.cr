require "./spec_helper"
require "../../src/controllers/application_controller"
require "../../src/controllers/home_controller"

private def rendered_showcase_page(path : String) : String
  response = HTTP::Server::Response.new(IO::Memory.new)
  context = HTTP::Server::Context.new(HTTP::Request.new("GET", path), response)
  HomeController.new(context).showcase.to_s
end

private def rendered_front_page(path : String) : String
  response = HTTP::Server::Response.new(IO::Memory.new)
  context = HTTP::Server::Context.new(HTTP::Request.new("GET", path), response)
  controller = HomeController.new(context)
  (path.starts_with?("/start") ? controller.start : controller.index).to_s
end

# Where each phrase starts in *html*.
private def positions_of(html : String, *phrases : String) : Array(Int32)
  phrases.map { |phrase| html.index(phrase) || fail "the page has no #{phrase}" }.to_a
end

describe HomeController do
  describe "#index" do
    it "opens with Push to start, then today's front page" do
      html = rendered_front_page("/")

      positions = positions_of(html,
        "<h1>Push to start.</h1>",
        "<h2>This is what you get.</h2>",
        "Amber LSP plugin setup complete.",
        "Amber agent loop installed.",
        "Successfully created home_garage!",
        "<h2>It all came with the button.</h2>",
        "<h2>Meet your crew.</h2>",
        "<h2>Your turn.</h2>",
        "<h2 class=\"hero-title\">Build the business.<br>",
      )
      positions.should eq(positions.sort)
      html.should contain(%(<a href="/docs/v2/getting-started">Exact guide</a>))
      html.should contain(%(<b>Gemma</b><em>Your files</em>))
      html.should contain("<title>Amber 2 — Build the business, not the boilerplate</title>")
      html.should contain(%(<link rel="canonical" href="https://amberframework.org/">))
    end

    it "offers the faster macOS 15 install between Homebrew and the first app" do
      html = rendered_front_page("/")
      positions = positions_of(html,
        "brew install amberframework/amber_cli/amber_cli",
        "macOS 15? Same command.",
        "Homebrew builds everything first (about 15 minutes in our run).",
        %(<a href="/docs/v2/getting-started/installation#release-archives-for-macos-15">),
        "Then push start.",
      )
      positions.should eq(positions.sort)
    end

    it "copies the same commands that it shows" do
      html = rendered_front_page("/")
      install_part = html[html.index!(%(<section id="install-amber">))..html.index!("Your app is at localhost:3000.")]

      list_of_shown_commands = install_part.scan(/<span>\$<\/span> ([^<]+)<\/b>/).map(&.[1])
      list_of_copied_commands = install_part.scan(/data-copy="([^"]+)"/).flat_map(&.[1].lines)
      list_of_copied_commands.should eq(list_of_shown_commands)
      list_of_shown_commands.size.should eq(7)
    end

    it "serves every picture and film of the part from this site" do
      html = rendered_front_page("/")
      part = html[html.index!(%(<div class="push-to-start"))..html.index!("release-strip")]

      list_of_addresses = part.scan(/(?:<img[^>]* src|data-film)="([^"]+)"/).map(&.[1])
      list_of_addresses.size.should eq(29)
      list_of_addresses.reject(&.starts_with?("/assets/start/")).should be_empty
    end
  end

  describe "#start" do
    it "shows the front page with its own title and share picture, and names the front page as its address" do
      html = rendered_front_page("/start")

      html.should contain("<h1>Push to start.</h1>")
      html.should contain("<h2 class=\"hero-title\">Build the business.<br>")
      html.should contain("<title>Push to start — Amber Framework</title>")
      html.should match(/<meta property="og:image" content="https:\/\/amberframework\.org\/assets\/start\/push-to-start-1200x630[^"]*\.jpg">/)
      html.should contain(%(<link rel="canonical" href="https://amberframework.org/">))
    end

    it "answers Markdown and JSON readers with the front page's content" do
      rendered_front_page("/start.md").should eq(rendered_front_page("/index.md"))
      rendered_front_page("/start.json").should eq(rendered_front_page("/index.json"))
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
