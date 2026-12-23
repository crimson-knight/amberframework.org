# Execute the workflow's publication step against a local bare repository.
require "yaml"
require "fileutils"
require "tmpdir"
require "open3"
require "json"

def git(*args)
  output, status = Open3.capture2e("git", *args)
  raise output unless status.success?
  output.strip
end

def snapshot(digest)
  tracker = "public/release-tracker"
  bundle = "bundles/#{digest}"
  FileUtils.mkdir_p("#{tracker}/#{bundle}")
  %w[snapshot.json snapshot.js index.html manifest.json].each { |file| File.write("#{tracker}/#{bundle}/#{file}", digest) }
  File.write("#{tracker}/health.json", JSON.generate(content_sha256: digest))
  FileUtils.rm_f("#{tracker}/current")
  File.symlink(bundle, "#{tracker}/current")
  File.write("config/github_releases.json", digest)
end

def exercise_publication(step, dir)
  branch = step.fetch("env").fetch("REVIEW_BRANCH")
  git("init", "--bare", "#{dir}/origin.git")
  git("init", "-b", "master", "#{dir}/work")
  FileUtils.mkdir_p("#{dir}/work/scripts")
  FileUtils.cp("scripts/review_request.rb", "#{dir}/work/scripts")
  Dir.chdir("#{dir}/work") do
    Dir.mkdir("config")
    git("remote", "add", "origin", "#{dir}/origin.git")
    git("config", "user.name", "AgentC")
    git("config", "user.email", "agent_c@agentc.consulting")
    FileUtils.mkdir_p("docs/v2")
    File.write("docs/v2/index.md", "old")
    File.write("scripts/version_declarations.yml", "original")
    snapshot("base")
    git("add", "docs", "scripts", "config", "public")
    git("commit", "-m", "Base")
    git("push", "origin", "master")
    base = git("rev-parse", "HEAD")
    File.write("gh", <<~'FAKE')
      #!/usr/bin/env ruby
      File.open("calls", "a") { |file| file.puts ARGV.first(2).join(" ") }
      case ARGV.first(2)
      when ["workflow", "run"] then abort unless ARGV.last == ENV.fetch("REVIEW_BRANCH")
      when ["pr", "list"] then puts "open" if ENV["PR"] == "open"
      when ["pr", "create"]
        abort "GitHub Actions is not permitted to create or approve pull requests" unless ENV["PR"] == "allowed"
        puts "created"
      else abort "Unexpected command"
      end
    FAKE
    File.chmod(0755, "gh")
    run = lambda do |digest, pr, expected, calls, guide = "old"|
      git("switch", "--detach", base)
      snapshot(digest)
      File.write("docs/v2/index.md", guide)
      File.write("calls", "")
      env = {"PATH" => "#{Dir.pwd}:#{ENV.fetch('PATH')}", "PR" => pr, "REVIEW_BRANCH" => branch,
             "GITHUB_REPOSITORY" => "example/site", "GITHUB_RUN_ID" => "1",
             "GITHUB_STEP_SUMMARY" => "summary", "GITHUB_SERVER_URL" => "https://github.com"}
      output, status = Open3.capture2e(env, "bash", "-eo", "pipefail", "-c", step.fetch("run"))
      raise output unless status.exitstatus == expected && File.readlines("calls", chomp: true) == calls
      raise output if pr == "denied" && !output.include?(expected.zero? ? "::notice::" : "::error::")
      raise "master changed" unless git("ls-remote", "origin", "refs/heads/master").split.first == base
    end
    run.call("base", "none", 0, [])
    raise "Empty review" unless git("ls-remote", "--heads", "origin").lines.size == 1
    run.call("first", "denied", 0, ["workflow run", "pr list", "pr create"])
    raise "Unexpected review parent" unless git("rev-parse", "HEAD^") == base
    # Make the pending branch more than one day old and replace its content.
    age_review = lambda do
      git("commit", "--amend", "--no-edit", "--date=2020-01-01T00:00:00Z")
      git("push", "--force-with-lease", "origin", "HEAD:refs/heads/#{branch}")
    end
    age_review.call
    run.call("second", "denied", 1, ["workflow run", "pr list", "pr create"])
    raise "Lost first publication date" unless git("show", "-s", "--format=%at") == "1577836800"
    run.call("second", "denied", 1, ["pr list", "pr create"])
    run.call("second", "open", 0, ["pr list"])
    run.call("second", "allowed", 0, ["pr list", "pr create"])
    run.call("base", "open", 0, ["workflow run", "pr list"], "refreshed")
    raise "Guide missing" unless git("show", "HEAD:docs/v2/index.md") == "refreshed"
    run.call("base", "open", 0, ["pr list"], "refreshed")
    publish = ["workflow run", "pr list", "pr create"]
    run.call("third", "denied", 1, publish)
    raise "Lost pending guide date" unless git("show", "-s", "--format=%at") == "1577836800"

    # Retain the completed review ref, then change an unrelated guide on master.
    git("switch", "master")
    git("merge", "--ff-only", "origin/#{branch}")
    File.write("docs/v2/other.md", "Independent edit")
    git("add", "docs/v2/other.md")
    git("commit", "-m", "Edit another guide")
    git("push", "origin", "master")
    base = git("rev-parse", "HEAD")
    started = Time.now.to_i
    run.call("fourth", "denied", 0, publish)
    raise "Inherited a completed review date" unless git("show", "-s", "--format=%at").to_i >= started

    # A different snapshot on master supersedes a review even without its commit.
    age_review.call
    git("switch", "master")
    snapshot("fifth")
    git("add", "config", "public")
    git("commit", "-m", "Publish a newer snapshot independently")
    git("push", "origin", "master")
    base = git("rev-parse", "HEAD")
    run.call("sixth", "denied", 0, publish)
    raise "Unexpected ref" unless git("ls-remote", "--heads", "origin").lines.size == 2

    # An edit beside the pending line of a guide leaves the review waiting.
    guide = ->(description, version) { "---\ndescription: #{description}\nwritten_for: #{version}\n---\nText\n" }
    on_master = lambda do |text, message|
      git("switch", "master")
      File.write("docs/v2/index.md", text)
      git("add", "docs/v2/index.md")
      git("commit", "-m", message)
      git("push", "origin", "master")
      base = git("rev-parse", "HEAD")
    end
    on_master.call(guide["First", "1"], "Add a described guide")
    run.call("fifth", "denied", 0, publish, guide["First", "2"])
    age_review.call
    on_master.call(guide["Second", "1"], "Edit the line beside the pending one")
    run.call("fifth", "denied", 1, publish, guide["Second", "2"])
    raise "Lost the waiting guide's date" unless git("show", "-s", "--format=%at") == "1577836800"

    # Once master holds the replaced line in another commit, the clock starts anew.
    on_master.call(guide["Second", "2"], "Take the guide change over by hand")
    started = Time.now.to_i
    run.call("fifth", "denied", 0, publish, guide["Second", "3"])
    raise "Inherited a finished guide review's date" unless git("show", "-s", "--format=%at").to_i >= started
  end
end
%w[sync-releases install-page].each do |schedule|
  workflow = YAML.safe_load(File.read(".github/workflows/#{schedule}.yml"))
  raise "Missing #{schedule} schedule" unless (workflow["on"] || workflow[true]).fetch("schedule").any?
  if schedule == "install-page"
    workflow = YAML.safe_load(File.read(workflow.fetch("jobs").fetch("refresh").fetch("uses")))
  end
  step = workflow.fetch("jobs").fetch("sync").fetch("steps").last
  Dir.mktmpdir { |dir| exercise_publication(step, dir) }
  puts "#{schedule}: local review publication, CI dispatch, pending and fresh deadlines and pull request reuse passed"
end
