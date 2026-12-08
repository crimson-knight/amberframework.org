require "file_utils"
require "../spec_helper"
require "../../scripts/homebrew_tap_pins/homebrew_tap_pin_audit"

def run_git(folder : String, *arguments : String) : String
  output = IO::Memory.new
  list_of_arguments = ["-c", "user.name=Spec", "-c", "user.email=spec@example.com", "-c", "commit.gpgsign=false"] + arguments.to_a
  Process.run("git", list_of_arguments, chdir: folder, output: output, error: STDERR).success?.should be_true
  output.to_s.strip
end

def commit_formula(tap_path : String, version : String) : String
  Dir.mkdir_p(File.join(tap_path, "Formula"))
  File.write(File.join(tap_path, "Formula/amber_cli.rb"), %(class AmberCli < Formula\n  url "https://example.com/v#{version}/amber_cli-source-#{version}.tar.gz"\nend\n))
  run_git(tap_path, "add", ".")
  run_git(tap_path, "commit", "--quiet", "-m", "amber_cli #{version}")
  run_git(tap_path, "rev-parse", "HEAD")
end

def install_page(commit : String, version : String) : String
  "Verified with Amber CLI #{version}.\n\n" \
  "tap_path=\"$(brew --repo amberframework/amber_cli)\"\ngit -C \"$tap_path\" checkout --detach #{commit}\n"
end

# A site folder and a real tap repository, both removed afterwards.
def with_site_and_tap(& : String, String, String ->) : Nil
  folder = File.join(Dir.tempdir, "tap-pins-#{Random::Secure.hex(6)}")
  tap_path = File.join(folder, "remotes/amberframework/homebrew-amber_cli")
  site_path = File.join(folder, "site")
  Dir.mkdir_p(tap_path)
  Dir.mkdir_p(File.join(site_path, "docs/v2/getting-started"))
  run_git(tap_path, "init", "--quiet")
  yield site_path, tap_path, File.join(folder, "remotes")
ensure
  FileUtils.rm_rf(folder) if folder
end

describe HomebrewTapPinAudit do
  it "passes a pin at the version the head delivers and fails it once the tap moves on" do
    with_site_and_tap do |site_path, tap_path, remote_base|
      commit = commit_formula(tap_path, "2.0.9")
      File.write(File.join(site_path, HomebrewTapPinAudit::INSTALL_PAGE_PATH), install_page(commit, "2.0.9"))
      HomebrewTapPinAudit.audit(site_path, remote_base).list_of_problems.should be_empty

      commit_formula(tap_path, "2.0.10")
      HomebrewTapPinAudit.audit(site_path, remote_base).list_of_problems.should eq([
        "#{HomebrewTapPinAudit::INSTALL_PAGE_PATH}:4: amberframework/amber_cli #{commit[0, 12]} installs amber_cli 2.0.9; the tap's head delivers 2.0.10",
      ])
    end
  end

  it "passes an older commit that installs the same version" do
    with_site_and_tap do |site_path, tap_path, remote_base|
      commit = commit_formula(tap_path, "2.0.9")
      run_git(tap_path, "commit", "--quiet", "--allow-empty", "-m", "docs")
      File.write(File.join(site_path, HomebrewTapPinAudit::INSTALL_PAGE_PATH), install_page(commit, "2.0.9"))
      HomebrewTapPinAudit.audit(site_path, remote_base).list_of_problems.should be_empty
    end
  end

  it "fails a page whose text names another version than its pin installs" do
    with_site_and_tap do |site_path, tap_path, remote_base|
      commit = commit_formula(tap_path, "2.0.1")
      File.write(File.join(site_path, HomebrewTapPinAudit::INSTALL_PAGE_PATH), install_page(commit, "2.0.10"))
      problem = HomebrewTapPinAudit.audit(site_path, remote_base).list_of_problems.first
      problem.should contain("the page never names amber_cli 2.0.1")
    end
  end

  it "fails a commit outside the tap's default branch" do
    with_site_and_tap do |site_path, tap_path, remote_base|
      commit_formula(tap_path, "2.0.9")
      run_git(tap_path, "checkout", "--quiet", "-b", "side")
      commit = commit_formula(tap_path, "2.0.10")
      run_git(tap_path, "checkout", "--quiet", "-")
      File.write(File.join(site_path, HomebrewTapPinAudit::INSTALL_PAGE_PATH), install_page(commit, "2.0.10"))
      problem = HomebrewTapPinAudit.audit(site_path, remote_base).list_of_problems.first
      problem.should contain("is not in the history of amberframework/amber_cli's default branch")
    end
  end

  it "fails when the install page pins nothing or a checkout names no tap" do
    with_site_and_tap do |site_path, _, remote_base|
      page_path = File.join(site_path, HomebrewTapPinAudit::INSTALL_PAGE_PATH)
      File.write(page_path, "git -C \"$tap_path\" checkout --detach #{"a" * 40}\n")
      list_of_problems = HomebrewTapPinAudit.audit(site_path, remote_base).list_of_problems
      list_of_problems.size.should eq(2)
      list_of_problems.first.should contain("which tap this checkout pins")
      list_of_problems.last.should contain("found no pinned commit of amberframework/amber_cli")
    end
  end

  it "reads a formula's own version line, not its resources'" do
    formula = %(  url "https://example.com/v1.22.3-incremental-10.tar.gz"\n  version "1.22.3-incremental-10"\n  resource "boot" do\n    version "1.20.0"\n)
    HomebrewTapPinAudit.formula_version(formula).should eq("1.22.3-incremental-10")
    expect_raises(HomebrewTapPinAudit::Error) { HomebrewTapPinAudit.formula_version("class Empty < Formula\n") }
  end

  it "orders versions by number" do
    HomebrewTapPinAudit.older?("2.0.9", "2.0.21").should be_true
    HomebrewTapPinAudit.older?("1.22.3-incremental-9", "1.22.3-incremental-10").should be_true
    HomebrewTapPinAudit.older?("2025.11.25.10", "2025.11.25.9").should be_false
    HomebrewTapPinAudit.older?("2.0.21", "2.0.21").should be_false
  end
end
