# Fails when a living page pins a Homebrew tap commit that installs another
# version than Homebrew delivers today. See CONTRIBUTING.md ("Pinned Homebrew
# tap commits"). It needs git and the network.
#
#   crystal-alpha run scripts/check_homebrew_tap_pins.cr
#   crystal-alpha run scripts/check_homebrew_tap_pins.cr -- --changed-files LIST.txt
#
# `--changed-files` names a file that lists the paths a pull request changes,
# one a line. When none of them is a page that pins a tap or part of this
# check, a stale pin is reported and passes; a mistake in a page still fails.
require "./homebrew_tap_pins/homebrew_tap_pin_audit"

report = HomebrewTapPinAudit.audit
stale_pins_fail = true
if option_index = ARGV.index("--changed-files")
  list_path = ARGV[option_index + 1]? || abort("--changed-files needs the path of a list")
  stale_pins_fail = report.stale_pins_fail_a_change_to?(File.read_lines(list_path))
end

report.list_of_comparisons.each { |comparison| STDOUT.puts comparison }

unless report.list_of_stale_pins.empty?
  STDERR.puts "\nStale pins:"
  report.list_of_stale_pins.each { |stale_pin| STDERR.puts "  #{stale_pin}" }
end

unless report.list_of_problems.empty?
  STDERR.puts "\nProblems:"
  report.list_of_problems.each { |problem| STDERR.puts "  #{problem}" }
end

if report.list_of_problems.empty? && report.list_of_stale_pins.empty?
  STDOUT.puts "Homebrew tap pins check passed: every pinned commit installs the versions Homebrew delivers."
elsif report.list_of_problems.empty? && !stale_pins_fail
  STDOUT.puts "\nHomebrew tap pins check passed with stale pins: this change touches no page that pins a tap."
else
  STDERR.puts "\nHomebrew tap pins check failed. The fix is in CONTRIBUTING.md (\"Pinned Homebrew tap commits\")."
  exit 1
end
