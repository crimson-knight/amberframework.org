require "file_utils"
require "../spec_helper"
require "../../scripts/homebrew_tap_pins/homebrew_tap_pin_audit"
require "../../scripts/homebrew_tap_pins/homebrew_tap_pin_bump"

private def run_git(folder : String, *arguments : String) : String
  output = IO::Memory.new
  list_of_arguments = ["-c", "user.name=Spec", "-c", "user.email=spec@example.com", "-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null"] + arguments.to_a
  Process.run("git", list_of_arguments, chdir: folder, output: output, error: STDERR).success?.should be_true
  output.to_s.strip
end

# Two real tap repositories and a site folder, removed afterwards.
private class TapFixture
  getter site_path : String
  getter remote_base : String

  def initialize(@folder : String)
    @site_path = File.join(@folder, "site")
    @remote_base = File.join(@folder, "remotes")
    Dir.mkdir_p(File.dirname(page_path))
    {cli_tap_path, compiler_tap_path}.each do |tap_path|
      Dir.mkdir_p(File.join(tap_path, "Formula"))
      run_git(tap_path, "init", "--quiet")
    end
  end

  def self.open(& : TapFixture ->) : Nil
    folder = File.join(Dir.tempdir, "tap-pins-#{Random::Secure.hex(6)}")
    yield new(folder)
  ensure
    FileUtils.rm_rf(folder) if folder
  end

  def cli_tap_path : String
    File.join(remote_base, "amberframework/homebrew-amber_cli")
  end

  def compiler_tap_path : String
    File.join(remote_base, "crimson-knight/homebrew-agent-crystal")
  end

  def commit_compiler(version : String) : String
    File.write(File.join(compiler_tap_path, "Formula/agent-crystal.rb"), %(class AgentCrystal < Formula\n  version "#{version}"\n  bottle do\n  end\nend\n))
    commit(compiler_tap_path, version)
  end

  def commit_cli(version : String, compiler_commit : String = "c" * 40, has_bottles : Bool = true, build_commit : String? = nil) : String
    bottle = has_bottles ? "  bottle do\n  end\n" : ""
    install = build_commit ? %(  def install\n    ENV["AMBER_CLI_BUILD_COMMIT"] = "#{build_commit}"\n  end\n) : ""
    File.write(File.join(cli_tap_path, "Formula/amber_cli.rb"), %(class AmberCli < Formula\n  url "https://example.com/v#{version}/amber_cli-source-#{version}.tar.gz"\n#{bottle}#{install}end\n))
    workflow_path = File.join(cli_tap_path, HomebrewTapPinAudit::COMPILER_COMMIT_PATH)
    Dir.mkdir_p(File.dirname(workflow_path))
    File.write(workflow_path, "env:\n  COMPILER_TAP_COMMIT: #{compiler_commit}\n")
    commit(cli_tap_path, version)
  end

  def write_page(text : String, cli_commit : String, compiler_commit : String? = nil) : Nil
    page = "#{text}\ntap_path=\"$(brew --repo amberframework/amber_cli)\"\ngit -C \"$tap_path\" checkout --detach #{cli_commit}\n"
    if compiler_commit
      page += "tap_path=\"$(brew --repo crimson-knight/agent-crystal)\"\ngit -C \"$tap_path\" checkout --detach #{compiler_commit}\n"
    end
    File.write(page_path, page)
  end

  def page_path : String
    File.join(site_path, HomebrewTapPinAudit::INSTALL_PAGE_PATH)
  end

  def audit : HomebrewTapPinAudit::Report
    HomebrewTapPinAudit.audit(site_path, remote_base)
  end

  private def commit(tap_path : String, message : String) : String
    run_git(tap_path, "add", ".")
    run_git(tap_path, "commit", "--quiet", "--allow-empty", "-m", message)
    run_git(tap_path, "rev-parse", "HEAD")
  end
end

describe HomebrewTapPinAudit do
  it "passes a pin at the version the tap delivers and reports it once the tap moves on" do
    TapFixture.open do |fixture|
      commit = fixture.commit_cli("2.0.9")
      fixture.write_page("Amber CLI 2.0.9.", commit)
      fixture.commit_cli("2.0.9")
      report = fixture.audit
      report.list_of_comparisons.size.should eq(1)
      report.list_of_stale_pins.should be_empty
      report.list_of_problems.should be_empty

      fixture.commit_cli("2.0.10")
      report = fixture.audit
      report.list_of_problems.should be_empty
      report.list_of_stale_pins.should eq([
        "#{HomebrewTapPinAudit::INSTALL_PAGE_PATH}:3: amberframework/amber_cli #{commit[0, 12]} installs amber_cli 2.0.9; Homebrew delivers 2.0.10",
      ])
    end
  end

  it "reports a prerelease pin once the final version is out" do
    TapFixture.open do |fixture|
      commit = fixture.commit_compiler("1.0.0-beta.9")
      fixture.write_page("Amber CLI 2.0.9 and compiler 1.0.0-beta.9.", fixture.commit_cli("2.0.9", commit), commit)
      fixture.audit.list_of_stale_pins.should be_empty

      fixture.commit_cli("2.0.9", fixture.commit_compiler("1.0.0"))
      fixture.audit.list_of_stale_pins.first.should contain("installs agent-crystal 1.0.0-beta.9; Homebrew delivers 1.0.0")
    end
  end

  it "judges the compiler pin by the commit the CLI tap names while the compiler tap is ahead" do
    TapFixture.open do |fixture|
      old_commit = fixture.commit_compiler("1.22.3-incremental-9")
      cli_commit = fixture.commit_cli("2.0.9", old_commit)
      new_commit = fixture.commit_compiler("1.22.3-incremental-10")
      text = "Amber CLI 2.0.9, compilers 1.22.3-incremental-9 and 1.22.3-incremental-10."

      fixture.write_page(text, cli_commit, old_commit)
      fixture.audit.list_of_stale_pins.should be_empty
      fixture.write_page(text, cli_commit, new_commit)
      fixture.audit.list_of_stale_pins.first.should contain("installs agent-crystal 1.22.3-incremental-10; Homebrew delivers 1.22.3-incremental-9")

      fixture.commit_cli("2.0.9", new_commit)
      fixture.audit.list_of_stale_pins.should be_empty
    end
  end

  it "waits for a new version's bottles and refuses a pin without them" do
    TapFixture.open do |fixture|
      old_commit = fixture.commit_cli("2.0.9")
      bump_commit = fixture.commit_cli("2.0.10", has_bottles: false)
      fixture.write_page("Amber CLI 2.0.9.", old_commit)
      fixture.audit.list_of_stale_pins.should be_empty

      fixture.write_page("Amber CLI 2.0.10.", bump_commit)
      fixture.audit.list_of_problems.first.should contain("has no bottles")
    end
  end

  it "fails a page whose text names another version than its pin installs" do
    TapFixture.open do |fixture|
      fixture.write_page("Amber CLI 2.0.10.", fixture.commit_cli("2.0.1"))
      fixture.audit.list_of_problems.first.should contain("the page never names amber_cli 2.0.1,")
    end
  end

  it "fails a commit outside the tap's default branch" do
    TapFixture.open do |fixture|
      fixture.commit_cli("2.0.9")
      run_git(fixture.cli_tap_path, "checkout", "--quiet", "-b", "side")
      fixture.write_page("Amber CLI 2.0.10.", fixture.commit_cli("2.0.10"))
      run_git(fixture.cli_tap_path, "checkout", "--quiet", "-")
      fixture.audit.list_of_problems.first.should contain("is not in the history of amberframework/amber_cli's default branch")
    end
  end

  it "fails when the install page pins nothing or a checkout names no tap" do
    TapFixture.open do |fixture|
      fixture.commit_cli("2.0.9")
      File.write(fixture.page_path, "git -C \"$tap_path\" checkout --detach #{"a" * 40}\n")
      list_of_problems = fixture.audit.list_of_problems
      list_of_problems.size.should eq(2)
      list_of_problems.first.should contain("which tap this checkout pins")
      list_of_problems.last.should contain("found no pinned commit of amberframework/amber_cli")
    end
  end

  it "leaves a dated post's pin alone" do
    TapFixture.open do |fixture|
      old_commit = fixture.commit_cli("2.0.9")
      fixture.write_page("Amber CLI 2.0.10.", fixture.commit_cli("2.0.10"))
      post_path = File.join(fixture.site_path, "blog/2026/11/07/post.md")
      Dir.mkdir_p(File.dirname(post_path))
      File.write(post_path, File.read(fixture.page_path).gsub(/[0-9a-f]{40}/, old_commit))
      report = fixture.audit
      report.list_of_comparisons.map(&.pin.path).should eq([HomebrewTapPinAudit::INSTALL_PAGE_PATH])
      report.list_of_stale_pins.should be_empty
    end
  end

  it "holds a change to stale pins when it touches any page that pins a tap, or the check" do
    TapFixture.open do |fixture|
      fixture.write_page("Amber CLI 2.0.9.", fixture.commit_cli("2.0.9"))
      other_page_path = File.join(fixture.site_path, "docs/v2/cli/index.md")
      Dir.mkdir_p(File.dirname(other_page_path))
      File.write(other_page_path, File.read(fixture.page_path))
      File.write(File.join(fixture.site_path, "docs/v2/index.md"), "No pin here.\n")
      report = fixture.audit

      report.stale_pins_fail_a_change_to?([HomebrewTapPinAudit::INSTALL_PAGE_PATH]).should be_true
      report.stale_pins_fail_a_change_to?(["docs/v2/index.md", "docs/v2/cli/index.md"]).should be_true
      report.stale_pins_fail_a_change_to?(["scripts/homebrew_tap_pins/homebrew_tap_pin_audit.cr"]).should be_true
      report.stale_pins_fail_a_change_to?(["docs/v2/index.md", "blog/2026/11/07/post.md"]).should be_false
    end
  end

  it "reads a formula's own version line, not its resources'" do
    formula = %(  url "https://example.com/v1.22.3-incremental-10.tar.gz"\n  version "1.22.3-incremental-10"\n  resource "boot" do\n    version "1.20.0"\n)
    HomebrewTapPinAudit.formula_version(formula).should eq("1.22.3-incremental-10")
    expect_raises(HomebrewTapPinAudit::Error) { HomebrewTapPinAudit.formula_version("class Empty < Formula\n") }
  end
end

describe HomebrewTapPinBump do
  it "moves both pins and the versions, build commit and dates the page states, and keeps cites" do
    TapFixture.open do |fixture|
      old_compiler_commit = fixture.commit_compiler("1.22.3-incremental-10")
      old_cli_commit = fixture.commit_cli("2.0.25", old_compiler_commit, build_commit: "c79da832e4b0")
      text = "---\nwritten_for: {amber_cli: 2.0.25, crystal_alpha: 1.22.3-incremental-10}\nwritten_on: 2026-12-10\n" \
             "cites: [amber_cli:2.0.25]\n---\nReleased on December 10, 2026; verified on December 10, 2026 with Amber CLI v2.0.25 (commit c79da832e4b0),\n" \
             "compiler 1.22.3-incremental-10; 2.0.250, 2.0.25.1 and 1.22.3-incremental-100 are other versions."
      fixture.write_page(text, old_cli_commit, old_compiler_commit)
      new_compiler_commit = fixture.commit_compiler("1.22.3-incremental-11")
      new_cli_commit = fixture.commit_cli("2.0.27", new_compiler_commit, build_commit: "673306f9c9bf")

      result = HomebrewTapPinBump.bump(fixture.site_path, fixture.remote_base, Time.utc(2026, 12, 15))
      result.list_of_problems.should be_empty
      result.list_of_changes.size.should eq(6)
      page = File.read(fixture.page_path)
      page.should contain("written_for: {amber_cli: 2.0.27, crystal_alpha: 1.22.3-incremental-11}\nwritten_on: 2026-12-15\n")
      page.should contain("cites: [amber_cli:2.0.25]\n")
      page.should contain("Released on December 10, 2026; verified on December 15, 2026 with Amber CLI v2.0.27 (commit 673306f9c9bf),\n")
      page.should contain("compiler 1.22.3-incremental-11; 2.0.250, 2.0.25.1 and 1.22.3-incremental-100 are other versions.")
      page.should contain("checkout --detach #{new_cli_commit}\n")
      page.should contain("checkout --detach #{new_compiler_commit}\n")
      fixture.audit.list_of_stale_pins.should be_empty
    end
  end

  it "moves a verified-on sentence written in another case and across a line break" do
    TapFixture.open do |fixture|
      old_cli_commit = fixture.commit_cli("2.0.25")
      text = "---\nwritten_on: 2026-12-05\n---\nAmber CLI 2.0.25 was Verified\non  december 05,\n2026 on macOS."
      fixture.write_page(text, old_cli_commit)
      fixture.commit_cli("2.0.27")

      result = HomebrewTapPinBump.bump(fixture.site_path, fixture.remote_base, Time.utc(2026, 12, 15))
      result.list_of_problems.should be_empty
      result.list_of_changes.should contain("#{HomebrewTapPinAudit::INSTALL_PAGE_PATH}: written_on 2026-12-05 -> 2026-12-15")
      page = File.read(fixture.page_path)
      page.should contain("written_on: 2026-12-15\n")
      page.should contain("Amber CLI 2.0.27 was Verified\non  December 15, 2026 on macOS.")
    end
  end

  it "stops and moves nothing when the page has no verified-on sentence for its written_on date" do
    {
      "no sentence"  => "Amber CLI 2.0.25 works.",
      "another date" => "Amber CLI 2.0.25 was verified on December 4, 2026.",
      "one day off"  => "Amber CLI 2.0.25 was verified on December 15, 2026.",
    }.each do |label, sentence|
      TapFixture.open do |fixture|
        fixture.write_page("---\nwritten_on: 2026-12-05\n---\n#{sentence}", fixture.commit_cli("2.0.25"))
        fixture.commit_cli("2.0.27")
        before = File.read(fixture.page_path)

        result = HomebrewTapPinBump.bump(fixture.site_path, fixture.remote_base, Time.utc(2026, 12, 16))
        result.list_of_problems.should eq([
          "#{HomebrewTapPinAudit::INSTALL_PAGE_PATH}: written_on would move 2026-12-05 -> 2026-12-16, " \
          "but the page has no \"verified on December 5, 2026\" sentence to move with it; " \
          "write that sentence (or fix its date) and run the bump again",
        ]), label
        result.list_of_changes.should be_empty, label
        File.read(fixture.page_path).should eq(before), label
      end
    end
  end

  it "matches a verified-on date only as the whole date" do
    pattern = HomebrewTapPinBump.verified_on_pattern(Time.utc(2026, 12, 5))
    {
      "verified on December 5, 2026"   => true,
      "VERIFIED ON DECEMBER 05, 2026"  => true,
      "verified\non\tDecember 5,2026"  => true,
      "verified on December 15, 2026"  => false,
      "verified on December 5, 20261"  => false,
      "unverified on December 5, 2026" => false,
      "verified on November 5, 2026"   => false,
      "verified at December 5, 2026"   => false,
    }.each do |text, expected|
      pattern.matches?(text).should eq(expected), text
    end
  end

  it "leaves a current page as it is" do
    TapFixture.open do |fixture|
      fixture.write_page("Amber CLI 2.0.9.", fixture.commit_cli("2.0.9"))
      before = File.read(fixture.page_path)
      HomebrewTapPinBump.bump(fixture.site_path, fixture.remote_base).list_of_changes.should be_empty
      File.read(fixture.page_path).should eq(before)
    end
  end

  it "moves nothing when a page has a mistake" do
    TapFixture.open do |fixture|
      fixture.write_page("Amber CLI 2.0.10.", fixture.commit_cli("2.0.1"))
      fixture.commit_cli("2.0.11")
      before = File.read(fixture.page_path)
      result = HomebrewTapPinBump.bump(fixture.site_path, fixture.remote_base)
      result.list_of_problems.first.should contain("the page never names amber_cli 2.0.1,")
      result.list_of_changes.should be_empty
      File.read(fixture.page_path).should eq(before)
    end
  end

  it "replaces a version only where it stands whole" do
    {
      "2.0.9"         => "2.0.10",
      "v2.0.9."       => "v2.0.10.",
      "(2.0.9,2.0.9)" => "(2.0.10,2.0.10)",
      "2.0.90"        => "2.0.90",
      "12.0.9"        => "12.0.9",
      "2.0.9.1"       => "2.0.9.1",
      "1.2.0.9"       => "1.2.0.9",
      "a2.0.9"        => "a2.0.9",
      "2.0.9b"        => "2.0.9b",
      "vv2.0.9"       => "vv2.0.9",
    }.each do |line, expected|
      HomebrewTapPinBump.replace_whole(line, "2.0.9", "2.0.10").should eq(expected)
    end
  end
end
