require_relative "check_live_releases"

NOW = Time.utc(2026, 12, 23, 12)
def release(version, age, draft: false)
  {"tag_name" => "v#{version}", "published_at" => (NOW - age).iso8601, "draft" => draft}
end

def page(version)
  %(<span>Framework <a href="https://github.com/amberframework/amber/releases/tag/v2.0.0-beta.24">2.0.0-beta.24</a> · Dec 22, 2026 · CLI <a href="https://github.com/amberframework/amber_cli/releases/tag/v#{version}">#{version}</a> · Dec 21, 2026</span> Recorded with Amber CLI 2.0.21)
end

def expect(page, feed, status, line, now: NOW)
  result = LiveReleases.check(now: now) do |url|
    raise "unreachable" if page.nil?
    case url
    when "https://amberframework.org/" then page
    when "https://api.github.com/repos/amberframework/amber/releases?per_page=100"
      JSON.generate([release("2.0.0-beta.24", 90_000)])
    when "https://api.github.com/repos/amberframework/amber_cli/releases?per_page=100" then JSON.generate(feed)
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
expect(page("2.0.28"), [release("2.0.30", 89_000, draft: true), release("data-only", 90_000), old], 0, ok)
expect(page("2.0.28").sub(">2.0.28<", "><"), [old], 1, "ERROR: missing or invalid Amber CLI version on https://amberframework.org/.")
expect(nil, [old], 1, "ERROR: cannot read https://amberframework.org/.")
expect(page("2.0.28"), [], 1, "ERROR: no published Amber CLI releases.")
expect(page("2.0.30"), [late], 0, ok)
expect(page("2.0.28").gsub("beta.24", "beta.23"), [old], 1, "STALE Amber: live 2.0.0-beta.23 (2026-12-22), GitHub 2.0.0-beta.24 (2026-12-22T11:00:00Z).")
puts "Live versions, publication dates, grace period, feed filters and unavailable evidence passed"
