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

# What may stand right beside a claim or history word. Any letter there makes it
# another word, except "was of", which holds the word "was".
LETTERS     = ('a'..'z').to_a + ['A', 'Z']
OTHER_SIGNS = ['0', '9', '_', '-', '(']

def project_keys_in(text : String) : Array(String?)
  VersionReferenceAudit.literals_in(text).map(&.[:project_key])
end

describe "VersionReferenceAudit words" do
  describe "project names" do
    # With a v, because the audit reads "Alpha 0" in "Crystal Alpha 0.5.0" as a
    # version of its own.
    it "ties a version to each tracked name, in lower case, title case and capitals" do
      NAMES_BY_PROJECT.each do |project_key, list_of_names|
        list_of_names.each do |name|
          {name, name.titleize, name.upcase}.each do |spelling|
            project_keys_in("#{spelling} v0.5.0").should eq([project_key]), spelling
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
        project_keys_in("Crystal-#{word} 0.26.0").should eq([nil]), word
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

    it "reads a claim or history word between any signs, and never beside a letter" do
      {CLAIM_WORDS => "Amber CLI 2.0.10 is %s here.", HISTORY_WORDS => "The latest Amber CLI 2.0.10 %s here."}.each do |list_of_words, sentence|
        list_of_words.each do |word|
          list_of_other_words = LETTERS.flat_map { |letter| ["#{letter}#{word}", "#{word}#{letter}"] } - ["was of"]
          list_of_same_words = OTHER_SIGNS.flat_map { |sign| ["#{sign}#{word}", "#{word}#{sign}"] }
          list_of_claims, list_of_others = list_of_words == CLAIM_WORDS ? {list_of_same_words, list_of_other_words} : {list_of_other_words, list_of_same_words}
          expected = list_of_claims.map_with_index { |_, index| {6 + 2 * index, claims(list_of_words == CLAIM_WORDS ? word : "latest")} }
          page_findings(DOCS_PAGE_HEADER + list_of_claims.map { |spelling| sentence % spelling }.join("\n\n")).should eq(expected), word
          page_findings(DOCS_PAGE_HEADER + list_of_others.map { |spelling| sentence % spelling }.join("\n\n")).should be_empty, word
        end
      end
    end

    it "reports each token the site would publish as written, once" do
      {"{{release :amber}}", "{{ release:}}", "{{Release:amber}}", "{{release: amber}}", "{{ release:amber }}", "{{  release  :  amber_cli  }}", "{{\t  release\t  :  xamber}}"}.each do |token|
        page_findings("#{DOCS_PAGE_HEADER}Install #{token}.\n").should eq([{6, "malformed release token #{token}"}])
      end
      page_findings("#{DOCS_PAGE_HEADER}Install {{release:amber}}.\n").should be_empty
      page_findings("#{DOCS_PAGE_HEADER}Read {{ releases }}.\n").should be_empty
    end
  end

  describe "declaration lines" do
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
      page_findings("---\nwritten_on: 2027-01-01 # after beta.3\nwritten_format: After beta.4\nsummary: \"cites: After beta.5\"\n---\n").should eq([{3, undeclared("beta.4")}, {4, undeclared("beta.5")}])
      page_findings("---\n title: After beta.3\n---\n").should eq([{2, undeclared("beta.3")}])
    end
  end
end
