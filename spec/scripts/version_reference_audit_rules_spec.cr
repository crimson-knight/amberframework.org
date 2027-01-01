require "../spec_helper"
require "../support_version_audit"

# The words and texts below are written by hand, so a wrong word in the audit
# fails here. Each walk puts every word of its list in every listed place.

NAMES_BY_PROJECT = {
  "amber_cli"      => ["amber cli", "amber_cli", "amber-cli", "cli"],
  "asset_pipeline" => ["asset pipeline", "asset_pipeline", "asset-pipeline"],
  "crystal_alpha"  => ["crystal alpha", "crystal_alpha", "crystal-alpha", "agent-crystal"],
  "minecart"       => ["minecart", "shards", "shards-alpha"],
  "micrate"        => ["micrate"],
  "grant"          => ["grant"],
  "gemma"          => ["gemma"],
}
UNTRACKED_NAMES = ["crystal", "crystal-pg", "crystal-mysql", "mica", "beryl", "mysql", "sqlite"]

CLAIM_WORDS   = ["latest", "current", "currently", "newest", "now", "today", "supported web path"]
HISTORY_WORDS = [
  "was", "were", "had", "has been", "have been", "at the time", "as of", "checked", "verified", "written for",
  "written against", "released in", "arrived in", "introduced in", "shipped in", "since", "until", "before", "then", "used",
]

LISTED_PROJECT_KEYS = "amber, amber_cli, grant, asset_pipeline, micrate, minecart, crystal_alpha, gemma"

def fix_for_a_declared_page(where : String, cited : String) : String
  "If it means the current release, write {{release:KEY}} (KEY: #{LISTED_PROJECT_KEYS}). " \
  "If it is historical, declare it in #{where}: under written_for (the release the text was written for) or as #{cited} under cites, and write the sentence as history. " \
  "If it is not a tracked project's version, add {file, phrase, reason} to scripts/version_literal_exceptions.yml."
end

def project_keys_in(text : String) : Array(String?)
  VersionReferenceAudit.literals_in(text).map(&.[:project_key])
end

# Asks for the sentence at every character of a paragraph written as its
# sentences, and returns the places with another answer.
def places_with_another_sentence(list_of_sentences : Array(String)) : Array(String)
  text = list_of_sentences.join
  prose = VersionReferenceAudit::ProseMap.new([text], first_body_line: 0)
  list_of_wrong_places = [] of String
  column = 0
  list_of_sentences.each_with_index do |sentence, sentence_index|
    expected = sentence_index == list_of_sentences.size - 1 ? "#{sentence} " : sentence
    sentence.size.times do
      found = prose.sentence_at(0, column)
      list_of_wrong_places << "#{text} at #{column}: #{found.inspect}" unless found == expected
      column += 1
    end
  end
  list_of_wrong_places
end

