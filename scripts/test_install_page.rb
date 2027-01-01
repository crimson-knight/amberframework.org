require_relative "check_install_page"

def refuses(message)
  yield
  abort "Missing refusal: #{message}"
rescue RuntimeError => error
  raise unless error.message == message
end

path = InstallPage::PAGE
block = "```bash\n#{InstallPage::INSTALL.join("\n")}\n```\n"
page = block + "\n```bash\n#{InstallPage::RECOVERY.join("\n")}\n```\n"
InstallPage.check_page(path, page)
InstallPage.check_page("docs/v2/index.md", block)
refuses("blog/post.md: expected both taps, formula trust and the released CLI install in order") do
  InstallPage.check_page("blog/post.md", "brew install shards-alpha")
end
InstallPage.check_page("docs/v2/index.md", "commit: #{'a' * 40}")
["", page.sub("brew trust", "brew skip"), page.sub("amber_cli/minecart ", ""),
 page.sub("brew install", "brew install --HEAD"), page + block].each do |invalid|
  refuses("#{path}: expected both taps, formula trust and the released CLI install in order") do
    InstallPage.check_page(path, invalid)
  end
end
refuses("#{path}: unexpected install commands") do
  InstallPage.check_page(path, page.sub("```\n", "brew update\n```\n"))
end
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

files = {
  "owner/a.tool-x/v1_0/docs/notes.md" => "# Tool\n\n##  Pinned versions: `a_b`, c-d  \nPlain text\n",
  "owner/a.tool-x/v1_0/shard.yml" => "name: tool\n"
}
read = ->(file) { files[file] or raise "404" }
project = "https://github.com/owner/a.tool-x"
notes = "#{project}/blob/v1_0/docs/notes.md"
release = "#{project}/releases/tag/v1_0"
heading = "#{notes}#pinned-versions-a_b-c-d"
InstallPage.check_links("guide", "[a](#{notes}), [b](#{heading}), [c](#{release}). #{notes}\n#{heading}\n", read)
InstallPage.check_links("guide", "#{project}/issues #{project}/releases https://githubxcom/owner/a.tool-x/blob/v1/none https://github.community/owner/a.tool-x/blob/v1/none", read)
[notes, release].each do |link|
  %w[owner tool v1_0].each do |part|
    wrong = link.sub(part, "x#{part}")
    refuses("guide: cannot open #{wrong}") { InstallPage.check_links("guide", "[a](#{notes}) [b](#{wrong})", read) }
  end
end
["#{notes}x", "#{notes}x#tool"].each do |wrong|
  refuses("guide: cannot open #{wrong}") { InstallPage.check_links("guide", "[a](#{wrong})", read) }
end
["#{notes}#pinned-versions", "#{heading}x", "#{notes}#plain-text", "#{notes}#tool#tool", "#{notes}#"].each do |wrong|
  refuses("guide: no such heading: #{wrong}") { InstallPage.check_links("guide", "[a](#{wrong})", read) }
end

range = ">= 1.22.0, < 2.0"
raise unless InstallPage.crystal_range("name: x\n  crystal: \"1\"\ncrystal_docs: \"2\"\ncrystal: \"#{range}\"\n<% if x -%>\n") == range
InstallPage.check_crystal("guide", "Crystal `#{range}`, Crystal Alpha `1.22.3` and Crystal ``", range)
[">= 1.22.1, < 2.0", ">= 1.22.0, < 3.0", "1.x_0", "1"].each do |wrong|
  refuses("guide: expected Crystal #{range}") { InstallPage.check_crystal("guide", "Crystal `#{range}`\nCrystal `#{wrong}`", range) }
end
puts "Install, recovery, formula, version, checksum, starter pin, link and Crystal tests passed"
