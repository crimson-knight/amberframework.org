# Text-forward copies of the site's human pages for `.md` and `.json`. Strings
# may hold `{{release:KEY}}` tokens; `markdown` and `json` resolve them against
# the release catalog (see ReleaseTokens).
module SiteContent
  extend self

  alias Page = NamedTuple(title: String, description: String, sections: Array(String))

  PAGES = {
    "index" => {
      title:       "Amber Framework",
      description: "A productive, type-safe web framework for Crystal with server-rendered ECR, local browser assets, WebSockets, jobs, and an explicit application structure.",
      sections:    [
        "## Current releases\nThe latest framework release is Amber {{release:amber}}. The latest CLI release is Amber CLI {{release:amber_cli}}.",
        "## Start with the supported web path\nFollow the [installation guide](/docs/v2/getting-started/installation), run `amber new my_app`, generate a Pet scaffold, apply its migration, run `crystal-alpha spec`, and start `amber watch`.",
        "## A complete first-party baseline\nRoutes, controllers, ECR views, typed configuration, schemas, Grant models, SQL migrations, SQLite, local CSS, browser-native ES modules, WebSockets, and background jobs fit one inspectable application shape.",
        "## Measured performance\nOn July 17, 2026, the current JSON path sustained a 21,795 req/s hosted median on a DigitalOcean Basic one-vCPU, 512 MB-class target across a mixed 1,000-route workload.",
        "## The website under load\nOn August 11, 2026, this release candidate's complete homepage sustained a 5,907 req/s median on the smallest target. It held 1,000 joined WebSocket clients with zero connection errors while the rendered JSON path sustained an 8,058 req/s median in that stage. The published evidence records the noisy sequential-stage boundary.",
      ],
    },
    "media" => {
      title:       "Amber brand resources",
      description: "The public logos, character marks, colors, typography, components, and usage boundaries for Amber Framework.",
      sections:    [
        "## Brand system\nAmber uses warm paper surfaces, orange crystal accents, expressive serif display type, readable sans-serif text, and playful original-studio crew illustration.",
        "## Usage\nKeep marks legible, preserve clear space, do not redraw the crystal, and do not use contributor or crew art to imply an endorsement that did not happen.",
      ],
    },
    "characters" => {
      title:       "The Amber crew",
      description: "Characters map memorable names to real software responsibilities and release boundaries.",
      sections:    [
        "## Amber\nThe framework lead owns routing, controllers, ECR views, configuration, schemas, WebSockets, jobs, and application structure.",
        "## Grant\nThe records specialist names Amber V2's default relational persistence path.",
        "## Gemma\nThe files specialist names the optional attachment validation, storage, and delivery path.",
      ],
    },
    "showcase" => {
      title:       "Built with Amber",
      description: "Open applications that demonstrate Amber's supported architecture and performance-minded deployment model.",
      sections:    [
        "## Amberframework.org\nThis public website is an Amber V2 application using controllers, ECR, local CSS, a browser-native import map, Markdown documentation, JSON endpoints, and no front-end framework or bundler.",
        "## Deck Designer\nA free browser app that designs a wood deck on a real New Hampshire lot, with live IRC 2024 R507 and zoning checks, a materials list and cost, and a 3D view, in 101 towns home to 85.1% of the state's residents. Its server is Amber V2, pinned to 2.0.0-beta.9 when checked on December 10, 2026, with Grant on SQLite for the town list, 101 town pages rendered on the server by Crystal view components, a shared edge cache that public pages opt in to, and town and lot files served with HTTP Range reads. Its deck engine is strict Crystal compiled to WebAssembly: 63% of the browser code, 303 KB gzipped, ready in 11 to 28 ms. No accounts, no analytics; the source is not published. Live app: https://deck-designer.agentc.consulting/ Town pages: https://deck-designer.agentc.consulting/towns",
        "## Submit a project\nPublic showcase entries need a working URL, an inspectable Amber implementation or technical write-up, and honest release and support boundaries.",
      ],
    },
    "sponsors" => {
      title:       "Sponsors and contributors",
      description: "The people and organizations contributing engineering, infrastructure, documentation, and funding to Amber Framework.",
      sections:    [
        "## Primary sponsor\nAgentC supports the current Amber V2 engineering, documentation, release, and infrastructure work.",
        "## Contributors\nAmber is built by maintainers and community contributors across the framework, CLI, documentation, adapters, and ecosystem projects.",
      ],
    },
    "releases" => {
      title:       "Amber releases",
      description: "Dated Amber Framework and Amber CLI releases synchronized from GitHub, with the V2 release candidate boundary explained in plain language.",
      sections:    [
        "## Current choices\nAmber Framework 1.5.0 is the final 1.x release and 1.x is hard deprecated, the newest V2 framework release is Amber Framework {{release:amber}}, and the newest standalone application generator is Amber CLI {{release:amber_cli}}.",
        "## What a release candidate means\nThe V2 tag is a prerelease while its web path is tested in public. The release-gated path includes Grant, SQL migrations, SQLite, and fingerprinted authored assets; attachments, generated auth/API resources, and native output keep separate preview labels.",
        "## Source of truth\nGitHub Releases remains the source of truth. The human page is refreshed from the Amber Framework and Amber CLI repositories every six hours and links every entry back to its original release.",
      ],
    },
    "performance" => {
      title:       "Amber performance evidence",
      description: "Human-readable Amber V2 performance results, workloads, limitations, and reproducible source data.",
      sections:    [
        "## The public website\nOn August 11, 2026, the complete 26,271-byte Amber homepage sustained a 5,906.72 req/s median on a DigitalOcean Basic one-vCPU, 512 MB-class target. The same lab held 1,000 joined WebSocket clients with zero connection errors.",
        "## The framework request path\nOn July 17, 2026, an Amber V2 mixed 1,000-route JSON workload sustained a 21,795 req/s hosted median on the same server class across seven rotating repetitions with zero socket and non-2xx errors.",
        "## Read the boundary\nThese results describe exact workloads, not an SLA or a promise for database-backed applications. The WebSocket clients were idle after joining, and its sequential shared-vCPU stages were noisy rather than a causal scaling curve.",
      ],
    },
    "privacy" => {
      title:       "Privacy",
      description: "How the Amber Framework website handles visitor data.",
      sections:    [
        "## No application tracking\nThe site does not set application cookies, run analytics, or load an advertising tracker.",
        "## Infrastructure logs\nThe hosting and network layers may retain ordinary operational request logs for security, reliability, and abuse prevention according to their configured retention policies.",
      ],
    },
    "amber-way" => {
      title:       "Amber's Way",
      description: "Amber's shared values and concrete coding beliefs.",
      sections:    [
        "## Shared values\nProductivity, performance, happiness, humility, respect, and trust guide both the framework and its community.",
        "## Coding beliefs\nOne action should declare honest representations; ECR owns HTML; the filesystem teaches the application; local web-platform features come first; Grant and Micrate make persistence explicit; channels update live pages; jobs move slow work off requests; performance claims carry their workload.",
      ],
    },
    "amber" => {
      title:       "Amber — framework lead",
      description: "Amber personifies the framework core and the supported web application path.",
      sections:    ["## Responsibility\nRouting, controllers, ECR views, configuration, schemas, WebSockets, jobs, and the application structure that connects them."],
    },
    "grant" => {
      title:       "Grant — records",
      description: "Grant personifies relational models, migrations, associations, validation, and queries.",
      sections:    ["## Release boundary\nGrant is the default relational model layer in the web applications Amber CLI generates and remains an independently versioned project."],
    },
    "gemma" => {
      title:       "Gemma — files",
      description: "Gemma personifies attachment validation, storage, metadata, and delivery.",
      sections:    ["## Release boundary\nGemma is an optional ecosystem preview, not a dependency of the supported clean web template."],
    },
  } of String => Page

  # Registered pages served under /characters/ instead of the site root.
  LIST_OF_CHARACTER_SLUGS = {"amber", "grant", "gemma"}

  # The registered page with every `{{release:KEY}}` token resolved.
  def find(slug : String) : Page?
    page = PAGES[slug]?
    return unless page

    list_of_sections = page[:sections].map { |section| ReleaseTokens.resolve(section) }
    # The install audit checks this pair against the released CLI's starter lock.
    if slug == "index" && (guide = DocPage.from_file("docs/v2/getting-started/installation.md"))
      if (cli = guide.written_for["amber_cli"]?) && (framework = guide.written_for["amber"]?)
        list_of_sections.insert(1, "The verified Amber CLI #{cli} starter pins Amber #{framework}.")
      end
    end

    {
      title:       ReleaseTokens.resolve(page[:title]),
      description: ReleaseTokens.resolve(page[:description]),
      sections:    list_of_sections,
    }
  end

  # Returns the HTML address a registered page is served from.
  def canonical_path(slug : String) : String
    return "/" if slug == "index"

    LIST_OF_CHARACTER_SLUGS.includes?(slug) ? "/characters/#{slug}" : "/#{slug}"
  end

  def markdown(slug : String, canonical_path : String) : String?
    page = find(slug)
    return unless page

    String.build do |text|
      text << "# #{page[:title]}\n\n"
      text << page[:description] << "\n\n"
      text << "Canonical page: https://amberframework.org#{canonical_path}\n\n"
      page[:sections].each { |section| text << section << "\n\n" }
    end
  end

  def json(slug : String, canonical_path : String) : String?
    page = find(slug)
    return unless page

    {
      title:         page[:title],
      description:   page[:description],
      canonical_url: "https://amberframework.org#{canonical_path}",
      markdown_url:  "https://amberframework.org#{canonical_path == "/" ? "/index" : canonical_path}.md",
      sections:      page[:sections],
    }.to_json
  end
end
