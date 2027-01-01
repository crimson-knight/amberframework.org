require "yaml"

# The SBOM, the vulnerability audit and people read a library's version from
# shard.yml and shard.lock. Minecart installs a library pinned by commit without
# comparing that version, so this compares each one with the version in the
# installed library's own shard.yml.
module LibraryLabels
  COMMIT_PIN = "+git.commit."

  # One line for each version that differs, is missing, or has no installed library.
  def self.wrong_labels(manifest : String, lock : String, version_by_library : Hash(String, String)) : Array(String)
    list_of_labels = YAML.parse(manifest)["dependencies"].as_h.map do |library, entry|
      {"shard.yml", library.as_s, entry["version"]?.to_s}
    end
    YAML.parse(lock)["shards"].as_h.each do |library, entry|
      list_of_labels << {"shard.lock", library.as_s, entry["version"].as_s.partition(COMMIT_PIN).first}
    end
    list_of_labels.compact_map do |file, library, label|
      installed_version = version_by_library[library]?
      next if label == installed_version

      "#{file} gives #{library} the version #{label.inspect}; its installed source gives #{installed_version.inspect}."
    end
  end

  # The same answer for the files and the installed libraries in *root*.
  def self.wrong_labels_in(root : String) : Array(String)
    version_by_library = Dir.glob(File.join(root, "lib", "*", "shard.yml")).to_h do |path|
      {File.basename(File.dirname(path)), YAML.parse(File.read(path))["version"].to_s}
    end
    wrong_labels(File.read(File.join(root, "shard.yml")), File.read(File.join(root, "shard.lock")), version_by_library)
  end
end
