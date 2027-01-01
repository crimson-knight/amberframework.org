require "file_utils"
require "../scripts/version_references/version_reference_audit"

# A docs page that declares Amber 2.0.0-beta.10 and Amber CLI 2.0.10 and cites
# 2.0.0-beta.6. Its text starts on line 6.
DOCS_PAGE_HEADER = "---\ntitle: Example\nwritten_for: {amber: 2.0.0-beta.10, amber_cli: 2.0.10}\ncites: [2.0.0-beta.6]\n---\n"

# Writes a small site tree under a temporary folder, yields the folder, and
# removes it afterwards.
def with_site(files : Hash(String, String), &)
  root = File.join(Dir.tempdir, "version-audit-#{Random::Secure.hex(6)}")
  files.each do |relative_path, text|
    full_path = File.join(root, relative_path)
    Dir.mkdir_p(File.dirname(full_path))
    File.write(full_path, text)
  end
  yield root
ensure
  FileUtils.rm_rf(root) if root
end

def audit_site(files : Hash(String, String)) : Array(VersionReferenceAudit::Finding)
  with_site(files) { |root| VersionReferenceAudit.audit(root, spec_release_index) }
end

# Where each finding is and what it says, without its fix.
def places_and_subjects(files : Hash(String, String)) : Array({String, Int32, String})
  audit_site(files).map { |finding| {finding.path, finding.line_number, finding.subject} }
end

# The line and text of each finding on one docs page.
def page_findings(page : String) : Array({Int32, String})
  audit_site({"docs/v2/example.md" => page}).map { |finding| {finding.line_number, finding.subject} }
end

def undeclared(literal : String) : String
  %(version literal "#{literal}")
end

def claims(word : String, literal : String = "2.0.10") : String
  %(declared version "#{literal}" is in a sentence that claims "#{word}" without saying when)
end

def opens_the_page(literal : String = "2.0.10") : String
  %(declared version "#{literal}" is in a sentence that opens the page without saying when)
end
