require "../models/release_catalog"
require "../models/release_index"

# Answers "what is the current release of X?" for every page, view and check
# on the site. This is the one source of the versions the site publishes; see
# CONTRIBUTING.md ("Version references").
module CurrentReleases
  extend self

  # Token key => the catalog's project title and the name readers see. A key
  # here is what `{{release:KEY}}`, `current_release(KEY)` and `written_for`
  # accept. The catalog's projects come from config/release_repositories.json.
  TRACKED_PROJECTS = {
    "amber"          => {title: "Amber Framework", label: "Amber"},
    "amber_cli"      => {title: "Amber CLI", label: "Amber CLI"},
    "grant"          => {title: "Grant", label: "Grant"},
    "asset_pipeline" => {title: "Asset Pipeline", label: "Asset Pipeline"},
    "micrate"        => {title: "Micrate", label: "Micrate"},
    "minecart"       => {title: "Minecart", label: "Minecart"},
    "crystal_alpha"  => {title: "Crystal Alpha", label: "Crystal Alpha"},
    "gemma"          => {title: "Gemma", label: "Gemma"},
  }

  @@cache_mutex = Mutex.new
  @@cached_index : ReleaseIndex? = nil
  @@cached_modification_time : Time? = nil

  # The index for the catalog on disk. It is rebuilt when the catalog file
  # changes, so a synced catalog shows up without a restart.
  def current : ReleaseIndex
    @@cache_mutex.synchronize do
      modification_time = File.info?(ReleaseCatalog::PATH).try(&.modification_time)
      cached_index = @@cached_index
      if cached_index && modification_time == @@cached_modification_time
        cached_index
      else
        # A catalog that cannot be read keeps the last good index (the
        # loader logs why); with none yet, the site has no current releases.
        snapshot = ReleaseCatalog.load?(ReleaseCatalog::PATH)
        fresh_index = if snapshot
                        from_snapshot(snapshot)
                      else
                        cached_index || from_snapshot(ReleaseCatalog.empty_snapshot)
                      end
        @@cached_index = fresh_index
        @@cached_modification_time = modification_time
        fresh_index
      end
    end
  end

  def from_snapshot(snapshot : ReleaseSnapshot) : ReleaseIndex
    current_release_by_key = {} of String => CurrentRelease

    TRACKED_PROJECTS.each do |key, project|
      list_of_releases = ReleaseCatalog.for_project(snapshot, project[:title])
      next if list_of_releases.empty?

      newest = list_of_releases.max_by(&.published_at)
      list_of_stable_releases = list_of_releases.reject(&.prerelease)
      list_of_prereleases = list_of_releases.select(&.prerelease)

      current_release_by_key[key] = CurrentRelease.new(
        key: key,
        label: project[:label],
        repository: newest.repository,
        newest: newest,
        newest_stable: list_of_stable_releases.max_by?(&.published_at),
        newest_prerelease: list_of_prereleases.max_by?(&.published_at),
      )
    end

    ReleaseIndex.new(current_release_by_key)
  end

  # "v2.0.0-beta.N" => "2.0.0-beta.N"; "2.0.N" stays "2.0.N".
  def version_of(tag_or_version : String) : String
    tag_or_version.lchop('v')
  end

  def label_for(key : String) : String
    if project = TRACKED_PROJECTS[key]?
      project[:label]
    else
      key
    end
  end
end
