require "html"
require "uri"

# Finds the links on a V2 guide that a reader cannot follow once the page is
# rendered: pages that do not exist, and sections the target page lacks.
module DocumentationLinks
  # Answered by its own route instead of a Markdown page.
  ROUTED_PAGES = {"v2/knowledge.md"}

  class_getter anchors_by_page = Hash(String, Set(String)).new

  # Returns one message per broken link in *markdown*, the guide at
  # *page_path* (`guides/uploads/index`).
  def self.problems(markdown : String, page_path : String) : Array(String)
    html = MarkdownPreprocessor.render(markdown, version_id: "v2", page_path: page_path)
    list_of_own_anchors = anchors(html)

    html.scan(/\shref="([^"]*)"/).compact_map do |match|
      href = HTML.unescape(match[1])
      problem(href, list_of_own_anchors).try { |reason| "#{page_path}: #{href} #{reason}" }
    end
  end

  private def self.problem(href : String, list_of_own_anchors : Set(String)) : String?
    link = URI.parse(href)
    return if link.scheme || link.host

    section = link.fragment.try { |fragment| URI.decode(fragment) }
    if link.path.empty?
      return missing_section(section, list_of_own_anchors)
    end
    # A browser resolves a relative link from the page's address, so it opens
    # different pages with and without a trailing slash.
    return "is not rewritten by the site; write it as page.md#section" unless link.path.starts_with?('/')
    return unless link.path.starts_with?("/docs/")

    versioned_path = link.path.lchop("/docs/").strip('/')
    return if ROUTED_PAGES.includes?(versioned_path)

    version_id, _, target = versioned_path.partition('/')
    page = DocsScanner.find_page(version_id, target)
    return "leads to a missing page" unless page

    missing_section(section, page_anchors(version_id, page)) if section
  end

  private def self.missing_section(section : String?, list_of_anchors : Set(String)) : String?
    return if section.nil? || section.empty? || list_of_anchors.includes?(section)

    "names a section the page lacks"
  end

  private def self.page_anchors(version_id : String, page : DocPage) : Set(String)
    anchors_by_page["#{version_id}/#{page.relative_path}"] ||= anchors(
      MarkdownPreprocessor.render(page.content, version_id: version_id, page_path: page.relative_path.rchop(".md"))
    )
  end

  private def self.anchors(html : String) : Set(String)
    html.scan(/\sid="([^"]*)"/).map { |match| HTML.unescape(match[1]) }.to_set
  end
end
