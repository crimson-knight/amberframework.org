require "spec"
require "yaml"

# Every library in shard.lock has a full commit and the version label that its
# installed source declares, and shard.yml repeats both. Minecart installs by
# commit and ignores the labels; people, the SBOM and the release program read
# them. A library without a commit stands in libraries_without_commit.yml with
# the reason. Every app carries this same file: library_labels_file_spec.cr
# holds its SHA-256, and what differs in an app goes into that list.
private module LibraryLabel
  alias Entries = Hash(String, Hash(String, String))

  FULL_COMMIT = /\A[0-9a-f]{40}\z/

  struct Manifest
    include YAML::Serializable
    getter dependencies = Entries.new
    getter development_dependencies = Entries.new
  end

  struct Lock
    include YAML::Serializable
    getter shards : Entries
  end

  struct InstalledSource
    include YAML::Serializable
    getter version : String?
  end

  # Returns one line for each fault, shard.lock first. *declared* holds the
  # version each installed source declares, *listed* the reason each library
  # without a commit has.
  def self.faults(manifest : String, lock : String, declared : Hash(String, String?), listed : Hash(String, String)) : Array(String)
    locked = Lock.from_yaml(lock).shards
    faults = [] of String
    locked.each do |name, entry|
      label, separator, commit = entry["version"]?.to_s.partition("+git.commit.")
      faults << "#{name}: shard.lock has the wrong version label" if label != declared[name]?
      if listed.has_key?(name)
        faults << "#{name}: listed without a commit, but shard.lock has one" unless separator.empty?
      elsif !commit.matches?(FULL_COMMIT)
        faults << "#{name}: shard.lock has no full commit"
      end
    end
    file = Manifest.from_yaml(manifest)
    [file.dependencies, file.development_dependencies].flat_map(&.to_a).each do |name, entry|
      commit = entry["commit"]?.to_s
      faults << "#{name}: shard.yml has the wrong version label" if entry["version"]? != declared[name]?
      if !commit.matches?(FULL_COMMIT)
        faults << "#{name}: shard.yml has no full commit"
      elsif locked[name]?.try(&.["version"]?).to_s.partition("+git.commit.").last != commit
        faults << "#{name}: shard.yml and shard.lock have different commits"
      end
      faults << "#{name}: shard.yml has a tag or branch" if entry.has_key?("tag") || entry.has_key?("branch")
    end
    listed.each do |name, reason|
      faults << "#{name}: listed without a commit, but missing from shard.lock" unless locked.has_key?(name)
      faults << "#{name}: listed without a reason" if reason.blank?
    end
    faults
  end
end

