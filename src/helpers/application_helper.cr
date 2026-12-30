module ApplicationHelper
  LAYOUT = "application.ecr"
  @title = "Amber Framework — Web development, crystal clear"
  @meta = "Build fast, typed web applications with Amber 2 and the Crystal language."
  @image = "characters/amber-hero-original-studio.webp"
  # Open Graph type; a blog post sets "article" and its ISO publication date.
  @og_type = "website"
  @published_on : String? = nil
  # The page search engines keep when two addresses show the same content; nil
  # means the requested address itself.
  @canonical_path : String? = nil
  @development : Bool? = Amber.env.development?

  # The current release of a tracked project (a `CurrentReleases::TRACKED_PROJECTS`
  # key), read from the release catalog. Views use this instead of writing a
  # version; see CONTRIBUTING.md ("Version references").
  def current_release(key : String) : CurrentRelease
    CurrentReleases.current[key]
  end

  # Text with every `{{release:KEY}}` token resolved.
  def release_text(text : String) : String
    ReleaseTokens.resolve(text)
  end
end
