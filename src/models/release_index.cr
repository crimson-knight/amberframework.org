require "./current_release"
require "./release_catalog"

# The current release of every tracked project, keyed by token key
# (`CurrentReleases::TRACKED_PROJECTS`).
class ReleaseIndex
  # Raised when a view asks for a project the release catalog has no release for.
  class MissingRelease < Exception
    def initialize(key : String, list_of_known_keys : Array(String))
      super(%(The release catalog (#{ReleaseCatalog::PATH}) has no release for "#{key}". Keys with a release: #{list_of_known_keys.join(", ")}.))
    end
  end

  getter current_release_by_key : Hash(String, CurrentRelease)

  def initialize(@current_release_by_key)
  end

  def []?(key : String) : CurrentRelease?
    current_release_by_key[key]?
  end

  def [](key : String) : CurrentRelease
    current_release_by_key[key]? || raise MissingRelease.new(key, keys)
  end

  def keys : Array(String)
    current_release_by_key.keys
  end
end
