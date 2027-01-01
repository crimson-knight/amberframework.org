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

# Each way to get one field wrong: any one character changed, the field left
# out, one character more, and a field nobody reviewed.
private def each_single_change(fields : Hash(String, String), & : Hash(String, String) ->) : Nil
  fields.each do |key, value|
    value.each_char_with_index do |char, index|
      yield fields.merge({key => value.sub(index, char == '0' ? '1' : '0')})
    end
    yield fields.merge({key => value + "0"})
    yield fields.reject(key)
  end
  yield fields.merge({"branch" => "main"})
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

  # The three pairs above are this spec's own copy: a missing or altered entry
  # in the script fails here.
  it "accepts each manifest with its own lock and refuses every single change to either" do
    list_of_pairs = [{original, previous}, {upgrade, proposed}, {candidate, candidate_lock}]
    list_of_pairs.each_with_index do |(declared, locked), pair_index|
      list_of_pairs.each_with_index do |(_, other_lock), lock_index|
        SiteFrameworkPin.reviewed?(site_manifest(declared), site_lock(other_lock)).should eq(pair_index == lock_index)
      end
      each_single_change(declared) do |changed|
        SiteFrameworkPin.reviewed?(site_manifest(changed), site_lock(locked)).should be_false, changed.to_s
      end
      each_single_change(locked) do |changed|
        SiteFrameworkPin.reviewed?(site_manifest(declared), site_lock(changed)).should be_false, changed.to_s
      end
    end
    unknown = candidate.merge({"version" => "2.0.0-rc.2"})
    unknown_lock = candidate_lock.merge({"version" => candidate_lock["version"].sub("rc.1", "rc.2")})
    SiteFrameworkPin.reviewed?(site_manifest(unknown), site_lock(unknown_lock)).should be_false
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

  it "refuses a tag, an anchor or a merge key at each level of either file" do
    {"dependencies" => site_manifest(original), "shards" => site_lock(previous)}.each do |section, text|
      other = section == "shards" ? site_manifest(original) : site_lock(previous)
      accepts = ->(source : String) { section == "shards" ? SiteFrameworkPin.reviewed?(other, source) : SiteFrameworkPin.reviewed?(source, other) }
      source = text.lchop("---\n")
      accepts.call(source).should be_true
      {"!other ", "&source "}.each do |mark|
        {
          "--- #{mark}\n#{source}",
          source.sub("#{section}:", "#{mark}#{section}:"),
          source.sub("#{section}:", "#{section}: #{mark}"),
          source.sub("amber:", "#{mark}amber:"),
          source.sub("amber:", "amber: #{mark}"),
          source.sub(/^    (\w+): /m, "    #{mark}\\1: "),
          source.sub(/^    (\w+): /m, "    \\1: #{mark}"),
        }.each do |marked|
          YAML.parse(marked)[section]["amber"].as_h.size.should eq(YAML.parse(source)[section]["amber"].as_h.size)
          accepts.call(marked).should be_false, marked
        end
      end
      {"<<: {}\n#{source}", source.sub("  amber:", "  <<: {}\n  amber:"), source.sub("  amber:\n", "  amber:\n    <<: {}\n"),
       "other: {}\n", "#{section}: []\n", "#{section}: {}\n", "#{section}: {amber: text}\n"}.each do |refused|
        accepts.call(refused).should be_false, refused
      end
    end
  end

  it "requires one active unambiguous Amber entry per document" do
    manifest = site_manifest(original)
    lock = site_lock(previous)
    comment = "# commit: d291e0930dd22b14a2d10f75a9de063abb0e64e4 # v2.0.0-beta.10\n"
    SiteFrameworkPin.reviewed?(comment + manifest, lock).should be_true
    {"", "---\n", "[]", "dependencies: [", comment, manifest + manifest,
     manifest.sub("amber:", "other:"), manifest.sub("amber:", "amber: {}\n  amber:"),
     manifest.sub("dependencies:", "dependencies: {}\ndependencies:"),
     manifest.sub("commit:", "commit: bad\n    commit:"), manifest.sub("commit:", "commit: !unverified"),
     manifest.sub("github:", "<<: {}\n    github:"), manifest.sub("github:", "github: &source"),
     manifest.sub("github: amberframework/amber", "github: [amberframework/amber]")}.each do |invalid|
      SiteFrameworkPin.reviewed?(invalid, lock).should be_false
    end
    {"", "---\n", "shards: [", lock + lock, lock.sub("amber:", "other:"),
     lock.sub("checksum:", "checksum: unknown\n    checksum:")}.each do |invalid|
      SiteFrameworkPin.reviewed?(manifest, invalid).should be_false
    end
  end
end
