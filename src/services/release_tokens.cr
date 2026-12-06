require "./current_releases"

# Resolves `{{release:KEY}}` tokens to the current release from the release
# catalog. Pages, front matter, posts.yml summaries and SiteContent strings use
# the token wherever the text means "the version you should install" or "the
# latest", so a synced catalog updates every page without an edit.
#
# ```text
# {{release:amber}}          2.0.0-beta.N   (the newest release, no "v")
# {{release:amber.tag}}      v2.0.0-beta.N  (the GitHub tag)
# {{release:amber.url}}      https://github.com/amberframework/amber/releases/tag/v2.0.0-beta.N
# {{release:amber.date}}     December 4, 2026
# {{release:minecart.stable}} the newest release not marked as a prerelease
# ```
#
# KEY is one of `CurrentReleases::TRACKED_PROJECTS`. A token whose key has no
# release in the catalog is left as written, and the version-reference check
# (`scripts/check_version_references.cr`) fails on it.
module ReleaseTokens
  extend self

  PATTERN = /\{\{release:([a-z_]+)(?:\.([a-z_]+))?\}\}/

  LIST_OF_FIELDS = {"version", "tag", "url", "date", "stable"}

  # The catalog is consulted only when the text holds a token.
  def resolve(text : String, index : ReleaseIndex? = nil) : String
    return text unless text.includes?("{{release:")

    index ||= CurrentReleases.current
    text.gsub(PATTERN) do |token, token_match|
      value_for(index, token_match[1], token_match[2]?) || token
    end
  end

  # The value a token stands for, or nil when the key or field is unknown or
  # the catalog has no release for the key.
  def value_for(index : ReleaseIndex, key : String, field : String?) : String?
    current_release = index[key]?
    return unless current_release

    case field || "version"
    when "version" then current_release.version
    when "tag"     then current_release.tag
    when "url"     then current_release.url
    when "date"    then current_release.published_on
    when "stable"  then current_release.stable_version
    end
  end

  # Every token in the text that `resolve` would leave unresolved.
  def list_of_unresolved_tokens(text : String, index : ReleaseIndex = CurrentReleases.current) : Array(String)
    list_of_tokens = [] of String
    text.scan(PATTERN) do |token_match|
      list_of_tokens << token_match[0] unless value_for(index, token_match[1], token_match[2]?)
    end
    list_of_tokens
  end
end
