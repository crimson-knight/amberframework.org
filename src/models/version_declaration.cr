require "yaml"

# What a docs page or blog post declares about the versions it cites, read
# from its front matter (docs) or its blog/posts.yml entry (posts):
#
# ```yaml
# written_for: {amber: 2.0.0-beta.N, amber_cli: 2.0.N}
# written_on: 2026-11-07
# cites: [2.0.0-beta.N]
# ```
#
# `written_for` names the release of each tool the text was written against;
# the page shows it next to the current release. `cites` lists any other
# historical versions the text names (a benchmark run on an older beta). Every version
# literal in the text must be one of these, or a `{{release:KEY}}` token.
struct VersionDeclaration
  include YAML::Serializable

  getter written_for : Hash(String, String) = {} of String => String
  getter written_on : Time? = nil
  getter cites : Array(String) = [] of String

  def initialize(@written_for = {} of String => String, @written_on = nil, @cites = [] of String)
  end

  # Every version the text may name literally, without a leading "v".
  def list_of_declared_versions : Set(String)
    list_of_versions = Set(String).new
    written_for.each_value { |version| list_of_versions << version.lchop('v') }
    cites.each { |version| list_of_versions << version.lchop('v') }
    list_of_versions
  end

  def empty? : Bool
    written_for.empty?
  end
end
