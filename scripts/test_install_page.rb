require_relative "check_install_page"

def refuses(message)
  yield
  abort "Missing refusal: #{message}"
rescue RuntimeError => error
  raise unless error.message == message
end

first = InstallPage::FIRST_APP
guide = File.read(first)
InstallPage.check_page(first, guide)
block = "```bash\n#{InstallPage::INSTALL.join("\n")}\n```\n"
InstallPage.check_page("docs/v2/index.md", block)
refuses("blog/post.md: expected both taps, formula trust and the released CLI install in order") do
  InstallPage.check_page("blog/post.md", "brew install shards-alpha")
end
InstallPage.check_page("docs/v2/index.md", "commit: #{'a' * 40}")
["", guide.sub("brew trust", "brew skip"), guide.sub("amber_cli/minecart ", ""),
 guide.sub("brew install", "brew install --HEAD"), guide + block].each do |invalid|
  refuses("#{first}: expected both taps, formula trust and the released CLI install in order") do
    InstallPage.check_page(first, invalid)
  end
end
refuses("#{first}: unexpected install commands") do
  InstallPage.check_page(first, guide.sub("```\n", "brew update\n```\n"))
end
InstallPage::FIRST_STEPS.drop(1).flatten.each do |command|
  refuses("#{first}: expected the first app commands in order") do
    InstallPage.check_page(first, guide.sub(command, "changed"))
  end
end

path = InstallPage::PAGE
page = File.read(path)
InstallPage.check_page(path, page)
refuses("#{path}: keep installation steps on Getting Started") { InstallPage.check_page(path, page + block) }
InstallPage::RECOVERY.each do |line|
  refuses("#{path}: restore both taps to main before upgrading") { InstallPage.check_page(path, page.sub(line, "")) }
end
['git -C "$tap" checkout --detach abcdef0', "git switch --detach #{'A' * 40}",
 "https://github.com/owner/homebrew-tool/commit/#{'1' * 40}"].each do |pin|
  refuses("README.md:2: fixed tap commit") { InstallPage.check_page("README.md", "Intro\n#{pin}") }
end
["brew trust --tap example/tool", "brew pin amber_cli", "HOMEBREW_NO_AUTO_UPDATE=1 brew install tool"].each do |old|
  refuses("README.md:1: use released formulas") { InstallPage.check_page("README.md", old) }
end

archive = '  url "https://example.org/amber_cli-source-2.0.30.tar.gz"'
raise unless InstallPage.formula_version(archive) == "2.0.30"
compiler = '  url "https://example.org/v1.22.3-incremental-11.tar.gz"'
raise unless InstallPage.formula_version(compiler + "\n  version \"1.22.3-incremental-11\"") == "1.22.3-incremental-11"
["", "  resource \"tool\" do\n  #{archive}", archive + "\n  version \"2.0.31\""].each do |source|
  refuses("Cannot identify formula release") { InstallPage.formula_version(source) }
end

versions = {"amber_cli" => "2.0.30"}
text = "written_for: {amber_cli: 2.0.30}\nAmber CLI {{release:amber_cli}}"
InstallPage.check_versions(text, versions)
[text.sub("30", "300"), text.sub("release:", "other:")].each do |invalid|
  refuses("#{path}: expected amber_cli 2.0.30 and its release token") { InstallPage.check_versions(invalid, versions) }
end
%w[2.0.29 2.0.300 2.0.30.1 2025.11.25.12 1.22.3-incremental-10].each do |old|
  refuses("#{path}: unexpected tool version #{old}") { InstallPage.check_versions("#{text}\n# v#{old}.", versions) }
end
%w[2.0.30 2.0.30_1].each { |v| InstallPage.check_installed("amber_cli", "2.0.30", "amber_cli #{v}") }
refuses("Expected amber_cli 2.0.30, got amber_cli 2.0.300") do
  InstallPage.check_installed("amber_cli", "2.0.30", "amber_cli 2.0.300")