# The states of one library and the fault each one is, declared once for the walk.
private module LibraryLabelWalk
  RIGHT = "a" * 40
  OTHER = "b" * 40

  LABELS = {"1.2.0" => false, "1.1.9" => true, "1.2.1" => true, "v1.2.0" => true, "" => true}

  # The commit lines of shard.yml, and what each one lacks.
  MANIFEST_COMMITS = {
    "commit: #{RIGHT}"               => [] of String,
    "commit: #{OTHER}"               => [] of String,
    ""                               => ["has no full commit"],
    "commit: #{RIGHT[1..]}"          => ["has no full commit"],
    "commit: #{RIGHT}a"              => ["has no full commit"],
    "commit: v1.2.0"                 => ["has no full commit"],
    "tag: v1.2.0"                    => ["has no full commit", "has a tag or branch"],
    "branch: main"                   => ["has no full commit", "has a tag or branch"],
    "commit: #{RIGHT}, tag: v1.2.0"  => ["has a tag or branch"],
    "commit: #{RIGHT}, branch: main" => ["has a tag or branch"],
  }

  # The commits of shard.lock, and whether each one is a full commit.
  LOCK_COMMITS = {
    "+git.commit.#{RIGHT}"      => true,
    "+git.commit.#{OTHER}"      => true,
    ""                          => false,
    "+git.commit.#{RIGHT[1..]}" => false,
    "+git.commit.#{RIGHT}a"     => false,
    "+git.commit.v1.2.0"        => false,
  }

  record Direct, label : String, commit : String, lock_label : String, lock_commit : String do
    def manifest(name : String) : String
      fields = [] of String
      fields << "version: \"#{label}\"" unless label.empty?
      fields << commit unless commit.empty?
      "  #{name}: {#{fields.join(", ")}}\n"
    end

    def lock(name : String) : String
      LibraryLabelWalk.lock(name, lock_label + lock_commit)
    end

    def lock_faults(name : String) : Array(String)
      faults = [] of String
      faults << "#{name}: shard.lock has the wrong version label" if LABELS[lock_label]
      faults << "#{name}: shard.lock has no full commit" unless LOCK_COMMITS[lock_commit]
      faults
    end

    def manifest_faults(name : String) : Array(String)
      lacks = MANIFEST_COMMITS[commit]
      faults = [] of String
      faults << "#{name}: shard.yml has the wrong version label" if LABELS[label]
      if !lacks.includes?("has no full commit") && "+git.commit.#{commit[8, 40]}" != lock_commit
        faults << "#{name}: shard.yml and shard.lock have different commits"
      end
      faults.concat(lacks.map { |lack| "#{name}: shard.yml #{lack}" })
    end
  end

  def self.lock(name : String, version : String) : String
    version.empty? ? "  #{name}: {git: here}\n" : "  #{name}: {git: here, version: \"#{version}\"}\n"
  end

  def self.list_of_direct_states : Array(Direct)
    LABELS.keys.flat_map do |label|
      MANIFEST_COMMITS.keys.flat_map do |commit|
        LABELS.keys.flat_map { |lock_label| LOCK_COMMITS.keys.map { |lock_commit| Direct.new(label, commit, lock_label, lock_commit) } }
      end
    end
  end

  def self.faults(libraries : Hash(String, Direct)) : Array(String)
    manifest = "dependencies:\n  sound: {version: 1.2.0, commit: #{RIGHT}}\ndevelopment_dependencies: {}\n"
    lock = "shards:\n  sound: {version: 1.2.0+git.commit.#{RIGHT}}\n"
    libraries.each do |name, state|
      manifest = name == "two" ? manifest.sub(" {}\n", "\n#{state.manifest(name)}") : manifest.sub("development", "#{state.manifest(name)}development")
      lock += state.lock(name)
    end
    LibraryLabel.faults(manifest, lock, {"sound" => "1.2.0", "one" => "1.2.0", "two" => "1.2.0"} of String => String?, {} of String => String)
  end
end