describe "VersionReferenceAudit rules" do
  describe "project names" do
    it "ties a version to each tracked name, in lower case, title case and capitals" do
      NAMES_BY_PROJECT.each do |project_key, list_of_names|
        list_of_names.each do |name|
          {name, name.titleize, name.upcase}.each do |spelling|
            project_keys_in("#{spelling} 0.5.0").should eq([project_key]), spelling
          end
        end
      end
      project_keys_in("Amber 2.0.28").should eq(["amber"])
    end

    it "leaves out a 0.x version right after each untracked name, also with v or version between" do
      UNTRACKED_NAMES.each do |name|
        {name, name.titleize, name.upcase}.each do |spelling|
          {"#{spelling} 0.5.0", "#{spelling} v0.5.0", "#{spelling} v 0.5.0", "#{spelling} version 0.5.0", "With #{spelling} 0.5.0"}.each do |text|
            project_keys_in(text).should eq([] of String?), text
          end
        end
      end
    end

    it "reads past the word version in any case, and keeps the versions that are ours" do
      {"version", "Version", "VERSION", "VerSion"}.each do |word|
        project_keys_in("Crystal #{word} 0.26.0").should eq([] of String?), word
        project_keys_in("Grant #{word} 0.26.0").should eq(["grant"]), word
        project_keys_in("Crystal #{word} 2.0.22").should eq(["amber_cli"]), word
        project_keys_in("Crystal and #{word} 0.26.0").should eq([nil]), word
      end
    end

    it "reads a name only as a whole word" do
      {
        "xgrant 0.33.0", "immigrant 0.33.0", "grants 0.33.0", "grant_x 0.33.0",
        "chamber cli 0.5.0", "chamber_cli 0.5.0", "chamber-cli 0.5.0", "shards-alphabet 0.5.0",
        "ubersqlite 0.5.0", "ubercrystal-mysql 0.5.0", "Crystal, ubersqlite 0.5.0",
      }.each do |text|
        project_keys_in(text).should eq([nil]), text
      end
    end

    it "looks for the name after the version before it" do
      project_keys_in("Grant 0.33.0 and 0.5.0").should eq(["grant", nil])
      project_keys_in("Crystal and 0.33.0").should eq([nil])
      project_keys_in("Mica 2.0.22").should eq(["amber_cli"])
    end
  end

  describe "claim and history words" do
    it "reports a declared version in a sentence with each claim word" do
      CLAIM_WORDS.each do |word|
        page_findings("#{DOCS_PAGE_HEADER}Amber CLI 2.0.10 is the #{word} release.\n").should eq([{6, claims(word)}])
        page_findings("#{DOCS_PAGE_HEADER}#{word.capitalize} is Amber CLI 2.0.10.\n").should eq([{6, claims(word.capitalize)}])
        page_findings("---\ndescription: Amber CLI 2.0.10 is #{word}\nwritten_for: {amber_cli: 2.0.10}\n---\n").should eq([{2, claims(word)}])
        page_findings("#{DOCS_PAGE_HEADER}Amber CLI 2.0.10 is q#{word} here.\n").should be_empty
        page_findings("#{DOCS_PAGE_HEADER}Amber CLI 2.0.10 is #{word}q here.\n").should be_empty
      end
    end

    it "accepts a claim in a sentence with each history word" do
      HISTORY_WORDS.each do |word|
        page_findings("#{DOCS_PAGE_HEADER}The latest Amber CLI 2.0.10 #{word} here.\n").should be_empty
        page_findings("#{DOCS_PAGE_HEADER}#{word.capitalize} the latest Amber CLI 2.0.10.\n").should be_empty
        page_findings("---\ndescription: The latest Amber CLI 2.0.10 #{word}\nwritten_for: {amber_cli: 2.0.10}\n---\n").should be_empty
        page_findings("#{DOCS_PAGE_HEADER}The latest Amber CLI 2.0.10 q#{word} here.\n").should eq([{6, claims("latest")}])
        page_findings("#{DOCS_PAGE_HEADER}The latest Amber CLI 2.0.10 #{word}q here.\n").should eq([{6, claims("latest")}])
      end
    end

    it "reports each token the site would publish as written, once" do
      {"{{release :amber}}", "{{ release:}}", "{{Release:amber}}", "{{release: amber}}", "{{ release:amber }}"}.each do |token|
        page_findings("#{DOCS_PAGE_HEADER}Install #{token}.\n").should eq([{6, "malformed release token #{token}"}])
      end
      page_findings("#{DOCS_PAGE_HEADER}Install {{release:amber}}.\n").should be_empty
    end
  end

  describe "files" do
    it "lists every version of a site with its path and line, without the declaration lines" do
      files = {
        "docs/v2/a.md" => "---\nwritten_for: {amber: 2.0.0-beta.10}\nwritten_on: 2026-11-07 # beta.3\ncites: [2.0.0-beta.6]\n---\n" \
                          "Amber beta.10.\nSee written_for: beta.6 and beta.7.\n",
        "blog/posts.yml"    => "title: CLI 2.0.3\nfile: blog/a.md\nwritten_for: {amber_cli: 2.0.3}\n---\ntitle: Gone\nfile: blog/gone.md\n",
        "blog/a.md"         => "Minecart 2025.11.25.10\n",
        "README.md"         => "Grant 0.33.0\n",
        "src/views/x/a.ecr" => "<b>\nGemma 0.7.0</b>\n",
      }
      expected = [
        {"docs/v2/a.md", 6, "beta.10", ""},
        {"docs/v2/a.md", 7, "beta.6", ""},
        {"docs/v2/a.md", 7, "beta.7", ""},
        {"blog/a.md", 1, "2025.11.25.10", ""},
        {"README.md", 1, "0.33.0", ""},
        {"src/views/x/a.ecr", 2, "0.7.0", ""},
        {"blog/posts.yml", 1, "2.0.3", ""},
      ]
      with_site(files) do |root|
        list_of_literals = VersionReferenceAudit.inventory(root)
        list_of_literals.map { |literal| {literal.path, literal.line_number, literal.subject, literal.advice} }.should eq(expected)
        Dir.cd(root) { VersionReferenceAudit.inventory.map(&.to_s).should eq(list_of_literals.map(&.to_s)) }
      end
    end

    it "audits the current folder when none is given" do
      with_site({"README.md" => "Grant 0.33.0\n"}) do |root|
        Dir.cd(root) { VersionReferenceAudit.audit.map(&.subject).should eq([undeclared("0.33.0")]) }
      end
    end

    it "reads every kind of page and code file" do
      list_of_paths = [
        "docs/v2/a/b.md", "README.md", "public/llms.txt", "site_content/a/b.html", "site_content/a/b.md",
        "docs/versions.yml", "scripts/build_publication_pages.py", "src/controllers/a/b.cr", "src/helpers/a/b.cr",
        "src/models/a/b.cr", "src/services/a/b.cr", "src/views/a/b.ecr",
      ]
      files = list_of_paths.to_h { |path| {path, "Grant 0.33.0\n"} }
      places_and_subjects(files).should eq(list_of_paths.map { |path| {path, 1, undeclared("0.33.0")} })
    end
  end

  describe "declarations" do
    it "reads front matter between its first two lines of dashes, with spaces around them" do
      page_findings("---  \nwritten_for:\n  amber_cli: 2.0.10\n  ---\nAmber CLI 2.0.10 installs.\n").should be_empty
      page_findings("---\n---\nwritten_for: {amber: 2.0.0-beta.3}\n---\n").should eq([{3, undeclared("2.0.0-beta.3")}])
    end

    it "reads a page without closed front matter as text" do
      page_findings("").should be_empty
      page_findings("cites: beta.3\n").should eq([{1, undeclared("beta.3")}])
      page_findings("# Notes\nwritten_for: {amber: 2.0.0-beta.3}\n---\nAmber 2.0.0-beta.3.\n").should eq([
        {2, undeclared("2.0.0-beta.3")}, {4, undeclared("2.0.0-beta.3")},
      ])
      page_findings("---\nwritten_for: {amber: 2.0.0-beta.3}\n").should eq([{2, undeclared("2.0.0-beta.3")}])
    end

    it "reports front matter that is not valid YAML" do
      problem = expect_raises(YAML::ParseException) { VersionDeclaration.from_yaml("written_for: [") }
      audit_site({"docs/v2/example.md" => "---\nwritten_for: [\n---\n"}).map(&.to_s).should eq([
        "docs/v2/example.md:1: front matter is not valid YAML (#{problem.message})\n    fix: Fix the front matter between the --- lines.",
      ])
    end

    it "reports an unknown project once, in written_for and in cites, with the known ones" do
      page = "---\nwritten_for: {amberr: 1.0}\ncites: [\"amberr:1.1\", \"grantt:1.0\"]\n---\n"
      audit_site({"docs/v2/example.md" => page}).map(&.to_s).should eq([
        %(docs/v2/example.md:1: declaration names unknown project "amberr"\n    fix: Use one of: #{LISTED_PROJECT_KEYS}.),
        %(docs/v2/example.md:1: declaration names unknown project "grantt"\n    fix: Use one of: #{LISTED_PROJECT_KEYS}.),
      ])
    end

    it "reports cites without written_for" do
      audit_site({"docs/v2/example.md" => "---\ncites: [0.33.0]\n---\n"}).map(&.to_s).should eq([
        "docs/v2/example.md:1: cites versions but has no written_for\n" \
        "    fix: Add written_for: {amber: <the release the text was written for>, ...} next to cites.",
      ])
    end

    it "checks the entries of version_declarations.yml" do
      declarations = "README.md:\n  written_for: {amberr: 1.0}\nsite_content/gone.md:\n  written_for: {amber: 2.0.0-beta.3}\n"
      audit_site({"README.md" => "Hello.\n", "scripts/version_declarations.yml" => declarations}).map(&.to_s).should eq([
        %(scripts/version_declarations.yml:1: declaration names unknown project "amberr"\n    fix: Use one of: #{LISTED_PROJECT_KEYS}.),
        %(scripts/version_declarations.yml:1: declares "site_content/gone.md", which does not exist\n    fix: Remove the entry or fix the path.),
      ])
    end

    it "checks each posts.yml entry on its own lines and passes over a missing post file" do
      posts = "---\ntitle: Amber beta.19 ships\n\nfile: blog/gone.md\nsummary: CLI 2.0.3\n---  \n" \
              "title: Amber beta.20 ships\nfile: blog/also-gone.md\nwritten_for: {amberr: 1.0}\n"
      places_and_subjects({"blog/posts.yml" => posts}).should eq([
        {"blog/posts.yml", 2, undeclared("beta.19")},
        {"blog/posts.yml", 5, undeclared("2.0.3")},
        {"blog/posts.yml", 7, %(declaration names unknown project "amberr")},
        {"blog/posts.yml", 7, undeclared("beta.20")},
      ])
      places_and_subjects({"blog/posts.yml" => "title: Amber beta.19 ships\nfile: blog/gone.md\n"}).should eq([
        {"blog/posts.yml", 1, undeclared("beta.19")},
      ])
    end

    it "leaves out the lines of a declaration and checks every other line of the front matter" do
      page = "---\n" \
             "title: Before beta.3\n" \
             "written_for: # after beta.4\n" \
             "  amber_cli: 2.0.10 # after beta.5\n" \
             "cites: # after beta.6\n" \
             "- 2.0.0-beta.7 # after beta.8\n" \
             "summary: After beta.9\n" \
             "notes:\n" \
             "  text: After beta.10\n" \
             "---\n"
      page_findings(page).should eq([{2, undeclared("beta.3")}, {7, undeclared("beta.9")}, {9, undeclared("beta.10")}])
      page_findings("---\n title: After beta.3\n---\n").should eq([{2, undeclared("beta.3")}])
    end
  end

  describe "opening sentences" do
    it "asks for history in the first paragraph after the heading" do
      page_findings("#{DOCS_PAGE_HEADER}# Example\n\nAmber CLI 2.0.10 installs.\n\nAmber CLI 2.0.10 runs.\n").should eq([{8, opens_the_page}])
      page_findings("#{DOCS_PAGE_HEADER}Before it.\n\n# Example\n\nAmber CLI 2.0.10 installs.\n").should eq([{10, opens_the_page}])
      page_findings("#{DOCS_PAGE_HEADER}# Example\n\n```\namber new\n```\n\nAmber CLI 2.0.10 installs.\n").should eq([{12, opens_the_page}])
    end

    it "asks for history in the description" do
      page_findings("---\ndescription: Install Amber CLI 2.0.10\nwritten_for: {amber_cli: 2.0.10}\n---\n").should eq([{2, opens_the_page}])
    end

    it "finds no opening in a page without a first-level heading" do
      page_findings("#{DOCS_PAGE_HEADER}Amber CLI 2.0.10 installs.\n\nAmber CLI 2.0.10 runs.\n").should be_empty
      page_findings("#{DOCS_PAGE_HEADER}## Example\n\nAmber CLI 2.0.10 installs.\n").should be_empty
      page_findings("---\n# Notes\nwritten_for: {amber_cli: 2.0.10}\n---\nAmber CLI 2.0.10 installs.\n").should be_empty
    end

    it "accepts the first paragraph of a README and reports a claim on its first line" do
      declarations = "README.md:\n  written_for: {amber_cli: 2.0.10}\n"
      places_and_subjects({"scripts/version_declarations.yml" => declarations, "README.md" => "# Site\n\nAmber CLI 2.0.10 installs.\n"}).should be_empty
      places_and_subjects({"scripts/version_declarations.yml" => declarations, "README.md" => "Amber CLI 2.0.10 is the latest.\n"}).should eq([
        {"README.md", 1, claims("latest")},
      ])
    end
  end

  describe "paragraphs" do
    it "reads history in the same paragraph, across its lines" do
      page_findings("#{DOCS_PAGE_HEADER}Amber CLI 2.0.10, the latest, is written\nfor Macs.\n").should be_empty
      page_findings("#{DOCS_PAGE_HEADER}> Amber CLI 2.0.10 is the supported\n> web path.\n").should eq([{6, claims("supported web path")}])
    end

    it "does not let history outside the paragraph excuse a claim" do
      {
        "Before\n\nAmber CLI 2.0.10 is the latest.\n"                      => 8,
        "# Before\nAmber CLI 2.0.10 is the latest.\n"                      => 7,
        "## Before\nAmber CLI 2.0.10 is the latest.\n"                     => 7,
        "Amber CLI 2.0.10 is the latest\n```\nas of then\n```\nrelease.\n" => 6,
        "As of then, it ran. Amber CLI 2.0.10 is the latest.\n"            => 6,
        "<p>As of then</p><p>The latest Amber CLI 2.0.10</p>\n"            => 6,
        "['as of then','the latest Amber CLI 2.0.10','as of then']\n"      => 6,
      }.each do |text, line_number|
        page_findings(DOCS_PAGE_HEADER + text).should eq([{line_number, claims("latest")}]), text
      end
      page = "---\nwritten_for: {amber_cli: 2.0.10}\nnote: as of then\n---\nAmber CLI 2.0.10 is the latest.\n"
      page_findings(page).should eq([{5, claims("latest")}])
    end

    it "does not judge a title by the page's last paragraph" do
      page = "---\ntitle: Amber CLI 2.0.10\nwritten_for: {amber_cli: 2.0.10}\n---\nThis is the latest guide to read.\n"
      page_findings(page).should be_empty
    end

    it "accepts a claim inside a code fence and reports one after it" do
      page_findings("#{DOCS_PAGE_HEADER}  ```\nAmber CLI 2.0.10 is the latest\ndescription: Amber CLI 2.0.10 is the latest\n  ```\n\n  Amber CLI 2.0.10 is the latest.\n").should eq([{11, claims("latest")}])
    end
  end

  # Every character of each paragraph is asked for its sentence. The sentences
  # are written by hand; joined, they are the paragraph.
  describe "sentences" do
    it "ends a sentence at a stop before a space and at each side of a tag" do
      places_with_another_sentence(["Amber CLI 2.0.10 ran.", " Is it current?", " Yes!", " Wow!yes?no.", " End"]).should be_empty
      places_with_another_sentence(["<", "b>", "then<", "/b>", "latest"]).should be_empty
      places_with_another_sentence(["<", "the latest CLI 2.0.10"]).should be_empty
    end

    it "ends a sentence at a quote beside each mark of a script's data" do
      {',', '[', ']', ':', '('}.each do |mark|
        places_with_another_sentence(["one#{mark}'", "two"]).should be_empty
        places_with_another_sentence(["#{mark}'", "two"]).should be_empty
      end
      {',', '[', ']', ')'}.each { |mark| places_with_another_sentence(["one'", "#{mark}two"]).should be_empty }
      {"it's", "one)'two", "one':two", "one'(two", "one 'two"}.each { |text| places_with_another_sentence([text]).should be_empty }
    end

    it "finds the sentence in a later paragraph and on a later line" do
      prose = VersionReferenceAudit::ProseMap.new(["One.", "", "Two.", "  Three. Four."], first_body_line: 0)
      {
        {0, 3} => "One.", {2, 3} => "Two.", {3, 2} => " Three.", {3, 7} => " Three.", {3, 9} => " Four.",
      }.each { |(line_index, column), sentence| prose.sentence_at(line_index, column).should eq(sentence) }
    end
  end

  # The whole text a person reads, for each kind of finding.
  describe "finding texts" do
    it "names the place to declare a version for each kind of file" do
      files = {
        "docs/v2/a.md"   => "---\nwritten_for: {amber_cli: 2.0.10}\n---\nGrant 2.0.10 and 0.5.0.\n",
        "blog/posts.yml" => "title: Post\nfile: blog/a.md\n",
        "blog/a.md"      => "Grant v0.33.0.\n",
        "README.md"      => "Gemma 0.7.0.\n",
      }
      audit_site(files).map(&.to_s).should eq([
        %(docs/v2/a.md:4: version literal "2.0.10" is declared for another project, but this line ties it to Grant\n    fix: ) +
        fix_for_a_declared_page("the page's front matter", "grant:2.0.10"),
        %(docs/v2/a.md:4: version literal "0.5.0"\n    fix: ) + fix_for_a_declared_page("the page's front matter", "0.5.0"),
        %(blog/a.md:1: version literal "v0.33.0"\n    fix: ) + fix_for_a_declared_page("the post's blog/posts.yml entry", "grant:0.33.0"),
        %(README.md:1: version literal "0.7.0"\n    fix: ) +
        fix_for_a_declared_page("the file's entry in scripts/version_declarations.yml", "gemma:0.7.0"),
      ])
    end

    it "sends code to current_release and the exceptions file" do
      audit_site({"src/views/a.ecr" => "Grant 0.33.0\n"}).map(&.advice).should eq([
        "Views and code publish versions through current_release(\"KEY\") or ReleaseTokens.resolve(\"{{release:KEY}}\"). " \
        "If it is a fixed historical fact or not a tracked project's version, add {file, phrase, reason} to scripts/version_literal_exceptions.yml, with the phrase quoting the line.",
      ])
    end

    it "says how to write history and tokens" do
      page = "#{DOCS_PAGE_HEADER}Amber CLI 2.0.10 is the latest.\n{{release:nope}} {{Release:amber}}\n"
      audit_site({"docs/v2/example.md" => page}).map(&.advice).should eq([
        "Write it as history (\"These steps were verified with Amber CLI 2.0.10\", \"As of beta.10, ...\"), " \
        "or use {{release:KEY}} if the sentence is true of whatever the newest release is.",
        "Use {{release:KEY}} or {{release:KEY.FIELD}} with KEY one of #{LISTED_PROJECT_KEYS} and FIELD one of version, tag, url, date, stable, for a project the catalog has a release for.",
        "Write the token with no spaces and in lower case, such as {{release:amber}}; the site publishes anything else as written.",
      ])
    end
  end
end