end

pins = {}
example = ""
%w[amber grant asset_pipeline mica beryl mysql].each_with_index do |key, i|
  commit = i.to_s * 40
  pins[key] = {"version" => "1.0.#{i}", "commit" => commit}
  example << if i < 3
    "  #{key}:\n    github: example/#{key}\n    commit: #{commit} # v1.0.#{i}\n"
  else
    "| #{key} | `1.0.#{i}` | `#{commit}` |\n"
  end
end
checksum = pins["amber"]["checksum"] = "sha256-v2:#{'a' * 64}"
example << "grep -A3 '^  amber:' shard.lock   # checksum: #{checksum}\n"
InstallPage.check_starter(example, pins)
pins.each do |key, pin|
  refuses("#{path}: expected #{key} #{pin['version']} at #{pin['commit']}") do
    InstallPage.check_starter(example.sub(pin["commit"], pin["commit"].chop), pins)
  end
end
refuses("#{path}: expected Amber checksum #{checksum}") { InstallPage.check_starter(example.sub(checksum, checksum.chop), pins) }
guide = "written_for: {amber_cli: 2.0.30, amber: 1.0.0, grant: 1.0.1, asset_pipeline: 1.0.2}\n#{example}"
InstallPage.check_guide("guide", guide, "2.0.30", pins)
refuses("guide: expected amber_cli 2.0.31") { InstallPage.check_guide("guide", guide, "2.0.31", pins) }
refuses("guide: expected grant 1.0.1") do
  InstallPage.check_guide("guide", guide.sub("1.0.1", "1.0.10"), "2.0.30", pins)
end
refuses("guide: expected asset_pipeline commit: #{'2' * 40} # v1.0.2") do
  InstallPage.check_guide("guide", guide.sub("# v1.0.2", "# v1.0.3"), "2.0.30", pins)
end

# A missing later block must fail even if an earlier block ran the same command.
[["git add -- .", ""], ["amber database migrate\nAMBER_ENV", "AMBER_ENV"],
 ["crystal-alpha spec\namber watch", "amber watch"], ["## 4.", "## 5."], ["## 2.", "## 3."]].each do |line, replacement|
  refuses("#{first}: expected the first app commands in order") do
    InstallPage.check_page(first, File.read(first).sub(line, replacement))
  end
end
["amber-lsp context", "amber-lsp lookup 'String#split'", "minecart --version"].each do |command|
  refuses("#{path}: expected the installed tool checks in order") do
    InstallPage.check_page(path, page.sub(command, ""))
  end
end

# Exercise the same readiness check as the guide runner with a second app on
# the port. Both applications answer HTTP 200, but only one has the Pet form.
runner = File.read("scripts/install_page/run_install_page_steps.sh")
watch = runner[/^stop_watch\(\).*?^export -f start_watch stop_watch$/m] or raise "Missing watcher"
[["/", "Your new idea", true], ["/pets/new", '<form action="/pets" method="POST">', true],
 ["/", "other app", false], ["/pets/new", "Your new idea", false]].each do |route, body, ready|
  script = watch + "\n" + <<~'BASH'
    export server_log="$(mktemp)"
    curl() {
      while [ "$1" != --output ]; do shift; done
      printf '%s' "$response" > "$2"
      printf 200
    }
    response=$2
    trap 'stop_watch; rm -f "$server_log" "$server_log.html"' EXIT
    start_watch "$1" sleep 10
  BASH
  output, status = Open3.capture2e("bash", "-c", script, "watch", route, body)
  raise "Wrong refusal: #{output}" unless ready || output.include?("Unexpected page at #{route}")
  raise "Unexpected readiness for #{route}: #{output}" unless status.success? == ready && output.include?("GET #{route} answered 200")
end

puts "Install, first app, recovery, formula, version, checksum and starter pin tests passed"
