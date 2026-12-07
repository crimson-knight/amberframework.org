# Prints the current release of every tracked project as shell assignments,
# for the check_v2_* scripts:
#
#   eval "$(crystal-alpha run scripts/version_references/print_current_releases.cr)"
#   echo "$amber_version $amber_cli_tag"
#
# Values come from config/github_releases.json through CurrentReleases, the
# same resolver the site renders with.
require "../../src/services/current_releases"

index = CurrentReleases.current
CurrentReleases::TRACKED_PROJECTS.each_key do |key|
  current_release = index[key]?
  next unless current_release

  STDOUT.puts "#{key}_version=#{current_release.version}"
  STDOUT.puts "#{key}_tag=#{current_release.tag}"
end
