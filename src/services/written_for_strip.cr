require "ecr"
require "html"
require "./current_releases"
require "../models/version_declaration"

# The small strip near the top of a docs page or blog post that says which
# release the text was written for and what the current release is:
#
#   Written for Amber 2.0.0-beta.N · Current release 2.0.0-beta.N · What changed
#
# When the two match it reads "Written for Amber 2.0.0-beta.N (current)". A
# page with no `written_for` declaration renders nothing.
class WrittenForStrip
  struct Entry
    getter label : String
    getter written_version : String
    getter current_release : CurrentRelease?

    def initialize(@label, @written_version, @current_release)
    end

    def current? : Bool
      if release = current_release
        release.current?(written_version)
      else
        false
      end
    end
  end

  getter declaration : VersionDeclaration

  def initialize(@declaration, @index : ReleaseIndex = CurrentReleases.current)
  end

  def list_of_entries : Array(Entry)
    declaration.written_for.map do |key, written_version|
      Entry.new(
        label: CurrentReleases.label_for(key),
        written_version: written_version.lchop('v'),
        current_release: @index[key]?,
      )
    end
  end

  def written_on_text : String?
    declaration.written_on.try(&.to_s("%B %-d, %Y"))
  end

  ECR.def_to_s "src/views/shared/_written_for_strip.ecr"
end
