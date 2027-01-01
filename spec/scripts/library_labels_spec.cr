require "spec"
require "../../scripts/library_labels"

# The text with one library's version replaced; its commit stays.
private def with_label(text : String, library : String, label : String) : String
  changed = text.sub(/^(  #{library}:\n(?:    .*\n)*?    version: "?)[^"+\n]+/m, "\\1#{label}")
  changed.should_not eq(text)
  changed
end

describe LibraryLabels do
  manifest = "dependencies:\n  amber:\n    version: \"2.0.0-rc.1\"\n    commit: a946d294\n"
  lock = "shards:\n  amber:\n    version: 2.0.0-rc.1+git.commit.a946d294\n  beryl:\n    version: 0.2.14\n"
  installed = {"amber" => "2.0.0-rc.1", "beryl" => "0.2.14"}

  it "accepts labels equal to the installed versions, with and without a commit" do
    LibraryLabels.wrong_labels(manifest, lock, installed).should be_empty
  end

  it "names the file, the library and both versions of a wrong label" do
    LibraryLabels.wrong_labels(manifest, lock, installed.merge({"amber" => "2.0.0-rc.2"})).should eq([
      %(shard.yml gives amber the version "2.0.0-rc.1"; its installed source gives "2.0.0-rc.2".),
      %(shard.lock gives amber the version "2.0.0-rc.1"; its installed source gives "2.0.0-rc.2".),
    ])
    LibraryLabels.wrong_labels(manifest, lock.sub("0.2.14", "0.2.14+build.1"), installed).should eq([
      %(shard.lock gives beryl the version "0.2.14+build.1"; its installed source gives "0.2.14".),
    ])
  end

  it "refuses a dependency without a version and a library that is not installed" do
    LibraryLabels.wrong_labels(manifest.sub(/    version.*\n/, ""), lock, installed).should eq([
      %(shard.yml gives amber the version ""; its installed source gives "2.0.0-rc.1".),
    ])
    LibraryLabels.wrong_labels(manifest, lock, installed.reject("beryl")).should eq([
      %(shard.lock gives beryl the version "0.2.14"; its installed source gives nil.),
    ])
  end

  it "accepts this site's files and refuses one wrong label per library in either or both" do
    LibraryLabels.wrong_labels_in(".").should be_empty
    site_manifest = File.read("shard.yml")
    site_lock = File.read("shard.lock")
    version_by_library = YAML.parse(site_lock)["shards"].as_h.to_h do |library, entry|
      {library.as_s, entry["version"].as_s.partition("+git.commit.").first}
    end
    list_of_declared = YAML.parse(site_manifest)["dependencies"].as_h.keys.map(&.as_s)
    version_by_library.each_key do |library|
      wrong_lock = with_label(site_lock, library, "9.9.9")
      LibraryLabels.wrong_labels(site_manifest, wrong_lock, version_by_library).size.should eq(1)
      next unless library.in?(list_of_declared)

      wrong_manifest = with_label(site_manifest, library, "9.9.9")
      LibraryLabels.wrong_labels(wrong_manifest, site_lock, version_by_library).size.should eq(1)
      LibraryLabels.wrong_labels(wrong_manifest, wrong_lock, version_by_library).size.should eq(2)
    end
  end
end
