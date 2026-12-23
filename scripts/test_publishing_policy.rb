# Preserve the live repository's hourly review and CI dispatch while checking
# upstream #26's restrictions on who can publish and where changes can go.
require "yaml"

def verify_policy(workflow)
  events = workflow["on"] || workflow.fetch(true)
  raise "Unexpected publishing triggers" unless events == {
    "workflow_call" => nil, "workflow_dispatch" => nil, "repository_dispatch" => {"types" => ["ecosystem-release"]},
    "schedule" => [{"cron" => "17 * * * *"}]
  }
  raise "Use empty workflow permissions" unless workflow["permissions"] == {}
  raise "Unexpected job" unless workflow.fetch("jobs").keys == ["sync"]
  job = workflow["jobs"]["sync"]
  expected = {"actions" => "write", "contents" => "write", "pull-requests" => "write"}
  raise "Unexpected publishing access" unless job["permissions"] == expected
  steps = job.fetch("steps")
  actions = steps.filter_map { |step| step["uses"] }
  raise "Check checkout pin" unless actions.size == 1 && actions.first.match?(/\Aactions\/checkout@[0-9a-f]{40}\z/)
  raise "Build from master" unless steps.first.dig("with", "ref") == "master"
  commands = steps.filter_map { |step| step["run"] }.join("\n")
  images = commands.scan(/\bpython:[^\s]+/)
  unless images.size == 2 && images.uniq.size == 1 && images.first.match?(/\Apython:\d+\.\d+\.\d+-slim@sha256:[0-9a-f]{64}\z/)
    raise "Check publisher image pin"
  end
  raise "Unexpected review branch" unless steps.last.dig("env", "REVIEW_BRANCH") == "automation/release-snapshot"
  pushes = commands.lines.grep(/\bgit\s+push\b/).map(&:strip)
  raise "Push only the review branch" unless pushes == ['git push --force-with-lease="$ref:$previous" origin "HEAD:refs/heads/$REVIEW_BRANCH"']
  raise "Use the shared review deadline" unless commands.end_with?('REVIEW_STARTED="$started" ruby scripts/review_request.rb' + "\n")
  raise "Dispatch CI on the review branch" unless commands.include?('gh workflow run ci.yml --repo "$GITHUB_REPOSITORY" --ref "$REVIEW_BRANCH"')
end

source = File.read(".github/workflows/sync-releases.yml")
verify_policy(YAML.safe_load(source))
def refuse(source, pattern, replacement, message)
  verify_policy(YAML.safe_load(source.gsub(pattern, replacement)))
  abort "Accepted invalid publishing policy: #{replacement}"
rescue RuntimeError => error
  raise unless error.message == message
end

["v6", "a"*39, "a"*41, "g"*40].each do |pin|
  refuse(source, /checkout@\w+/, "checkout@#{pin}", "Check checkout pin")
end
refuse(source, /sha256:\w+/, "sha256:abc", "Check publisher image pin")
refuse(source, "contents: write", "issues: write", "Unexpected publishing access")
refuse(source, "permissions: {}", "permissions: write-all", "Use empty workflow permissions")
refuse(source, "HEAD:refs/heads/$REVIEW_BRANCH", "HEAD:master", "Push only the review branch")
refuse(source, "gh workflow run ci.yml", "echo ci.yml", "Dispatch CI on the review branch")
puts "Publishing permissions, pins, review destination and CI dispatch passed"
caller_job = YAML.safe_load(File.read(".github/workflows/install-page.yml")).fetch("jobs").fetch("refresh")
raise "Only scheduled install refreshes can publish" unless caller_job == {
  "if" => "github.event_name == 'schedule'",
  "uses" => "./.github/workflows/sync-releases.yml",
  "permissions" => {"actions" => "write", "contents" => "write", "pull-requests" => "write"}
}
