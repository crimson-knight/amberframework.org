# Fails when a V2 docs page, blog post, view or app code names a version of a
# tracked project that is neither a `{{release:KEY}}` token nor declared in the
# page's `written_for` / `cites`. See CONTRIBUTING.md ("Version references").
#
#   crystal-alpha run scripts/check_version_references.cr
#   crystal-alpha run scripts/check_version_references.cr -- --inventory [--root DIR]
#
# `--inventory` lists every tracked version literal, declared or not.
require "./version_references/version_reference_audit"

root_index = ARGV.index("--root")
root = root_index ? ARGV[root_index + 1]? || "." : "."

if ARGV.includes?("--inventory")
  list_of_literals = VersionReferenceAudit.inventory(root)
  list_of_literals.group_by(&.path).each do |path, list_of_file_literals|
    STDOUT.puts "#{list_of_file_literals.size.to_s.rjust(4)}  #{path}"
  end
  STDOUT.puts "#{list_of_literals.size} tracked version literals in #{list_of_literals.map(&.path).uniq.size} files"
  exit 0
end

list_of_findings = VersionReferenceAudit.audit(root)

if list_of_findings.empty?
  STDOUT.puts "Version references check passed: every published version comes from the release catalog or the page's written_for/cites declaration."
  exit 0
end

STDERR.puts "Version references check failed: #{list_of_findings.size} version reference(s) would go stale.\n\n"
list_of_findings.each { |finding| STDERR.puts finding; STDERR.puts }
STDERR.puts "The rule, token syntax and written_for format are in CONTRIBUTING.md (\"Version references\")."
exit 1
