require "../spec_helper"
require "../support_version_audit"

# Walks the audit's own table: every project, with one-digit and two-digit
# numbers, and every ending its row allows.
def each_listed_version(& : String, VersionReferenceAudit::VersionForm, String, String ->) : Nil
  list_of_runs = {"0", "26", "26.1", "26.12", "26.1.2"}
  VersionReferenceAudit::VERSION_FORM_BY_PROJECT.each do |project_key, form|
    list_of_endings = form.ending.plain? || form.ending.optional_stage? ? [""] : [] of String
    list_of_runs.each do |run|
      list_of_endings << "-incremental-#{run}" if form.ending.incremental?
      {"alpha", "beta", "rc", "pre", "dev"}.each { |stage| list_of_endings << "-#{stage}.#{run}" } if form.ending.stage? || form.ending.optional_stage?
    end
    { {"7", "2"}, {"26", "6"} }.map { |number, digit| form.leading.gsub('N', number).gsub('D', digit) }.to_a.uniq.each do |leading|
      list_of_endings.each { |ending| yield project_key, form, leading, ending }
    end
  end
end

def spellings_of(leading : String, ending : String, has_a_shorthand : Bool) : Array(String)
  version = leading + ending
  list_of_spellings = [version, "v#{version}", version.upcase]
  return list_of_spellings if ending.empty? || ending.starts_with?("-incremental")

  stage, _, run = ending.lchop('-').partition('.')
  list_of_spellings.concat(["#{leading}.#{stage}.#{run}", "#{leading}-#{stage}#{run}"])
  list_of_spellings.concat(["#{stage}.#{run}", "#{stage} #{run}", "#{stage}#{run}"]) if has_a_shorthand && !stage.in?("pre", "dev")
  list_of_spellings.uniq
end

# The version with one thing wrong: text at either end, a number missing or
# added, or another character at the place of one dot.
def near_misses_of(form : VersionReferenceAudit::VersionForm, leading : String, ending : String) : Array(String)
  version = leading + ending
  list_of_near_misses = ["x#{version}", "#{version}x", "#{version}.", leading.rpartition('.').first + ending, "#{leading}.1#{ending}"]
  list_of_near_misses << "1#{version}" unless form.leading.starts_with?('N')
  version.each_char_with_index { |char, index| list_of_near_misses << version.sub(index, 'x') if char == '.' }
  list_of_near_misses
end

