# Builds a ReleaseIndex from made-up releases so specs do not depend on what
# the hourly catalog sync last wrote.
def spec_release(project : String, repository : String, tag_name : String, published_at : String, prerelease : Bool = false) : ReleaseRecord
  ReleaseRecord.new(
    project: project,
    repository: repository,
    tag_name: tag_name,
    name: tag_name,
    published_at: published_at,
    published_on: Time.parse_rfc3339(published_at).to_s("%B %-d, %Y"),
    prerelease: prerelease,
    url: "https://github.com/#{repository}/releases/tag/#{tag_name}",
    body: "",
  )
end

def spec_release_index : ReleaseIndex
  CurrentReleases.from_snapshot(ReleaseSnapshot.new(1, "2026-12-06T00:00:00Z", [
    spec_release("Amber Framework", "amberframework/amber", "v2.0.0-beta.17", "2026-11-29T18:13:22Z", prerelease: true),
    spec_release("Amber Framework", "amberframework/amber", "v2.0.0-beta.18", "2026-12-04T20:42:10Z", prerelease: true),
    spec_release("Amber CLI", "amberframework/amber_cli", "v2.0.21", "2026-12-03T17:49:00Z"),
    spec_release("Amber CLI", "amberframework/amber_cli", "v2.0.20", "2026-11-30T20:39:46Z"),
    spec_release("Minecart", "crimson-knight/shards", "v2025.11.25.10", "2026-11-25T23:27:25Z"),
    spec_release("Minecart", "crimson-knight/shards", "v2025.11.25.11", "2026-12-01T10:00:00Z", prerelease: true),
  ]))
end