describe "the version labels and commits of the locked libraries" do
  it "are right in this app's shard.yml and shard.lock" do
    declared = Dir.glob("lib/*/shard.yml").to_h { |path| {path.split('/')[1], LibraryLabel::InstalledSource.from_yaml(File.read(path)).version} }
    listed = Hash(String, String).from_yaml(File.read("spec/config/libraries_without_commit.yml"))
    LibraryLabel.faults(File.read("shard.yml"), File.read("shard.lock"), declared, listed).should eq([] of String)
  end

  it "give every fault of one library, in every combination of both files" do
    states = LibraryLabelWalk.list_of_direct_states
    states.size.should eq(1_500)
    states.each do |state|
      LibraryLabelWalk.faults({"one" => state}).should eq(state.lock_faults("one") + state.manifest_faults("one"))
    end
  end

  it "give the faults of zero, one and two libraries together" do
    right = LibraryLabelWalk::Direct.new("1.2.0", "commit: #{LibraryLabelWalk::RIGHT}", "1.2.0", "+git.commit.#{LibraryLabelWalk::RIGHT}")
    states = LibraryLabelWalk::LABELS.keys.flat_map { |label| [right.copy_with(label: label), right.copy_with(lock_label: label)] }
    states.concat(LibraryLabelWalk::MANIFEST_COMMITS.keys.map { |commit| right.copy_with(commit: commit) })
    states.concat(LibraryLabelWalk::LOCK_COMMITS.keys.map { |commit| right.copy_with(lock_commit: commit) })
    states.uniq!
    states.size.should eq(23)
    LibraryLabelWalk.faults({} of String => LibraryLabelWalk::Direct).should be_empty
    states.each_cartesian(states) do |one, two|
      LibraryLabelWalk.faults({"one" => one, "two" => two}).should eq(
        one.lock_faults("one") + two.lock_faults("two") + one.manifest_faults("one") + two.manifest_faults("two"))
    end
  end

  it "name both libraries when two labels are wrong" do
    lock = "shards:\n  one: {version: 0.0.1+git.commit.#{"a" * 40}}\n  two: {version: 0.0.1+git.commit.#{"b" * 40}}\n"
    LibraryLabel.faults("name: app\n", lock, {"one" => "1.0.0", "two" => "2.0.0"} of String => String?, {} of String => String).should eq([
      "one: shard.lock has the wrong version label",
      "two: shard.lock has the wrong version label",
    ])
  end

  it "accept a library without a commit only when the list gives a reason" do
    LibraryLabelWalk::LABELS.each do |label, wrong_label|
      LibraryLabelWalk::LOCK_COMMITS.each do |commit, full|
        [nil, "", " ", "Its release is asked for by version"].each do |reason|
          lock = "shards:\n#{LibraryLabelWalk.lock("one", label + commit)}"
          expected = [] of String
          expected << "one: shard.lock has the wrong version label" if wrong_label
          expected << "one: shard.lock has no full commit" if reason.nil? && !full
          expected << "one: listed without a commit, but shard.lock has one" if reason && !commit.empty?
          expected << "one: listed without a reason" if reason.try(&.blank?)
          listed = reason ? {"one" => reason} : {} of String => String
          LibraryLabel.faults("name: app\n", lock, {"one" => "1.2.0"} of String => String?, listed).should eq(expected)
        end
      end
    end
  end

  it "refuse a list, a shard.yml or an installed folder that disagrees with shard.lock" do
    pin = "dependencies:\n  one: {version: 1.2.0, commit: #{"a" * 40}}\n"
    lock = "shards:\n  one: {version: 1.2.0}\n"
    declared = {"one" => "1.2.0"} of String => String?
    none = {} of String => String
    LibraryLabel.faults(pin, lock, declared, {"one" => "a reason"}).should eq(["one: shard.yml and shard.lock have different commits"])
    LibraryLabel.faults("dependencies:\n  one: {version: 1.2.0}\n", lock, declared, {"one" => "a reason"}).should eq(["one: shard.yml has no full commit"])
    LibraryLabel.faults(pin, "shards: {}\n", declared, none).should eq(["one: shard.yml and shard.lock have different commits"])
    LibraryLabel.faults("name: app\n", "shards: {}\n", declared, {"one" => "a reason"}).should eq(["one: listed without a commit, but missing from shard.lock"])
    LibraryLabel.faults("name: app\n", lock, {} of String => String?, {"one" => "a reason"}).should eq(["one: shard.lock has the wrong version label"])
  end

  it "are checked by the same file in every app" do
    File.read("spec/config/library_labels_file_spec.cr").sub(/[0-9a-f]{64}/, "").should eq(<<-CRYSTAL)
      require "spec"
      require "beryl"

      # library_labels_spec.cr is the same file in every app. A change to it is made in
      # every app, with the new SHA-256 here; this app's own facts stand in
      # libraries_without_commit.yml.
      describe "library_labels_spec.cr" do
        it "is the shared file, byte for byte" do
          Beryl::Crypto::V1::SHA256.digest(File.read("spec/config/library_labels_spec.cr").to_slice).hexstring.should eq(
            "")
        end
      end

      CRYSTAL
  end
end