describe VersionReferenceAudit do
  it "distinguishes an Amber patch prerelease from its parent" do
    page = "#{DOCS_PAGE_HEADER}Written against Amber 2.0.0-beta.10 and v2.0.0-beta.10.1.\n"
    audit_site({"docs/v2/example.md" => page}).map(&.subject).should eq([%(version literal "v2.0.0-beta.10.1")])
  end

  it "catches a planted literal and names the file, line, literal and fix" do
    list_of_findings = audit_site({"docs/v2/example.md" => "#{DOCS_PAGE_HEADER}# Example\n\nInstall Amber 2.0.0-beta.18 today.\n"})

    list_of_findings.size.should eq(1)
    finding = list_of_findings.first
    finding.path.should eq("docs/v2/example.md")
    finding.line_number.should eq(8)
    finding.subject.should eq(%(version literal "2.0.0-beta.18"))
    finding.to_s.should contain("{{release:KEY}}")
    finding.to_s.should contain("written_for")
  end

  it "passes tokens, declared history in any spelling, and untracked versions" do
    body = "Install {{release:amber}} with CLI {{release:amber_cli.tag}}.\n" \
           "Written against v2.0.0-beta.10 and beta.10; CLI 2.0.10; benchmarks on beta.6.\n" \
           "Crystal 1.21.0 and Amber 1.5.0 are not tracked by the catalog.\n"
    audit_site({"docs/v2/example.md" => DOCS_PAGE_HEADER + body}).should be_empty
  end

  it "reports an unknown token and an unknown written_for project" do
    page = "---\ntitle: Example\nwritten_for: {amberr: 2.0.0-beta.10}\n---\nUse {{release:amberr}}.\n"
    list_of_subjects = audit_site({"docs/v2/example.md" => page}).map(&.subject)

    list_of_subjects.should contain(%(declaration names unknown project "amberr"))
    list_of_subjects.should contain("unknown release token {{release:amberr}}")
  end

  it "allows only tokens and helpers in views, with the exceptions file as the escape" do
    view = %(<span>Amber 2.0.0-beta.18</span>\n<span>Since beta.3</span>\n<span><%= current_release("amber").version %></span>\n)
    exceptions = "- file: src/views/home/example.ecr\n  phrase: Since beta.3\n  reason: Historical fact.\n"
    list_of_findings = audit_site({"src/views/home/example.ecr" => view, "scripts/version_literal_exceptions.yml" => exceptions})

    list_of_findings.map(&.subject).should eq([%(version literal "2.0.0-beta.18")])
    list_of_findings.first.line_number.should eq(1)
    list_of_findings.first.advice.should contain("current_release")
  end

  it "checks a published blog post against its posts.yml declaration" do
    posts = "title: Beta 2\nfile: blog/2026/07/31/beta.md\nsummary: Amber 2.0.0-beta.2 is out.\nwritten_for: {amber: 2.0.0-beta.2}\n" \
            "---\ntitle: Later\nfile: blog/2026/08/01/later.md\nsummary: CLI 2.0.3 ships.\n"
    list_of_findings = audit_site({
      "blog/posts.yml"           => posts,
      "blog/2026/07/31/beta.md"  => "# Beta 2\n\nAmber 2.0.0-beta.2 supersedes beta.1.\n",
      "blog/2026/08/01/later.md" => "# Later\n\nNothing versioned.\n",
      "blog/2026/01/01/draft.md" => "Unlisted draft names 2.0.0-beta.99.\n",
    })

    list_of_findings.map { |finding| {finding.path, finding.line_number, finding.subject} }.should eq([
      {"blog/posts.yml", 8, %(version literal "2.0.3")},
      {"blog/2026/07/31/beta.md", 3, %(version literal "beta.1")},
    ])
  end

  it "scopes an exception to its phrase, not the whole file" do
    view = "<span>Since beta.3</span>\n<span>Amber beta.3 is latest</span>\n"
    exceptions = "- file: src/views/home/example.ecr\n  phrase: Since beta.3\n  reason: Historical fact.\n"
    list_of_findings = audit_site({"src/views/home/example.ecr" => view, "scripts/version_literal_exceptions.yml" => exceptions})

    list_of_findings.map { |finding| {finding.line_number, finding.subject} }.should eq([{2, %(version literal "beta.3")}])
  end

  it "tracks prerelease versions of 0.x projects and other spellings of a beta" do
    body = "Micrate 0.16.0-beta.2 is out.\nAlso 2.0.0.beta.19, 2.0.0-beta19, 2.0.0-BETA.19 and Beta.19.\n"
    list_of_subjects = audit_site({"docs/v2/example.md" => DOCS_PAGE_HEADER + body}).map(&.subject)

    list_of_subjects.should eq([
      %(version literal "0.16.0-beta.2"),
      %(version literal "2.0.0.beta.19"),
      %(version literal "2.0.0-beta19"),
      %(version literal "2.0.0-BETA.19"),
      %(version literal "Beta.19"),
    ])
  end

  it "checks a tracked version shape even when an untracked name stands before it" do
    body = "Amber with SQLite 2.0.0-beta.19 is the latest.
" \
           "Amber on Mica 2.0.0-beta.19 is current.
" \
           "See Crystal 1.22.4-incremental-10, the latest compiler.
" \
           "Install the Amber CLI for Crystal 2.0.22.
" \
           "Amber beta 19 is out.
