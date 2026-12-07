require "./release_catalog"

# The newest published release of one tracked project, read from the release
# catalog (`config/github_releases.json`). Versions are given without the
# leading "v" that GitHub tags carry: `2.0.0-beta.N`, not `v2.0.0-beta.N`.
struct CurrentRelease
  getter key : String
  getter label : String
  getter repository : String
  getter newest : ReleaseRecord
  getter newest_stable : ReleaseRecord?
  getter newest_prerelease : ReleaseRecord?

  def initialize(@key, @label, @repository, @newest, @newest_stable, @newest_prerelease)
  end

  def version : String
    CurrentReleases.version_of(newest.tag_name)
  end

  def tag : String
    newest.tag_name
  end

  def url : String
    newest.url
  end

  def published_on : String
    newest.published_on
  end

  def published_time : Time
    Time.parse_rfc3339(newest.published_at)
  end

  # The newest release not marked as a prerelease, or nil when every release
  # in the catalog is a prerelease (Amber V2 betas, for example).
  def stable_version : String?
    if stable_release = newest_stable
      CurrentReleases.version_of(stable_release.tag_name)
    end
  end

  def releases_url : String
    "https://github.com/#{repository}/releases"
  end

  # The GitHub tag a version of this project is published under, following
  # the project's own convention (with or without a leading "v").
  def tag_for(written_version : String) : String
    bare_version = CurrentReleases.version_of(written_version)
    tag.starts_with?('v') ? "v#{bare_version}" : bare_version
  end

  # The GitHub page listing every commit between the version a page was
  # written for and the current release.
  def compare_url(written_version : String) : String
    "https://github.com/#{repository}/compare/#{tag_for(written_version)}...#{tag}"
  end

  def current?(written_version : String) : Bool
    CurrentReleases.version_of(written_version) == version
  end
end
