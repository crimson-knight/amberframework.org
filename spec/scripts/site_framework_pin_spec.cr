require "spec"
require "../../scripts/site_framework_pin"

private def site_manifest(fields : Hash(String, String)) : String
  {"dependencies" => {"amber" => fields}}.to_yaml
end

private def site_lock(fields : Hash(String, String)) : String
  {"shards" => {"amber" => fields}}.to_yaml
end

describe SiteFrameworkPin do
  original = {"github" => "amberframework/amber", "commit" => "d291e0930dd22b14a2d10f75a9de063abb0e64e4"}
  upgrade = {"github" => "amberframework/amber", "commit" => "0ebea9c8314bcfc6a166840e43715888d6c68099", "version" => "2.0.0-beta.26"}
  previous = {
    "git"      => "https://github.com/amberframework/amber.git",
    "version"  => "2.0.0-beta.10+git.commit.d291e0930dd22b14a2d10f75a9de063abb0e64e4",
    "checksum" => "git-tree:fb4574c6b15b60357abd43ed0a1a8d7a0957e574",
  }
  proposed = {
    "git"      => "https://github.com/amberframework/amber.git",
    "version"  => "2.0.0-beta.26+git.commit.0ebea9c8314bcfc6a166840e43715888d6c68099",
    "checksum" => "sha256-v2:03479f99679d7ba717e1ddedea386fdc7b82f8fe870c7aec8621b63caed0a4b4",
  }

  it "accepts each reviewed selection only with its matching lock" do
    SiteFrameworkPin.reviewed?(site_manifest(original), site_lock(previous)).should be_true
    SiteFrameworkPin.reviewed?(site_manifest(upgrade), site_lock(proposed)).should be_true
    SiteFrameworkPin.reviewed?(site_manifest(original), site_lock(proposed)).should be_false
    SiteFrameworkPin.reviewed?(site_manifest(upgrade), site_lock(previous)).should be_false
  end

  it "requires every field of each reviewed selection exactly" do
    { {original, previous}, {upgrade, proposed} }.each do |declared, locked|
      declared.each do |key, value|
        changed = declared.dup
        changed.delete(key)
        SiteFrameworkPin.reviewed?(site_manifest(changed), site_lock(locked)).should be_false
        changed[key] = value + "0"
        SiteFrameworkPin.reviewed?(site_manifest(changed), site_lock(locked)).should be_false
      end
      locked.each do |key, value|
        changed = locked.dup
        changed.delete(key)
        SiteFrameworkPin.reviewed?(site_manifest(declared), site_lock(changed)).should be_false
        changed[key] = value + "0"
        SiteFrameworkPin.reviewed?(site_manifest(declared), site_lock(changed)).should be_false
      end
      alternate = declared.dup
      alternate["branch"] = "main"
      SiteFrameworkPin.reviewed?(site_manifest(alternate), site_lock(locked)).should be_false
    end
    shortened = site_manifest(upgrade).sub("d6c68099", "d6c6809")
    SiteFrameworkPin.reviewed?(shortened, site_lock(proposed)).should be_false
    changed = site_lock(previous).sub("0957e574", "0957e575")
    SiteFrameworkPin.reviewed?(site_manifest(original), changed).should be_false
  end

  it "requires one active unambiguous Amber entry per document" do
    manifest = site_manifest(original)
    lock = site_lock(previous)
    comment = "# commit: d291e0930dd22b14a2d10f75a9de063abb0e64e4 # v2.0.0-beta.10\n"
    SiteFrameworkPin.reviewed?(comment + manifest, lock).should be_true
    {"", "[]", "dependencies: [", comment, manifest + manifest,
     manifest.sub("amber:", "other:"), manifest.sub("amber:", "amber: {}\n  amber:"),
     manifest.sub("dependencies:", "dependencies: {}\ndependencies:"),
     manifest.sub("commit:", "commit: bad\n    commit:"), manifest.sub("commit:", "commit: !unverified"),
     manifest.sub("github:", "<<: {}\n    github:"), manifest.sub("github:", "github: &source"),
     manifest.sub("github: amberframework/amber", "github: [amberframework/amber]")}.each do |invalid|
      SiteFrameworkPin.reviewed?(invalid, lock).should be_false
    end
    {"", "shards: [", lock + lock, lock.sub("amber:", "other:"),
     lock.sub("checksum:", "checksum: unknown\n    checksum:")}.each do |invalid|
      SiteFrameworkPin.reviewed?(manifest, invalid).should be_false
    end
  end
end