" \
           "As checked then, crystal-pg 0.26.0 and Mica 0.2.0 were used.
"
    list_of_subjects = audit_site({"docs/v2/example.md" => DOCS_PAGE_HEADER + body}).map(&.subject)

    list_of_subjects.should eq([
      %(version literal "2.0.0-beta.19"),
      %(version literal "2.0.0-beta.19"),
      %(version literal "1.22.4-incremental-10"),
      %(version literal "2.0.22"),
      %(version literal "beta 19"),
    ])
  end

  it "does not let a version declared for one project cover another project's name" do
    body = "As of then, Amber CLI 2.0.10 was used. Grant 2.0.10 was used too.\n"
    list_of_findings = audit_site({"docs/v2/example.md" => DOCS_PAGE_HEADER + body})

    list_of_findings.size.should eq(1)
    list_of_findings.first.subject.should contain(%(version literal "2.0.10" is declared for another project))
    list_of_findings.first.subject.should contain("Grant")
  end

  it "accepts a project-keyed cite only for that project" do
    page = "---\nwritten_for: {amber: 2.0.0-beta.10}\nwritten_on: 2026-11-07\ncites: [micrate:0.16.0-beta.1]\n---\n# Example\n\nIntro.\n\nAs checked then, Micrate 0.16.0-beta.1 was embedded. Grant 0.16.0-beta.1 was too.\n"
    list_of_findings = audit_site({"docs/v2/example.md" => page})

    list_of_findings.map(&.line_number).should eq([10])
    list_of_findings.first.subject.should contain("Grant")
  end

  it "requires declared versions in an opening or present-tense sentence to read as history" do
    page = "---\nwritten_for: {amber_cli: 2.0.10}\nwritten_on: 2026-11-07\n---\n# Example\n\n" \
           "> **Supported web path:** Amber CLI `2.0.10` includes Grant.\n\n" \
           "Amber CLI 2.0.10 is the latest CLI.\n\nThese steps were verified with Amber CLI 2.0.10.\n\nThe newest CLI is {{release:amber_cli}}.\n"
    list_of_findings = audit_site({"docs/v2/example.md" => page})

    list_of_findings.map { |finding| {finding.line_number, finding.subject} }.should eq([
      {7, %(declared version "2.0.10" is in a sentence that claims "Supported web path" without saying when)},
      {9, %(declared version "2.0.10" is in a sentence that claims "latest" without saying when)},
    ])
  end

  it "checks site_content pages and README against scripts/version_declarations.yml" do
    declarations = "site_content/roadmap.md:\n  written_for: {amber: 2.0.0-beta.6}\n  written_on: 2026-11-01\n"
    list_of_findings = audit_site({
      "scripts/version_declarations.yml" => declarations,
      "site_content/roadmap.md"          => "On November 1, 2026, beta.6 was the latest release.\nBeta.19 is the latest framework release.\n",
      "site_content/pioneers.html"       => "<p>Amber 2.0.0-beta.19 is live.</p>\n",
      "README.md"                        => "Runs on Amber `2.0.0-beta.6`.\n",
    })

    list_of_findings.map { |finding| {finding.path, finding.line_number, finding.subject} }.should eq([
      {"README.md", 1, %(version literal "2.0.0-beta.6")},
      {"site_content/pioneers.html", 1, %(version literal "2.0.0-beta.19")},
      {"site_content/roadmap.md", 2, %(version literal "Beta.19")},
    ])
  end

  it "covers a declared patch prerelease in each spelling and leaves its neighbors undeclared" do
    page = "---\nwritten_for: {amber: 2.0.0-beta.10.1}\n---\n" \
           "As of then, Amber v2.0.0-beta.10.1, 2.0.0.beta.10.1 and beta.10.1 were used.\n" \
           "Before, beta.10, beta.10.2 and 2.0.0-rc.1 were used.\n"
    audit_site({"docs/v2/example.md" => page}).map(&.subject).should eq([
      %(version literal "beta.10"),
      %(version literal "beta.10.2"),
      %(version literal "2.0.0-rc.1"),
    ])
  end

  it "reports a prerelease with any count of numbers whole, for every project" do
    body = "Grant 0.33.0-beta.1.1 is out.\nAmber CLI 2.0.28-rc.1.1 and Amber 2.0.0-beta.26.1.2.\n" \
           "Crystal Alpha 1.22.4-incremental-10.1, beta.26.1.2 and Gemma 0.7.0.beta1.2.3.\n" \
           "Micrate v0.16.0-rc.2.1, Amber CLI 2.0.35-rc.1.1, Amber 2.1.0-beta.1.1 and Amber 2.0.1-beta.26.1.\n"
    audit_site({"docs/v2/example.md" => DOCS_PAGE_HEADER + body}).map(&.subject).should eq([
      %(version literal "0.33.0-beta.1.1"),
      %(version literal "2.0.28-rc.1.1"),
      %(version literal "2.0.0-beta.26.1.2"),
      %(version literal "1.22.4-incremental-10.1"),
      %(version literal "beta.26.1.2"),
      %(version literal "0.7.0.beta1.2.3"),
      %(version literal "v0.16.0-rc.2.1"),
      %(version literal "2.0.35-rc.1.1"),
      %(version literal "2.1.0-beta.1.1"),
      %(version literal "2.0.1-beta.26.1"),
    ])
  end

  # Written by hand, so a wrong row in the audit's own table of versions fails
  # here. `by_shape` is the project a version is tied to after an untracked name.
  it "accepts and refuses the versions listed by hand for each project" do
    zero_accepted = %w[0.33.0 0.7.10 0.33.0-alpha.1 0.33.0-beta.1 0.33.0-rc.2 0.33.0-pre.3 0.33.0-dev.4 0.33.0-beta.1.1]
    zero_refused = %w[1.33.0 10.33.0 0.33 0.33.0.1 0.33.0-beta 0.33.0-gamma.1 0.33.0-incremental-1]
    {
      {"amber", "Amber", "amber",
       %w[2.0.0-alpha.1 2.0.0-beta.26 2.0.0-beta.26.1 2.0.0-beta.26.1.2 2.0.0-rc.1 2.0.0-pre.3 2.0.0-dev.10],
       %w[2.0.0 2.0.1-beta.1 2.1.0-beta.1 12.0.0-beta.1 2.0-beta.1 2.0.0-beta 2.0.0-beta. 2.0.0-beta.1. 2.0.0-gamma.1 0.11.3]},
      {"amber_cli", "Amber CLI", "amber_cli",
       %w[2.0.28 2.10.0 2.0.28-alpha.1 2.0.28-beta.1 2.0.28-rc.1 2.0.28-pre.1 2.0.28-dev.1 2.0.28-rc.1.1],
       %w[1.0.0 12.0.28 2.0 2..28 2.0. 2.0.28.1 2.0.28-gamma.1 2.0.28-incremental-1 2.0.28-rc.1-rc.2 0.33.0]},
      {"crystal_alpha", "Crystal Alpha", "crystal_alpha",
       %w[1.22.4-incremental-10 11.22.14-incremental-1 1.22.4-incremental-10.1],
       %w[1.22.4 1.22-incremental-1 1.22.4.1-incremental-1 1.22.4-beta.1 1.22.4-incremental]},
      {"minecart", "Minecart", "minecart",
       %w[2025.11.25.15 2026.1.5.8],
       %w[2025.11.25 2025.11.25.8.1 1.2025.11.25.8 1925.11.25.8 20255.11.25.8 2025.11.25.8-beta.1]},
      {"grant", "Grant", nil, zero_accepted, zero_refused},
      {"asset_pipeline", "Asset Pipeline", nil, zero_accepted, zero_refused},
      {"micrate", "Micrate", nil, zero_accepted, zero_refused},
      {"gemma", "Gemma", nil, zero_accepted, zero_refused},
    }.each do |project_key, name, by_shape, list_of_accepted, list_of_refused|
      shape = VersionReferenceAudit::SHAPE_BY_PROJECT[project_key]
      list_of_accepted.each do |version|
        shape.matches?(version).should be_true, "#{project_key} must accept #{version}"
        VersionReferenceAudit.literals_in("#{name} #{version}").should eq([{literal: version, begin: name.size + 1, project_key: project_key}])
        VersionReferenceAudit.literals_in(version).should eq([{literal: version, begin: 0, project_key: nil}])
        VersionReferenceAudit.literals_in("Mica #{version}").map(&.[:project_key]).should eq([by_shape].compact)
      end
      list_of_refused.each { |version| shape.matches?(version).should be_false, "#{project_key} must refuse #{version}" }
    end
    VersionReferenceAudit::SHAPE_BY_PROJECT.keys.sort.should eq(%w[amber amber_cli asset_pipeline crystal_alpha gemma grant micrate minecart])
  end

  it "reads a full version after the word alpha, beta or rc as that version" do
    {
      "Crystal Alpha 1.22.4-incremental-10"  => {"1.22.4-incremental-10", 14, "crystal_alpha"},
      "crystal-alpha 1.22.4-incremental-1.1" => {"1.22.4-incremental-1.1", 14, "crystal_alpha"},
      "shards-alpha 2025.11.25.15"           => {"2025.11.25.15", 13, "minecart"},
      "Amber beta 2.0.0-beta.19"             => {"2.0.0-beta.19", 11, "amber"},
      "Grant RC 0.33.0-rc.1"                 => {"0.33.0-rc.1", 9, "grant"},
      "Amber beta 26.1.2"                    => {"beta 26.1.2", 6, "amber"},
    }.each do |text, (literal, literal_begin, project_key)|
      VersionReferenceAudit.literals_in(text).should eq([{literal: literal, begin: literal_begin, project_key: project_key}])
    end
    VersionReferenceAudit.literals_in("Amber beta 2.0.0-beta.19x").should be_empty
  end

  it "ties a version to the name before it only when its shape allows that" do
    {
      "Amber 0.11.3"                => [] of String?,
      "Amber 2.0.28"                => ["amber"],
      "Grant 0.33.0 and 0.5.0"      => ["grant", nil],
      "SQLite 0.5.0"                => [] of String?,
      "SQLite 0.5.0-beta.1.1"       => [] of String?,
      "Crystal and 0.33.0"          => [nil],
      "Mica 2.0.22"                 => ["amber_cli"],
      "Mica 2.0.0-beta.19.1"        => ["amber"],
      "Mica 1.22.4-incremental-1.1" => ["crystal_alpha"],
      "Mica beta.19"                => ["amber"],
      "Grant beta.19"               => ["amber"],
      "Grant Beta.19"               => ["amber"],
      "Crystal 1.21.0"              => [] of String?,
    }.each do |text, list_of_keys|
      VersionReferenceAudit.literals_in(text).map(&.[:project_key]).should eq(list_of_keys), text
    end
  end

  it "keeps two versions apart when another character joins them" do
    VersionReferenceAudit.literals_in("Builds 12/2.0.28").map(&.[:literal]).should eq(["2.0.28"])
    VersionReferenceAudit.literals_in("From 1.0.0-beta/2.0.28").map(&.[:literal]).should eq(["2.0.28"])
  end

  # Each text holds something close to a version. The list says which versions
  # the audit finds in it, where, and whose they are.
  it "finds no version in text that is only close to one, and reads on behind it" do
    {
      "pre1"                      => [] of {String, Int32, String?},
      "pre.1"                     => [] of {String, Int32, String?},
      "dev1"                      => [] of {String, Int32, String?},
      "dev.1"                     => [] of {String, Int32, String?},
      " vbeta.2."                 => [] of {String, Int32, String?},
      "2.0.0.rc..1"               => [{"2.0.0", 0, nil}],
      "2.0.0-rc.26.rc1"           => [{"2.0.0-rc.26", 0, nil}],
      "alpha  2.0.34"             => [{"2.0.34", 7, nil}],
      "Amber CLI betax1, 2.0.34"  => [{"2.0.34", 18, "amber_cli"}],
      "2.0.0-rc.1.123.1234"       => [{"2.0.0-rc.1.123.1234", 0, nil}],
      "2099.19.29.9"              => [{"2099.19.29.9", 0, nil}],
      "2.0.0_pre1Grant 0.33.0"    => [{"0.33.0", 16, nil}],
      "rc_1Grant 0.33.0"          => [{"0.33.0", 10, nil}],
      "rc_1Crystal 0.33.0"        => [{"0.33.0", 12, nil}],
      "Grant pre.2_ the v0.33.0." => [{"v0.33.0", 17, "grant"}],
      "Mica/2.0.28Gemma v2.0.34)" => [{"v2.0.34", 17, "gemma"}],
    }.each do |text, list_of_expected|
      found = VersionReferenceAudit.literals_in(text).map { |version| {version[:literal], version[:begin], version[:project_key]} }
      found.should eq(list_of_expected), text
    end
    "vv2.0.28"[VersionReferenceAudit::CANDIDATE].should eq("v2.0.28")
    "2.0.28xbeta1"[VersionReferenceAudit::CANDIDATE].should eq("2.0.28")
  end

  it "repairs only the spellings of a version, and leaves other text as it is" do
    %w[2.0.0-beta_26 2.0.0_beta.26 2.0.0-beta26x 2.0.0-gamma26 2.0.0-betax26 rcx1 xbeta26 beta26x beta_26 beta..26 gamma26].each do |text|
      VersionReferenceAudit.canonical_version(text).should eq(text)
    end
  end

  it "covers only the declared version, for the project it is declared or cited for" do
    declaration = VersionDeclaration.from_yaml("written_for: {amber: 2.0.0-beta.10, grant: v0.33.0.BETA1.1}\ncites: [2.0.10, 0.30.0, micrate:0.16.0-beta.1.1]\n")
    {
      {nil, "2.0.0-beta.10", true},
      {nil, "0.33.0-beta.1.1", true},
      {nil, "0.33.0-beta.1", false},
      {"amber", "2.0.0-beta.10", true},
      {"amber", "2.0.0-beta.10.1", false},
      {"grant", "0.33.0-beta.1.1", true},
      {"grant", "0.33.0-beta.1", false},
      {"gemma", "0.33.0-beta.1.1", false},
      {"amber_cli", "2.0.10", true},
      {"amber_cli", "2.0.11", false},
      {"grant", "2.0.10", false},
      {"gemma", "0.30.0", true},
      {"micrate", "0.16.0-beta.1.1", true},
      {"micrate", "0.16.0-beta.1", false},
      {"grant", "0.16.0-beta.1.1", false},
      {"unknown", "0.30.0", false},
    }.each do |project_key, version, covered|
      VersionReferenceAudit.declared?(declaration, project_key, version).should eq(covered), "#{project_key} #{version}"
    end
  end

  it "covers a version by a declared shorthand, and by no declaration with a space too many" do
    shorthand = VersionDeclaration.from_yaml("written_for: {amber: rc1}\ncites: [v2.0.34]\n")
    VersionReferenceAudit.declared?(shorthand, "amber", "2.0.0-rc.1").should be_true
    VersionReferenceAudit.declared?(shorthand, "amber_cli", "2.0.34").should be_true
    cited = VersionDeclaration.from_yaml("cites: [rc1, \"amber_cli:2.0.28-RC2\"]\n")
    VersionReferenceAudit.declared?(cited, "amber", "2.0.0-rc.1").should be_true
    VersionReferenceAudit.declared?(cited, "amber_cli", "2.0.28-rc.2").should be_true
    VersionReferenceAudit.declared?(cited, nil, "2.0.0-rc.1").should be_true
    {"pre", "dev"}.each do |stage|
      declaration = VersionDeclaration.new({"amber" => "#{stage}1"}, nil, [] of String)
      VersionReferenceAudit.declared?(declaration, "amber", "2.0.0-#{stage}.1").should be_false, stage
    end
    {"2.0.0-rc. 1", "2.0.0.rc  1", "2.0.0-rc .1"}.each do |spelling|
      declaration = VersionDeclaration.new({"amber" => spelling}, nil, [spelling])
      VersionReferenceAudit.declared?(declaration, "amber", "2.0.0-rc.1").should be_false, spelling
      VersionReferenceAudit.declared?(declaration, nil, "2.0.0-rc.1").should be_false, spelling
    end
  end

  it "finds every version of the table whole, in each spelling and place, and refuses its near misses" do
    list_of_wrong_answers = [] of String
    version_count = place_count = near_miss_count = 0
    each_listed_version do |project_key, form, leading, ending|
      version = leading + ending
      version_count += 1
      shape = VersionReferenceAudit::SHAPE_BY_PROJECT[project_key]
      list_of_wrong_answers << "#{project_key} refuses #{version}" unless shape.matches?(version)

      spellings_of(leading, ending, form.ending.stage?).each do |spelling|
        list_of_wrong_answers << "#{spelling} is not #{version}" unless VersionReferenceAudit.canonical_version(spelling) == version
        {"" => "", "then " => " then", "then  " => ".", "`" => "`", "(" => ")"}.each do |before, after|
          place_count += 1
          found = VersionReferenceAudit.literals_in(before + spelling + after)
          shorthand_key = "amber" unless spelling.lchop('v').lchop('V')[0].ascii_number?
          list_of_wrong_answers << "#{before}#{spelling}#{after}" unless found == [{literal: spelling, begin: before.size, project_key: shorthand_key}]
        end
        { {"x", ""}, {"_", ""}, {".", ""}, {"-", ""}, {"", "x"}, {"", "_"}, {"", "-"} }.each do |before, after|
          place_count += 1
          list_of_wrong_answers << "#{before}#{spelling}#{after}" unless VersionReferenceAudit.literals_in(before + spelling + after).empty?
        end
      end

      near_misses_of(form, leading, ending).each do |near_miss|
        near_miss_count += 1
        list_of_wrong_answers << "#{project_key} accepts #{near_miss}" if shape.matches?(near_miss)
      end
    end
    list_of_wrong_answers.should be_empty
    {version_count, place_count, near_miss_count}.should eq({297, 17_832, 2_871})
  end

  it "flags a release token written with spaces" do
    list_of_subjects = audit_site({"docs/v2/example.md" => "#{DOCS_PAGE_HEADER}Install {{ release:amber }} today.\n"}).map(&.subject)
    list_of_subjects.should eq(["malformed release token {{ release:amber }}"])
  end

  it "knows the version shape of every tag in the release catalog" do
    snapshot = ReleaseCatalog.load
    CurrentReleases::TRACKED_PROJECTS.each do |key, project|
      ReleaseCatalog.for_project(snapshot, project[:title]).each do |release|
        canonical = VersionReferenceAudit.canonical_version(release.tag_name)
        VersionReferenceAudit::SHAPE_BY_PROJECT[key].matches?(canonical).should be_true, "#{key} tag #{release.tag_name} has a shape the check does not track"
      end
    end
  end

  it "passes the repository as committed" do
    list_of_findings = VersionReferenceAudit.audit(".")
    list_of_findings.should be_empty, list_of_findings.join("\n")
  end
end
