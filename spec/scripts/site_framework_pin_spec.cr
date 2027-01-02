require "spec"
require "file_utils"
require "random/secure"
require "../../scripts/site_framework_pin"

private def site_manifest(fields : Hash(String, String)) : String
  {"dependencies" => {"amber" => fields}}.to_yaml
end

private def site_lock(fields : Hash(String, String)) : String
  {"shards" => {"amber" => fields}}.to_yaml
end

private def with_site_pin_files(& : String, String, String ->) : Nil
  root = File.join(Dir.tempdir, "site-pin-#{Random::Secure.hex(8)}")
  Dir.mkdir(root)
  begin
    yield root, File.join(root, "shard.yml"), File.join(root, "shard.lock")
  ensure
    FileUtils.rm_r(root)
  end
end

private def site_pin_result(root : String) : Tuple(UInt8, String)
  errors = IO::Memory.new
  status = SiteFrameworkPin.check(root, errors)
  {status, errors.to_s}
end

describe SiteFrameworkPin do
  refusal = {1_u8, "The site requires a reviewed Amber commit and its matching lock.\n"}
  original = {"github" => "amberframework/amber", "commit" => "d291e0930dd22b14a2d10f75a9de063abb0e64e4"}
  upgrade = {"github" => "amberframework/amber", "commit" => "0ebea9c8314bcfc6a166840e43715888d6c68099", "version" => "2.0.0-beta.26"}
  candidate = {"github" => "amberframework/amber", "commit" => "a946d294d17d771972dc0da7dd67af58824d6748", "version" => "2.0.0-rc.1"}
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
  candidate_lock = {
    "git"      => "https://github.com/amberframework/amber.git",
    "version"  => "2.0.0-rc.1+git.commit.a946d294d17d771972dc0da7dd67af58824d6748",
    "checksum" => "sha256-v2:b8b2a313696e8dd1c81262dadac9eee9be600aabcec67a7d7ecc11b376499b03",
  }

  it "accepts each reviewed selection only with its matching lock" do
    SiteFrameworkPin.reviewed?(site_manifest(original), site_lock(previous)).should be_true
    SiteFrameworkPin.reviewed?(site_manifest(upgrade), site_lock(proposed)).should be_true
    SiteFrameworkPin.reviewed?(site_manifest(original), site_lock(proposed)).should be_false
    SiteFrameworkPin.reviewed?(site_manifest(upgrade), site_lock(previous)).should be_false
  end

  it "accepts the release candidate only with its own lock" do
    SiteFrameworkPin.reviewed?(site_manifest(candidate), site_lock(candidate_lock)).should be_true
    SiteFrameworkPin.reviewed?(site_manifest(candidate), site_lock(proposed)).should be_false
    SiteFrameworkPin.reviewed?(site_manifest(upgrade), site_lock(candidate_lock)).should be_false
  end

  it "requires every field of each reviewed selection exactly" do
    { {original, previous}, {upgrade, proposed}, {candidate, candidate_lock} }.each do |declared, locked|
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
      alternate_lock = locked.dup
      alternate_lock["branch"] = "main"
      SiteFrameworkPin.reviewed?(site_manifest(declared), site_lock(alternate_lock)).should be_false
    end
    shortened = site_manifest(upgrade).sub("d6c68099", "d6c6809")
    SiteFrameworkPin.reviewed?(shortened, site_lock(proposed)).should be_false
    changed = site_lock(previous).sub("0957e574", "0957e575")
    SiteFrameworkPin.reviewed?(site_manifest(original), changed).should be_false
  end

  it "returns zero silently for each pair and rechecks the files after a refusal" do
    with_site_pin_files do |root, manifest, lock|
      File.write(manifest, site_manifest(original))
      File.write(lock, site_lock(previous))
      site_pin_result(root).should eq({0_u8, ""})
      File.write(manifest, site_manifest(upgrade))
      site_pin_result(root).should eq(refusal)
      File.write(lock, site_lock(proposed))
      site_pin_result(root).should eq({0_u8, ""})
    end
  end

  it "reports one exact refusal for missing, non-file, empty or malformed input on either side" do
    with_site_pin_files do |root, manifest, lock|
      site_pin_result(root).should eq(refusal)
      File.write(manifest, site_manifest(upgrade))
      site_pin_result(root).should eq(refusal)
      Dir.mkdir(lock)
      site_pin_result(root).should eq(refusal)
      Dir.delete(lock)
      File.write(lock, "")
      site_pin_result(root).should eq(refusal)
      File.write(lock, "shards: [")
      site_pin_result(root).should eq(refusal)
      File.write(lock, site_lock(proposed))
      File.delete(manifest)
      site_pin_result(root).should eq(refusal)
      Dir.mkdir(manifest)
      site_pin_result(root).should eq(refusal)
      Dir.delete(manifest)
      File.write(manifest, "")
      site_pin_result(root).should eq(refusal)
      File.write(manifest, "dependencies: [")
      site_pin_result(root).should eq(refusal)
    end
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
