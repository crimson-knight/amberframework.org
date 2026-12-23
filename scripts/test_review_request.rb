require_relative "review_request"

denied = "pull request create failed: GraphQL: GitHub Actions is not permitted to create or approve pull requests (createPullRequest)"
link = "https://github.com/example/site/compare/master...automation/release-snapshot?expand=1"
notice = [0, "::notice::Actions cannot open this pull request. Open it within 24 hours of branch creation: #{link}"]
failure = [1, "::error::Review branch has waited at least 24 hours. Open its pull request: #{link}"]
[0, 86_399, 86_400, 86_401].each do |age|
  expected = age < 86_400 ? notice : failure
  actual = ReviewRequest.result(denied, 100, 100 + age, link)
  raise "At #{age}: #{actual.inspect}" unless expected == actual
end
raise unless ReviewRequest.result("offline", 100, 100, link) == [1, "::error::Pull request creation failed: offline. Review #{link}"]
puts "Review permission denial passes through 86399 seconds and fails from 86400 seconds"
