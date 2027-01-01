require "yaml"

# Each upgrade reviews one complete source identity here. The original beta.10
# manifest pins just the commit. Later manifests also declare the exact version.
module SiteFrameworkPin
  private REVIEWED = {
    {"2.0.0-beta.10", "d291e0930dd22b14a2d10f75a9de063abb0e64e4", "git-tree:fb4574c6b15b60357abd43ed0a1a8d7a0957e574", false},
    {"2.0.0-beta.26", "0ebea9c8314bcfc6a166840e43715888d6c68099", "sha256-v2:03479f99679d7ba717e1ddedea386fdc7b82f8fe870c7aec8621b63caed0a4b4", true},
    {"2.0.0-rc.1", "a946d294d17d771972dc0da7dd67af58824d6748", "sha256-v2:b8b2a313696e8dd1c81262dadac9eee9be600aabcec67a7d7ecc11b376499b03", true},
  }

  # Returns zero for a reviewed pair in *root*. Otherwise writes one diagnostic
  # to *errors* and returns one.
  def self.check(root : String, errors : IO) : UInt8
    return 0_u8 if reviewed_files?(root)

    errors.puts "The site requires a reviewed Amber commit and its matching lock."
    1_u8
  end

  private def self.reviewed_files?(root : String) : Bool
    manifest = File.join(root, "shard.yml")
    lock = File.join(root, "shard.lock")
    return false unless File.file?(manifest) && File.file?(lock)

    reviewed?(File.read(manifest), File.read(lock))
  rescue IO::Error
    false
  end

  # Returns true when *manifest* and *lock* select the same reviewed release
  # with exactly the expected selectors.
  def self.reviewed?(manifest : String, lock : String) : Bool
    declared = selection(manifest, "dependencies") || return false
    locked = selection(lock, "shards") || return false
    REVIEWED.any? do |version, commit, checksum, has_version|
      expected = {"github" => "amberframework/amber", "commit" => commit}
      expected["version"] = version if has_version
      declared == expected && locked == {
        "git"      => "https://github.com/amberframework/amber.git",
        "version"  => "#{version}+git.commit.#{commit}",
        "checksum" => checksum,
      }
    end
  end

  private def self.selection(source : String, section : String) : Hash(String, String)?
    documents = YAML::Nodes.parse_all(source)
    return unless documents.size == 1
    root = documents.first.nodes.first? || return
    entries = mapping(root) || return
    collection = entries[section]? || return
    dependencies = mapping(collection) || return
    amber = dependencies["amber"]? || return
    fields = mapping(amber) || return
    values = {} of String => String
    fields.each do |key, value|
      return unless value.is_a?(YAML::Nodes::Scalar)
      values[key] = value.value
    end
    values
  rescue YAML::Error
    nil
  end

  # Read the nodes before key lookup so a duplicate or merge cannot hide a pin.
  private def self.mapping(node : YAML::Nodes::Node) : Hash(String, YAML::Nodes::Node)?
    return unless node.is_a?(YAML::Nodes::Mapping)
    return if node.tag || node.anchor
    fields = {} of String => YAML::Nodes::Node
    node.each do |key, value|
      return unless key.is_a?(YAML::Nodes::Scalar)
      return if key.tag || key.anchor || value.tag || value.anchor
      return if key.value == "<<" || fields.has_key?(key.value)
      fields[key.value] = value
    end
    fields
  end
end
