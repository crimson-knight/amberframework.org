require "./spec_helper"
require "../../src/controllers/application_controller"
require "../../src/controllers/docs_controller"

private def rendered_docs_page(path : String) : String
  response = HTTP::Server::Response.new(IO::Memory.new)
  context = HTTP::Server::Context.new(HTTP::Request.new("GET", path), response)
  context.params["path"] = path.sub("/docs/", "")
  DocsController.new(context).show.to_s
end

describe DocsController do
  describe "#show" do
    it "renders section ids, a versioned title and TechArticle JSON-LD" do
      html = rendered_docs_page("/docs/v2/getting-started/installation")

      html.should contain("<title>Installation — Amber 2.0 Web Beta documentation</title>")
      html.should contain(%(<link rel="canonical" href="https://amberframework.org/docs/v2/getting-started/installation">))
      html.should contain(%("@type":"TechArticle"))
      html.should contain(%("url":"https://amberframework.org/docs/v2/getting-started/installation"))
      html.should match(/<h2 id="[a-z0-9-]+">.*?<a class="heading-anchor" href="#/)
    end

    it "takes macOS 15 readers to the three release archives" do
      html = rendered_docs_page("/docs/v2/getting-started/installation")

      html.should contain(%(<h2 id="release-archives-for-macos-15">))
      html.should contain("crystal-alpha-darwin-arm64.tar.gz")
      html.should contain("minecart-darwin-arm64.tar.gz")
      html.should contain("amber_cli-darwin-arm64.tar.gz")
    end

    it "describes an inherited page that has no front-matter description" do
      html = rendered_docs_page("/docs/v1.5/guides/controllers")

      html.should contain(%(<meta name="description" content="Controllers in the Amber Framework 1.5 Final 1.x (deprecated) documentation.">))
      html.should contain(%("description":"Controllers in the Amber Framework 1.5 Final 1.x (deprecated) documentation."))
    end

    it "opens every Amber 1.x page with the deprecation banner" do
      ["/docs/v1.5", "/docs/v1.5/guides/installation", "/docs/v1.4.1", "/docs/v1.4.1/code-of-conduct"].each do |path|
        html = rendered_docs_page(path)

        html.should contain("data-legacy-docs-notice")
        html.should contain("Amber 1.x is deprecated")
        html.should contain(%(href="/docs/v2/getting-started/installation">Install Amber V2</a>))
      end
    end

    it "links a 1.x page to the same topic in the V2 docs" do
      html = rendered_docs_page("/docs/v1.5/guides/installation")

      html.should contain(%(href="/docs/v2/getting-started/installation">Read this page in the V2 docs</a>))
    end

    it "leaves the banner off V2 pages, including pages V2 inherits from 1.4.1" do
      ["/docs/v2", "/docs/v2/getting-started/installation", "/docs/v2/code-of-conduct"].each do |path|
        rendered_docs_page(path).should_not contain("data-legacy-docs-notice")
      end
    end
  end
end
