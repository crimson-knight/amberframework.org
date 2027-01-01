require "file_utils"
require "spec"

LAUNCH_SCRIPT = "scripts/check_v2_site_launch.sh"

# Runs the launch script's own line for this program in a copy of the site's
# pins and scripts. Returns its exit code, printed text and error text.
private def run_launch_line(program : String, & : String ->) : {Int32, String, String}
  list_of_lines = File.read_lines(LAUNCH_SCRIPT).select { |line| line.includes?(program) && !line.lstrip.starts_with?('#') }
  list_of_lines.size.should eq(1), "#{LAUNCH_SCRIPT} must run #{program} once"
  root = File.join(Dir.tempdir, "launch-check-#{Random::Secure.hex(6)}")
  Dir.mkdir_p(root)
  {"shard.yml", "shard.lock", "scripts"}.each { |path| FileUtils.cp_r(path, File.join(root, path)) }
  yield File.join(root, "shard.lock")
  output = IO::Memory.new
  error = IO::Memory.new
  status = Process.run("bash", ["-euo", "pipefail", "-c", list_of_lines.first], output: output, error: error, chdir: root)
  {status.exit_code, output.to_s, error.to_s}
ensure
  FileUtils.rm_rf(root) if root
end

describe LAUNCH_SCRIPT do
  it "stops at the first check that fails" do
    File.read_lines(LAUNCH_SCRIPT).first(2).should eq(["#!/usr/bin/env bash", "set -euo pipefail"])
  end

  it "accepts the site's framework pin, and prints why it refuses another one" do
    program = "scripts/check_site_framework_pin.cr"
    run_launch_line(program) { }.should eq({0, "", ""})
    answer = run_launch_line(program) do |lock|
      text = File.read(lock)
      changed = text.sub("amberframework/amber.git", "amberframework/amberr.git")
      changed.should_not eq(text)
      File.write(lock, changed)
    end
    answer.should eq({1, "", "The site requires a reviewed Amber commit and its matching lock.\n"})
  end
end
