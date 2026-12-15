# Moves every stale Homebrew tap pin on the living pages to the commit the pin
# rule names, with the versions, build commits and date the page states. See
# CONTRIBUTING.md ("Pinned Homebrew tap commits"). It needs git and the network.
#
#   crystal-alpha run scripts/bump_homebrew_tap_pins.cr
#
# Prints each change, or nothing to do. A mistake in a page stops it with exit 1.
require "./homebrew_tap_pins/homebrew_tap_pin_bump"

result = HomebrewTapPinBump.bump

unless result.list_of_problems.empty?
  STDERR.puts "Homebrew tap pins were not moved:"
  result.list_of_problems.each { |problem| STDERR.puts "  #{problem}" }
  exit 1
end

if result.list_of_changes.empty?
  STDOUT.puts "Every Homebrew tap pin is current; nothing to move."
else
  result.list_of_changes.each { |change| STDOUT.puts change }
end
