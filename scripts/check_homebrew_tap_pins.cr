# Fails when a living page pins a Homebrew tap commit that installs another
# version than Homebrew delivers today. See CONTRIBUTING.md ("Pinned Homebrew
# tap commits"). It needs git and the network.
#
#   crystal-alpha run scripts/check_homebrew_tap_pins.cr
#   crystal-alpha run scripts/check_homebrew_tap_pins.cr -- --allow-stale
#
# `--allow-stale` reports a stale pin and passes; a mistake in a page still
# fails. CI uses it for pull requests that leave the install page alone.
require "./homebrew_tap_pins/homebrew_tap_pin_audit"

report = HomebrewTapPinAudit.audit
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
elsif report.list_of_problems.empty? && ARGV.includes?("--allow-stale")
  STDOUT.puts "\nHomebrew tap pins check passed with stale pins: this change does not touch the install page."
else
  STDERR.puts "\nHomebrew tap pins check failed. The fix is in CONTRIBUTING.md (\"Pinned Homebrew tap commits\")."
  exit 1
end
