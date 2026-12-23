require "open3"

module ReviewRequest
  # Only the explicit Actions policy denial gets a grace period. API outages,
  # invalid branches and other unexpected failures need immediate attention.
  def self.result(error, opened_at, now, link)
    if error.match?(/GitHub Actions is not permitted to create or approve pull requests/i)
      if now - opened_at < 86_400
        return [0, "::notice::Actions cannot open this pull request. Open it within 24 hours of branch creation: #{link}"]
      end
      return [1, "::error::Review branch has waited at least 24 hours. Open its pull request: #{link}"]
    end
    [1, "::error::Pull request creation failed: #{error.split.join(' ')}. Review #{link}"]
  end

  def self.perform
    repo = ENV.fetch("GITHUB_REPOSITORY")
    branch = ENV.fetch("REVIEW_BRANCH")
    server = ENV.fetch("GITHUB_SERVER_URL")
    link = "#{server}/#{repo}/compare/master...#{branch}?expand=1"
    options = ["--repo", repo, "--head", branch, "--base", "master"]
    url, status = Open3.capture2("gh", "pr", "list", *options, "--state", "open", "--json", "url", "--jq", ".[0].url // empty")
    abort "Cannot list review requests" unless status.success?
    if url.strip.empty?
      body = "Review the published releases and generated starter pins. Run: #{server}/#{repo}/actions/runs/#{ENV.fetch('GITHUB_RUN_ID')}"
      url, error, status = Open3.capture3("gh", "pr", "create", *options, "--title", "docs: refresh ecosystem releases", "--body", body)
      unless status.success?
        code, message = result(error, Integer(ENV.fetch("REVIEW_STARTED")), Time.now.to_i, link)
        File.open(ENV.fetch("GITHUB_STEP_SUMMARY"), "a") { |file| file.puts message }
        puts message
        return code
      end
    end
    File.open(ENV.fetch("GITHUB_STEP_SUMMARY"), "a") { |file| file.puts "Review #{branch}: #{url.strip}" }
    0
  end
end

exit ReviewRequest.perform if $PROGRAM_NAME == __FILE__
