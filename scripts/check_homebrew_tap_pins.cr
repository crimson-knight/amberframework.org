# Fails when a page pins a Homebrew tap commit that installs an older version
# than the tap's head delivers. See CONTRIBUTING.md ("Pinned Homebrew tap
# commits"). It needs git and the network.
#
#   crystal-alpha run scripts/check_homebrew_tap_pins.cr
require "./homebrew_tap_pins/homebrew_tap_pin_audit"

report = HomebrewTapPinAudit.audit
report.list_of_comparisons.each { |comparison| STDOUT.puts comparison }

if report.list_of_problems.empty?
  STDOUT.puts "Homebrew tap pins check passed: every pinned commit installs the newest version its tap delivers."
  exit 0
end

STDERR.puts "\nHomebrew tap pins check failed:"
report.list_of_problems.each { |problem| STDERR.puts "  #{problem}" }
STDERR.puts "\nMove the pin to the tap's head, run the page's steps on it and update the page's versions: CONTRIBUTING.md (\"Pinned Homebrew tap commits\")."
exit 1
