require_relative "check_live_releases"

NOW = Time.utc(2026, 12, 23, 12)
def release(version, age, draft: false)
  {"tag_name" => "v#{version}", "published_at" => (NOW - age).iso8601, "draft" => draft}
end

def page(version)
  %(<span>Framework <a href="https://github.com/amberframework/amber/releases/tag/v2.0.0-beta.24">2.0.0-beta.24</a> · Dec 22, 2026 · CLI <a href="https://github.com/amberframework/amber_cli/releases/tag/v#{version}">#{version}</a> · Dec 21, 2026</span> Recorded with Amber CLI 2.0.21)
end

CLI_FEED = "https://api.github.com/repos/amberframework/amber_cli/releases?per_page=100"
def expect(page, feed, status, line, now: NOW, pages: {})
  remaining = pages.keys
  result = LiveReleases.check(now: now) do |url, &headers|
    raise "unreachable" if page.nil?
    case url
    when "https://amberframework.org/" then page
    when "https://api.github.com/repos/amberframework/amber/releases?per_page=100"
      JSON.generate([release("2.0.0-beta.24", 90_000)])
    when CLI_FEED, *pages.keys
      entries = url == CLI_FEED ? feed : pages.fetch(url)
      raise "unreachable" unless entries
      next_url = remaining.shift
      links = %(<#{CLI_FEED}>; rel="first")
      links << %(, <#{next_url}>; rel="next", <#{pages.keys.last}>; rel="last") if next_url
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
accepted = ["2.10.12"] + %w[alpha beta rc pre dev].flat_map { |stage| ["2.0.28-#{stage}.10", "2.0.28-#{stage}.1.12"] }
accepted.each { |version| expect(page(version), [release(version, 90_000)], 0, ok) }
%w[3.0.28 2x0.28 2.0x28 2.x.28 2.0.x 2.0.28_beta.1 2.0.28-beta 2.0.28-betax1 2.0.28-beta.x 2.0.28-beta.1x2 2.0.28-beta.1. 2.0.28-gamma.1].each do |version|
  expect(page("2.0.28"), [release(version, 90_000)], 1, "ERROR: no published Amber CLI releases.")
end
puts "Live versions, publication dates, grace period, feed filters and unavailable evidence passed"
