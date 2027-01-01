require_relative "check_live_releases"

NOW = Time.utc(2026, 12, 23, 12)
def release(version, age, draft: false)
  {"tag_name" => "v#{version}", "published_at" => (NOW - age).iso8601, "draft" => draft}
end

def page(version)
  %(<span>Framework <a href="https://github.com/amberframework/amber/releases/tag/v2.0.0-beta.24">2.0.0-beta.24</a> · Dec 22, 2026 · CLI <a href="https://github.com/amberframework/amber_cli/releases/tag/v#{version}">#{version}</a> · Dec 21, 2026</span> Recorded with Amber CLI 2.0.21)
end

AMBER_FEED = "https://api.github.com/repos/amberframework/amber/releases?per_page=100"
CLI_FEED = "https://api.github.com/repos/amberframework/amber_cli/releases?per_page=100"
def expect(page, feed, status, line, now: NOW, pages: {}, cli_links: nil)
  remaining = pages.keys
  result = LiveReleases.check(now: now) do |url, &headers|
    raise "unreachable" if page.nil?
    case url
    when "https://amberframework.org/" then page
    when AMBER_FEED
      JSON.generate([release("2.0.0-beta.24", 90_000)])
    when CLI_FEED, *pages.keys
      entries = url == CLI_FEED ? feed : pages.fetch(url)
      raise "unreachable" unless entries
      next_url = remaining.shift
      links = %(<#{CLI_FEED}>; rel="first")
      links << %(, <#{next_url}>; rel="next", <#{pages.keys.last}>; rel="last") if next_url
      links = cli_links if cli_links && url == CLI_FEED
      headers&.call(links)
      JSON.generate(entries)
    else abort "Unexpected URL #{url}"
    end
  end
  raise "Expected #{[status, line].inspect}, got #{result.inspect}" unless result == [status, line]
end

old = release("2.0.28", 172_800)
edge = release("2.0.29", 86_400)
late = release("2.0.29", 86_401)
latest = release("2.0.30", 86_401)
ok = "OK: Amber and Amber CLI have no overdue releases."
stale = "STALE Amber CLI: live 2.0.28 (2026-12-21), GitHub 2.0.29 (2026-12-22T11:59:59Z)."
expect(page("2.0.28"), [old], 0, ok)
expect(page("2.0.28"), [edge, old], 0, ok)
expect(page("2.0.28"), [edge, old], 1, "STALE Amber CLI: live 2.0.28 (2026-12-21), GitHub 2.0.29 (2026-12-22T12:00:00Z).", now: NOW + 0.5)
expect(page("2.0.28"), [late, old], 1, stale)
expect(page("2.0.28"), [old, latest, release("2.0.29", 90_000)], 1, stale.sub("2.0.29", "2.0.30"))
expect(page("2.0.28"), [late, release("2.0.30", 60), old], 1, stale + " Newer 2.0.30 (2026-12-23T11:59:00Z) is within 24 hours.")
recent = [release("2.0.30", 60)]
second = "https://api.github.com/repositories/612383961/releases?per_page=100&page=2"
expect(page("2.0.28"), recent, 1, stale + " Newer 2.0.30 (2026-12-23T11:59:00Z) is within 24 hours.", pages: {second => [late, old]})
expect(page("2.0.28"), recent, 1, "ERROR: cannot read #{second}.", pages: {second => nil})
expect(page("2.0.28"), recent, 1, "ERROR: cannot read #{second}.", pages: {second => {}})
expect(page("2.0.28"), recent, 1, "ERROR: cannot read #{CLI_FEED}.", pages: {"https://example.org/" => [old]})
pages = (2..10).to_h { |number| ["#{CLI_FEED}&page=#{number}", [old]] }
expect(page("2.0.28"), recent, 0, ok, pages: pages)
pages["#{CLI_FEED}&page=11"] = [late]
expect(page("2.0.28"), recent, 1, "ERROR: Amber CLI releases exceed the 10-page limit.", pages: pages)
expect(page("2.0.28"), [release("2.0.30", 89_000, draft: true), release("data-only", 90_000), old], 0, ok)
expect(page("2.0.28").sub(">2.0.28<", "><"), [old], 1, "ERROR: missing or invalid Amber CLI version on https://amberframework.org/.")
expect(nil, [old], 1, "ERROR: cannot read https://amberframework.org/.")
expect(page("2.0.28"), [], 1, "ERROR: no published Amber CLI releases.")
expect(page("2.0.30"), [late], 0, ok)
expect(page("2.0.28").gsub("beta.24", "beta.23"), [old], 1, "STALE Amber: live 2.0.0-beta.23 (2026-12-22), GitHub 2.0.0-beta.24 (2026-12-22T11:00:00Z).")
# A prerelease may carry more than one number after its stage.
patch = release("2.0.28-beta.26.1", 90_000)
expect(page("2.0.28-beta.26.1"), [patch], 0, ok)
expect(page("2.0.28-beta.26"), [patch], 1, "STALE Amber CLI: live 2.0.28-beta.26 (2026-12-21), GitHub 2.0.28-beta.26.1 (2026-12-22T11:00:00Z).")
expect(page("2.0.28-beta.26.1"), [release("2.0.28-beta.26.1.2", 90_000), patch], 1, "STALE Amber CLI: live 2.0.28-beta.26.1 (2026-12-21), GitHub 2.0.28-beta.26.1.2 (2026-12-22T11:00:00Z).")
# The same version shape is read from the page and from the release feed.
accepted = %w[2.10.12 2.109.190 2.0.28-rc.109 2.0.28-rc.1.109.190.5.6] + %w[alpha beta rc pre dev].flat_map { |stage| ["2.0.28-#{stage}.10", "2.0.28-#{stage}.1.12"] }
accepted.each { |version| expect(page(version), [release(version, 90_000)], 0, ok) }
%w[3.0.28 2x0.28 2.0x28 2.x.28 2.0.x 2.0.28_beta.1 2.0.28-beta 2.0.28-betax1 2.0.28-beta.x 2.0.28-beta.1x2 2.0.28-beta.1. 2.0.28-gamma.1 2..28 2.0. 2.0.-rc.1 2.0.28-rc. 2.0.28-rc..1 2.0.29-rc.1.x 2.0.29-rc.1-rc.2].each do |version|
  expect(page("2.0.28"), [release(version, 90_000)], 1, "ERROR: no published Amber CLI releases.")
end
# A tag and a page link may leave out the v. Nothing else stands before the version.
expect(page("2.0.28"), [release("2.0.29", 90_000).merge("tag_name" => "2.0.29")], 1, "STALE Amber CLI: live 2.0.28 (2026-12-21), GitHub 2.0.29 (2026-12-22T11:00:00Z).")
%w[vv2.0.29 xv2.0.29 x2.0.29].each { |tag| expect(page("2.0.28"), [release("2.0.29", 90_000).merge("tag_name" => tag)], 1, "ERROR: no published Amber CLI releases.") }
expect(page("2.0.28").sub("tag/v2.0.28", "tag/2.0.28"), [old], 0, ok)
missing = "ERROR: missing or invalid Amber CLI version on https://amberframework.org/."
expect(page("2.0.28").sub("tag/v2.0.28", "tag/vv2.0.28"), [old], 1, missing)
# The date behind the link, with any space around the dot.
{"·Dec 9, 2026" => "2026-12-09", "   ·   Dec 10, 2026" => "2026-12-10", "\n·\n\t Dec 19, 2019" => "2019-12-19", " · Dec 21, 20261" => "2026-12-21"}.each do |text, date|
  expect(page("2.0.28").sub(" · Dec 21, 2026", text), [late, old], 1, stale.sub("2026-12-21", date))
end
[" 21, 2026", "On Dec 21, 2026", "Dec , 2026", "Dec 121, 2026", "Dec 2x, 2026", "Dec 21, 202x", "Dec 21, 026"].each do |text|
  expect(page("2.0.28").sub("Dec 21, 2026", text), [old], 1, missing)
end
expect(page("2.0.28").sub("Dec 21, 2026", "D 21, 2026"), [old], 1, "ERROR: cannot read #{AMBER_FEED}.")
# The next page of the feed is the one named rel="next", however it is spaced and cased.
[%(<#{second}>;rel="next"), %(<#{second}>;\t  rel="NEXT")].each do |links|
  expect(page("2.0.28"), recent, 1, stale + " Newer 2.0.30 (2026-12-23T11:59:00Z) is within 24 hours.", pages: {second => [late, old]}, cli_links: links)
end
[%(<>; rel="next"), %(<#{second}>; rel="nextish")].each { |links| expect(page("2.0.28"), [old], 0, ok, cli_links: links) }
expect(page("2.0.28"), [old], 1, "ERROR: cannot read #{CLI_FEED}.", cli_links: %(<x>; rel="next"))
puts "Live versions, publication dates, grace period, feed filters and unavailable evidence passed"
