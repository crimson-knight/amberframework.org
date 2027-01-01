require "yaml"
require "../../src/models/version_declaration"
require "../../src/services/release_tokens"

# Finds version literals of tracked projects that the site would publish
# without knowing whether they are current. A version on a published page must
# be a `{{release:KEY}}` token or a version the page declares for that project
# in `written_for` / `cites`. Views, controllers, services, helpers and models
# use `current_release(KEY)` or tokens only. Declared versions in a page's
# opening sentence, or in a sentence that claims "latest" or "current", must be
# written as history. The rule, the syntax and the escape files are documented
# in CONTRIBUTING.md ("Version references").
module VersionReferenceAudit
  extend self

  EXCEPTIONS_PATH   = "scripts/version_literal_exceptions.yml"
  DECLARATIONS_PATH = "scripts/version_declarations.yml"

  # The words of a prerelease, and the numbers after one: one or more, joined by
  # dots. Every number after the word belongs to the version.
  STAGES           = "alpha|beta|rc|pre|dev"
  SHORTHAND_STAGES = "alpha|beta|rc"
  NUMBERS          = "\\d+(?:\\.\\d+)*"

  # What stands after the leading numbers of a project's versions.
  enum VersionEnding
    Plain
    OptionalStage
    Stage
    Incremental

    def pattern : String
      stage = "-(?:#{STAGES})\\.#{NUMBERS}"
      case self
      in .plain?          then ""
      in .optional_stage? then "(?:#{stage})?"
      in .stage?          then stage
      in .incremental?    then "-incremental-#{NUMBERS}"
      end
    end
  end

  # The versions of one project: its leading numbers, where N is any number and
  # D one digit, and the ending. `own_shape` is false when several projects
  # share the shape, so only a name can say whose version it is.
  record VersionForm, leading : String, ending : VersionEnding, own_shape : Bool = true do
    def shape : Regex
      /\A#{Regex.escape(leading).gsub('N', "\\d+").gsub('D', "\\d")}#{ending.pattern}\z/
    end
  end

  # The one place that says which versions each project in the release catalog
  # has. The search and the spelling repair below use the same words and numbers,
  # and the spec walks every row. It also checks every tag in
  # config/github_releases.json against its project's row, so a new tag shape
  # fails CI instead of passing this check silently. Crystal's own 1.x releases
  # and Amber 1.x are not tracked by the catalog and are not checked.
  VERSION_FORM_BY_PROJECT = {
    "amber"          => VersionForm.new("2.0.0", :stage),
    "amber_cli"      => VersionForm.new("2.N.N", :optional_stage),
    "crystal_alpha"  => VersionForm.new("N.N.N", :incremental),
    "minecart"       => VersionForm.new("20DD.N.N.N", :plain),
    "grant"          => VersionForm.new("0.N.N", :optional_stage, own_shape: false),
    "asset_pipeline" => VersionForm.new("0.N.N", :optional_stage, own_shape: false),
    "micrate"        => VersionForm.new("0.N.N", :optional_stage, own_shape: false),
    "gemma"          => VersionForm.new("0.N.N", :optional_stage, own_shape: false),
  }

  # Applied to the canonical spelling (see `canonical_version`).
  SHAPE_BY_PROJECT = VERSION_FORM_BY_PROJECT.transform_values(&.shape)

  # A version-shaped run of text, in any case and in the spellings people
  # type: "2.0.0-beta.19", "v2.0.0-BETA.19", "2.0.0.beta.19", "2.0.0-beta19",
  # "Beta.19". Boundaries are checked in code so the pattern stays free of
  # lookaround (the Mica regex engine has none).
  ANY_ENDING = "(?:[-.](?:#{STAGES})\\.?#{NUMBERS}|-incremental-#{NUMBERS})?"
  CANDIDATE  = /(?:v?\d+\.|(?:#{SHORTHAND_STAGES})[. ]?)#{NUMBERS}#{ANY_ENDING}/i

  PRERELEASE_SUFFIX = /[-.](#{STAGES})[. ]?(#{NUMBERS})\z/
  SHORTHAND         = /\A(?:#{SHORTHAND_STAGES})[. ]?#{NUMBERS}\z/

  # Project names that tie a version to a project: the last name before a
  # version on its line (after any earlier version) says whose version it is.
  # Names of projects the catalog does not track (Mica, Beryl, Crystal,
  # database drivers) mark the version as not ours to check.
  PROJECT_NAME = /amber[ _-]cli|asset[ _-]pipeline|crystal[ _-]alpha|agent-crystal|crystal-pg|crystal-mysql|shards-alpha|shards|minecart|micrate|grant|gemma|amber|crystal|mica|beryl|mysql|sqlite|cli/i

  UNTRACKED_PROJECT = "untracked"

  # Front-matter and posts.yml keys that declare versions rather than cite them.
  DECLARATION_KEY = /\A(?:written_for|written_on|cites):/

  # Words that make a sentence a claim about the present ...
  PRESENT_CLAIM = /(?:\A|[^a-z])(latest|current|currently|newest|now|today|supported web path)(?:[^a-z]|\z)/i

  # ... and words that make it history.
  HISTORY_MARKER = /(?:\A|[^a-z])(was|were|had|has been|have been|at the time|as of|checked|verified|written for|written against|released in|arrived in|introduced in|shipped in|since|until|before|then|used)(?:[^a-z]|\z)/i

  # A release token written with spaces or a capitalized "release", which the site would
  # publish raw.
  TOKEN_LIKE = /\{\{\s*release\s*:[^}]*\}\}/i

  struct Finding
    getter path : String
    getter line_number : Int32
    getter subject : String
    getter advice : String

    def initialize(@path, @line_number, @subject, @advice)
    end

    def to_s(io : IO) : Nil
      io << path << ':' << line_number << ": " << subject << "\n    fix: " << advice
    end
  end

  # One accepted version string: the file, a phrase that must appear on the
  # same line and contains the version, and why it may stay.
  struct VersionLiteralException
    include YAML::Serializable

    getter file : String
    getter phrase : String
    getter reason : String

    def covers?(relative_path : String, line : String, literal : String) : Bool
      file == relative_path && phrase.includes?(literal) && line.includes?(phrase)
    end
  end

  # One blog/posts.yml entry: the post file it describes.
  struct PostFileEntry
    include YAML::Serializable

    getter file : String = ""
  end

  # How a file is checked.
  #
  # - `history_sentences?`: declared versions in the opening sentence or in a
  #   "latest"/"current" sentence must read as history. Blog posts are dated
  #   history by nature and code is not prose, so both skip it.
  # - `opening_paragraph?`: the first paragraph after the `# ` heading counts
  #   as the page's opening sentence (Markdown pages).
  record Scope, history_sentences : Bool, opening_paragraph : Bool

  DOCS_SCOPE = Scope.new(history_sentences: true, opening_paragraph: true)
  TEXT_SCOPE = Scope.new(history_sentences: true, opening_paragraph: false)
  POST_SCOPE = Scope.new(history_sentences: false, opening_paragraph: false)
  CODE_SCOPE = Scope.new(history_sentences: false, opening_paragraph: false)

  def audit(root : String = ".", index : ReleaseIndex = index_for(root)) : Array(Finding)
    list_of_findings = [] of Finding
    list_of_exceptions = load_exceptions(root)
    declaration_by_file = load_declarations(root, list_of_findings)
    declaration_by_post_file = audit_posts_index(root, index, list_of_exceptions, list_of_findings)

    list_of_docs_files(root).each do |relative_path|
      source = File.read(File.join(root, relative_path))
      list_of_findings.concat(audit_markdown(relative_path, source, index, list_of_exceptions))
    end

    # Only posts listed in blog/posts.yml are published; their declarations
    # live in that entry.
    declaration_by_post_file.each do |relative_path, declaration|
      full_path = File.join(root, relative_path)
      next unless File.exists?(full_path)

      list_of_findings.concat(audit_markdown(relative_path, File.read(full_path), index, list_of_exceptions, declaration))
    end

    # Pages without front matter (site_content/, README.md, public/llms.txt)
    # declare their versions in DECLARATIONS_PATH.
    list_of_text_files(root).each do |relative_path|
      source = File.read(File.join(root, relative_path))
      list_of_findings.concat(audit_text(relative_path, source, index, list_of_exceptions, declaration_by_file[relative_path]?))
    end

    list_of_code_files(root).each do |relative_path|
      source = File.read(File.join(root, relative_path))
      list_of_findings.concat(audit_code(relative_path, source, index, list_of_exceptions, declaration_by_file[relative_path]?))
    end

    list_of_findings
  end

  # The release index for the catalog under `root`.
  def index_for(root : String) : ReleaseIndex
    if snapshot = ReleaseCatalog.load?(File.join(root, ReleaseCatalog::PATH))
      CurrentReleases.from_snapshot(snapshot)
    else
      CurrentReleases.from_snapshot(ReleaseCatalog.empty_snapshot)
    end
  end

  # Every tracked version literal in the checked text (declaration lines
  # aside), declared or not. Used to measure how many hardcoded versions
  # remain.
  def inventory(root : String = ".") : Array(Finding)
    list_of_literals = [] of Finding
    list_of_post_files = audit_posts_index(root, index_for(root), [] of VersionLiteralException, [] of Finding).keys
    list_of_paths = list_of_docs_files(root) + list_of_post_files + list_of_text_files(root) + list_of_code_files(root) + ["blog/posts.yml"]
    list_of_paths.each do |relative_path|
      full_path = File.join(root, relative_path)
      next unless File.exists?(full_path)

      File.read(full_path).each_line.with_index(1) do |line, line_number|
        next if DECLARATION_KEY.matches?(line)

        literals_in(line).each { |literal| list_of_literals << Finding.new(relative_path, line_number, literal[:literal], "") }
      end
    end
    list_of_literals
  end

  # Checks a V2 docs page (declaration from its front matter) or a blog post
  # (declaration from its posts.yml entry, passed in).
  def audit_markdown(relative_path : String, source : String, index : ReleaseIndex, list_of_exceptions : Array(VersionLiteralException), declaration : VersionDeclaration? = nil) : Array(Finding)
    list_of_findings = [] of Finding
    list_of_lines = source.lines
    front_matter_end = front_matter_end_line(list_of_lines)
    scope = declaration ? POST_SCOPE : DOCS_SCOPE

    unless declaration
      declaration = VersionDeclaration.new
      if front_matter_end > 0
        begin
          declaration = VersionDeclaration.from_yaml(list_of_lines[1...front_matter_end].join('\n'))
        rescue ex : YAML::ParseException
          list_of_findings << Finding.new(relative_path, 1, "front matter is not valid YAML (#{ex.message})", "Fix the front matter between the --- lines.")
        end
      end
      list_of_findings.concat(audit_declaration(relative_path, 1, declaration))
    end

    audit_lines(relative_path, list_of_lines, declaration, index, list_of_exceptions, list_of_findings, scope, skip_declarations_until: front_matter_end)
    list_of_findings
  end

  # A published page without front matter, declared in DECLARATIONS_PATH.
  def audit_text(relative_path : String, source : String, index : ReleaseIndex, list_of_exceptions : Array(VersionLiteralException), declaration : VersionDeclaration?) : Array(Finding)
    list_of_findings = [] of Finding
    audit_lines(relative_path, source.lines, declaration || VersionDeclaration.new, index, list_of_exceptions, list_of_findings, TEXT_SCOPE, skip_declarations_until: -1)
    list_of_findings
  end

  # Views, controllers, services, helpers and models: tokens or helpers only,
  # unless the file is declared in DECLARATIONS_PATH (the publication build).
  def audit_code(relative_path : String, source : String, index : ReleaseIndex, list_of_exceptions : Array(VersionLiteralException), declaration : VersionDeclaration? = nil) : Array(Finding)
    list_of_findings = [] of Finding
    audit_lines(relative_path, source.lines, declaration, index, list_of_exceptions, list_of_findings, CODE_SCOPE, skip_declarations_until: -1)
    list_of_findings
  end

  # Version literals of tracked projects in one line of text, with where each
  # starts and the project the text ties it to.
  def literals_in(line : String) : Array(NamedTuple(literal: String, begin: Int32, project_key: String?))
    list_of_literals = [] of NamedTuple(literal: String, begin: Int32, project_key: String?)
    segment_begin = 0
    line.scan(CANDIDATE) do |candidate_match|
      literal = candidate_match[0]
      literal_begin = candidate_match.begin
      literal_end = candidate_match.end
      # "Crystal Alpha 1.22.4-incremental-10" and "the beta 2.0.0-beta.10" name
      # the full version after the word, not a shorthand.
      stage_word, _, full_version = literal.partition(' ')
      if tracked?(full_version)
        literal = full_version
        literal_begin += stage_word.size + 1
      end
      standalone = standalone?(line, literal_begin, literal_end)
      if standalone && tracked?(literal)
        # "beta.N" on its own is always Amber's shorthand; a full version is
        # tied to the project named before it.
        canonical = canonical_version(literal)
        project_key = if SHORTHAND.matches?(literal.downcase)
                        "amber"
                      else
                        project_for_literal(line[segment_begin...literal_begin], canonical)
                      end
        # Amber 0.x (2017-2018) is older than anything the catalog tracks.
        project_key = UNTRACKED_PROJECT if project_key == "amber" && project_by_shape(canonical).nil?
        list_of_literals << {literal: literal, begin: literal_begin, project_key: project_key} unless project_key == UNTRACKED_PROJECT
      end
      segment_begin = literal_end
    end
    list_of_literals
  end

  def tracked?(literal : String) : Bool
    canonical = canonical_version(literal)
    SHAPE_BY_PROJECT.each_value.any?(&.matches?(canonical))
  end

  # "v2.0.0-BETA.10", "2.0.0.beta.10" and "beta.10" => "2.0.0-beta.10";
  # "v0.30.0" => "0.30.0".
  def canonical_version(literal : String) : String
    literal.downcase.lchop('v').sub(SHORTHAND, "2.0.0-\\0").sub(PRERELEASE_SUFFIX, "-\\1.\\2")
  end

  # The project whose version shape is unambiguous; nil for 0.x.y, which
  # Grant, Asset Pipeline, Micrate and Gemma share.
  def project_by_shape(canonical : String) : String?
    VERSION_FORM_BY_PROJECT.keys.find { |key| VERSION_FORM_BY_PROJECT[key].own_shape && SHAPE_BY_PROJECT[key].matches?(canonical) }
  end

  # Whether the declaration covers this version for this project. A version
  # declared for one project does not cover the same number next to another
  # project's name.
  def declared?(declaration : VersionDeclaration, project_key : String?, canonical : String) : Bool
    unless project_key
      return declaration.list_of_declared_versions.any? { |version| canonical_version(version) == canonical }
    end

    written_version = declaration.written_for[project_key]?
    return true if written_version && canonical_version(written_version) == canonical

    declaration.list_of_cited_versions.any? do |cited|
      next false unless canonical_version(cited.version) == canonical

      if cited_project = cited.project_key
        cited_project == project_key
      else
        SHAPE_BY_PROJECT[project_key]?.try(&.matches?(canonical))
      end
    end
  end

  def load_exceptions(root : String) : Array(VersionLiteralException)
    path = File.join(root, EXCEPTIONS_PATH)
    return [] of VersionLiteralException unless File.exists?(path)

    Array(VersionLiteralException).from_yaml(File.read(path))
  end

  def load_declarations(root : String, list_of_findings : Array(Finding)) : Hash(String, VersionDeclaration)
    path = File.join(root, DECLARATIONS_PATH)
    return {} of String => VersionDeclaration unless File.exists?(path)

    declaration_by_file = Hash(String, VersionDeclaration).from_yaml(File.read(path))
    declaration_by_file.each do |relative_path, declaration|
      list_of_findings.concat(audit_declaration(DECLARATIONS_PATH, 1, declaration))
      unless File.exists?(File.join(root, relative_path))
        list_of_findings << Finding.new(DECLARATIONS_PATH, 1, %(declares "#{relative_path}", which does not exist), "Remove the entry or fix the path.")
      end
    end
    declaration_by_file
  end

  private def audit_posts_index(root : String, index : ReleaseIndex, list_of_exceptions : Array(VersionLiteralException), list_of_findings : Array(Finding)) : Hash(String, VersionDeclaration)
    declaration_by_post_file = {} of String => VersionDeclaration
    relative_path = "blog/posts.yml"
    full_path = File.join(root, relative_path)
    return declaration_by_post_file unless File.exists?(full_path)

    list_of_lines = File.read(full_path).lines
    entry_start = 0
    (list_of_lines.size + 1).times do |line_index|
      next unless line_index == list_of_lines.size || list_of_lines[line_index].strip == "---"

      list_of_entry_lines = list_of_lines[entry_start...line_index]
      unless list_of_entry_lines.all?(&.strip.empty?)
        entry_yaml = list_of_entry_lines.join('\n')
        declaration = VersionDeclaration.from_yaml(entry_yaml)
        post_file = PostFileEntry.from_yaml(entry_yaml).file
        declaration_by_post_file[post_file] = declaration
        list_of_findings.concat(audit_declaration(relative_path, entry_start + 1, declaration))
        list_of_entry_findings = [] of Finding
        audit_lines(relative_path, list_of_entry_lines, declaration, index, list_of_exceptions, list_of_entry_findings, POST_SCOPE, skip_declarations_until: list_of_entry_lines.size)
        list_of_entry_findings.each do |finding|
          list_of_findings << Finding.new(finding.path, finding.line_number + entry_start, finding.subject, finding.advice)
        end
      end
      entry_start = line_index + 1
    end

    declaration_by_post_file
  end

  private def audit_declaration(relative_path : String, line_number : Int32, declaration : VersionDeclaration) : Array(Finding)
    list_of_findings = [] of Finding
    list_of_project_keys = declaration.written_for.keys + declaration.list_of_cited_versions.compact_map(&.project_key)
    list_of_project_keys.uniq.each do |key|
      next if CurrentReleases::TRACKED_PROJECTS.has_key?(key)

      list_of_findings << Finding.new(relative_path, line_number, %(declaration names unknown project "#{key}"),
        "Use one of: #{CurrentReleases::TRACKED_PROJECTS.keys.join(", ")}.")
    end
    if declaration.written_for.empty? && !declaration.cites.empty?
      list_of_findings << Finding.new(relative_path, line_number, "cites versions but has no written_for",
        "Add written_for: {amber: <the release the text was written for>, ...} next to cites.")
    end
    list_of_findings
  end

  # Checks each line. Lines before `skip_declarations_until` (front matter or a
  # posts.yml entry) that belong to a declaration key are not citations.
  private def audit_lines(relative_path : String, list_of_lines : Array(String), declaration : VersionDeclaration?, index : ReleaseIndex, list_of_exceptions : Array(VersionLiteralException), list_of_findings : Array(Finding), scope : Scope, *, skip_declarations_until : Int32) : Nil
    inside_declaration = false
    prose = ProseMap.new(list_of_lines, first_body_line: skip_declarations_until + 1)

    list_of_lines.each_with_index do |line, line_index|
      line_number = line_index + 1
      if line_index < skip_declarations_until
        if DECLARATION_KEY.matches?(line)
          inside_declaration = true
          next
        end
        if inside_declaration && (line.starts_with?(' ') || line.starts_with?('-'))
          next
        end
        inside_declaration = false
      end

      audit_tokens(relative_path, line_number, line, index, list_of_findings)

      literals_in(line).each do |found|
        literal = found[:literal]
        next if list_of_exceptions.any?(&.covers?(relative_path, line, literal))

        canonical = canonical_version(literal)
        if declaration.nil? || !declared?(declaration, found[:project_key], canonical)
          list_of_findings << Finding.new(relative_path, line_number, subject_for(literal, found[:project_key], declaration, canonical), advice_for(relative_path, literal, found[:project_key], declaration))
          next
        end

        next unless scope.history_sentences
        next if prose.code?(line_index)

        sentence = line.starts_with?("description:") ? line : prose.sentence_at(line_index, found[:begin])
        opening = (scope.opening_paragraph && prose.opening?(line_index)) || line.starts_with?("description:")
        claim = PRESENT_CLAIM.match(sentence)
        next if HISTORY_MARKER.matches?(sentence)
        next unless claim || opening

        reason = claim ? %(claims "#{claim[1]}") : "opens the page"
        list_of_findings << Finding.new(relative_path, line_number, %(declared version "#{literal}" is in a sentence that #{reason} without saying when),
          "Write it as history (\"These steps were verified with Amber CLI 2.0.10\", \"As of beta.10, ...\"), " \
          "or use {{release:KEY}} if the sentence is true of whatever the newest release is.")
      end
    end
  end

  private def audit_tokens(relative_path : String, line_number : Int32, line : String, index : ReleaseIndex, list_of_findings : Array(Finding)) : Nil
    ReleaseTokens.list_of_unresolved_tokens(line, index).each do |token|
      list_of_findings << Finding.new(relative_path, line_number, "unknown release token #{token}",
        "Use {{release:KEY}} or {{release:KEY.FIELD}} with KEY one of #{CurrentReleases::TRACKED_PROJECTS.keys.join(", ")} and FIELD one of #{ReleaseTokens::LIST_OF_FIELDS.join(", ")}, for a project the catalog has a release for.")
    end
    line.scan(TOKEN_LIKE) do |token_match|
      token = token_match[0]
      next if token.starts_with?("{{release:") && !token.each_char.any?(&.whitespace?)

      list_of_findings << Finding.new(relative_path, line_number, "malformed release token #{token}",
        "Write the token with no spaces and in lower case, such as {{release:amber}}; the site publishes anything else as written.")
    end
  end

  private def subject_for(literal : String, project_key : String?, declaration : VersionDeclaration?, canonical : String) : String
    subject = %(version literal "#{literal}")
    return subject unless declaration && project_key && declaration.list_of_declared_versions.any? { |version| canonical_version(version) == canonical }

    "#{subject} is declared for another project, but this line ties it to #{CurrentReleases.label_for(project_key)}"
  end

  private def advice_for(relative_path : String, literal : String, project_key : String?, declaration : VersionDeclaration?) : String
    keys = CurrentReleases::TRACKED_PROJECTS.keys.join(", ")
    cited = project_key ? "#{project_key}:#{canonical_version(literal)}" : canonical_version(literal)
    if declaration
      where = if relative_path.starts_with?("blog/")
                "the post's blog/posts.yml entry"
              elsif relative_path.starts_with?("docs/")
                "the page's front matter"
              else
                "the file's entry in #{DECLARATIONS_PATH}"
              end
      "If it means the current release, write {{release:KEY}} (KEY: #{keys}). " \
      "If it is historical, declare it in #{where}: under written_for (the release the text was written for) or as #{cited} under cites, and write the sentence as history. " \
      "If it is not a tracked project's version, add {file, phrase, reason} to #{EXCEPTIONS_PATH}."
    else
      "Views and code publish versions through current_release(\"KEY\") or ReleaseTokens.resolve(\"{{release:KEY}}\"). " \
      "If it is a fixed historical fact or not a tracked project's version, add {file, phrase, reason} to #{EXCEPTIONS_PATH}, with the phrase quoting the line."
    end
  end

  private def standalone?(line : String, match_begin : Int32, match_end : Int32) : Bool
    if match_begin > 0
      before = line[match_begin - 1]
      return false if before.alphanumeric? || before == '_' || before == '.' || before == '-'
    end
    if match_end < line.size
      after = line[match_end]
      return false if after.alphanumeric? || after == '_' || after == '-'
    end
    true
  end

  # The project a literal belongs to. A tracked name before it decides. An
  # untracked name (Crystal, Mica, SQLite) marks the literal as not ours only
  # when the name sits right before it and the version has the 0.x.y shape
  # that many projects share; a shape only one tracked project uses (a 2.0.0
  # beta, a CLI 2.x.y, an incremental compiler, a Minecart date) is always
  # checked, so "Mica 2.0.0-beta.19 is current" cannot slip through.
  private def project_for_literal(text_before : String, canonical : String) : String?
    named_project = project_named_before(text_before)
    return named_project unless named_project == UNTRACKED_PROJECT

    project_key = project_by_shape(canonical)
    return UNTRACKED_PROJECT if project_key.nil? && untracked_name_right_before?(text_before)

    project_key
  end

  private def untracked_name_right_before?(text_before : String) : Bool
    trimmed_text = text_before.rstrip.rchop("v").rstrip
    trimmed_text = trimmed_text[0, trimmed_text.size - "version".size].rstrip if trimmed_text.downcase.ends_with?("version")
    last_name = nil
    trimmed_text.scan(PROJECT_NAME) do |name_match|
      next unless name_standalone?(trimmed_text, name_match.begin, name_match.end)

      last_name = name_match if name_match.end == trimmed_text.size
    end
    named_match = last_name
    return false unless named_match

    project_for_name(named_match[0]) == UNTRACKED_PROJECT
  end

  # The tracked project named last in the text, UNTRACKED_PROJECT for a
  # project the catalog does not track, or nil when no project is named.
  private def project_named_before(text : String) : String?
    named_project = nil
    text.scan(PROJECT_NAME) do |name_match|
      next unless name_standalone?(text, name_match.begin, name_match.end)

      named_project = project_for_name(name_match[0])
    end
    named_project
  end

  private def name_standalone?(text : String, name_begin : Int32, name_end : Int32) : Bool
    return false if name_begin > 0 && text[name_begin - 1].alphanumeric?
    return false if name_end < text.size && (text[name_end].alphanumeric? || text[name_end] == '_')

    true
  end

  private def project_for_name(name : String) : String
    case name.downcase.tr(" -", "__")
    when "amber_cli", "cli"                   then "amber_cli"
    when "asset_pipeline"                     then "asset_pipeline"
    when "crystal_alpha", "agent_crystal"     then "crystal_alpha"
    when "shards_alpha", "shards", "minecart" then "minecart"
    when "micrate"                            then "micrate"
    when "grant"                              then "grant"
    when "gemma"                              then "gemma"
    when "amber"                              then "amber"
    else                                           UNTRACKED_PROJECT
    end
  end

  private def front_matter_end_line(list_of_lines : Array(String)) : Int32
    return 0 unless list_of_lines.first?.try(&.strip) == "---"

    list_of_lines.each_with_index do |line, line_index|
      return line_index if line_index > 0 && line.strip == "---"
    end
    0
  end

  private def list_of_docs_files(root : String) : Array(String)
    relative_glob(root, ["docs/v2/**/*.md"])
  end

  private def list_of_text_files(root : String) : Array(String)
    relative_glob(root, ["site_content/**/*.md", "site_content/**/*.html", "public/llms.txt", "README.md"])
  end

  private def list_of_code_files(root : String) : Array(String)
    list_of_patterns = ["src/views/**/*.ecr", "src/controllers/**/*.cr", "src/services/**/*.cr", "src/helpers/**/*.cr", "src/models/**/*.cr", "docs/versions.yml", "scripts/build_publication_pages.py"]
    relative_glob(root, list_of_patterns)
  end

  private def relative_glob(root : String, list_of_patterns : Array(String)) : Array(String)
    Dir.glob(list_of_patterns.map { |pattern| File.join(root, pattern) }).sort.map do |full_path|
      Path[full_path].relative_to(root).to_s
    end
  end

  # The prose of a file as paragraphs, so a check can read the whole sentence
  # around a version even when it wraps across lines. Fenced code is marked
  # and left out.
  class ProseMap
    @paragraph_by_line : Array(Int32)
    @line_offset : Array(Int32)
    @list_of_paragraphs = [] of String
    @code_lines = Set(Int32).new
    @opening_paragraph : Int32? = nil
    @chars_by_paragraph = {} of Int32 => Array(Char)

    def initialize(list_of_lines : Array(String), first_body_line : Int32)
      @paragraph_by_line = Array.new(list_of_lines.size, -1)
      @line_offset = Array.new(list_of_lines.size, 0)
      inside_fence = false
      current = String::Builder.new
      current_size = 0
      paragraph_open = false
      seen_heading = false

      list_of_lines.each_with_index do |line, line_index|
        stripped = line.strip
        if stripped.starts_with?("```")
          inside_fence = !inside_fence
          @code_lines << line_index
          next
        end
        if inside_fence
          @code_lines << line_index
          next
        end

        if stripped.empty? || stripped.starts_with?('#') || line_index < first_body_line
          if paragraph_open
            @list_of_paragraphs << current.to_s
            current = String::Builder.new
            current_size = 0
            paragraph_open = false
          end
          seen_heading = true if line_index >= first_body_line && stripped.starts_with?("# ")
          next
        end

        unless paragraph_open
          paragraph_open = true
          @opening_paragraph ||= @list_of_paragraphs.size if seen_heading
        end
        text = stripped.lchop('>').strip
        @paragraph_by_line[line_index] = @list_of_paragraphs.size
        @line_offset[line_index] = current_size - (line.index(text) || 0)
        current << text << ' '
        current_size += text.size + 1
      end
      @list_of_paragraphs << current.to_s if paragraph_open
    end

    def code?(line_index : Int32) : Bool
      @code_lines.includes?(line_index)
    end

    def opening?(line_index : Int32) : Bool
      paragraph = @paragraph_by_line[line_index]
      paragraph >= 0 && paragraph == @opening_paragraph
    end

    # The sentence around a position on a line: from the end of the previous
    # sentence to the end of this one.
    def sentence_at(line_index : Int32, column : Int32) : String
      paragraph_number = @paragraph_by_line[line_index]
      return "" if paragraph_number < 0

      list_of_chars = @chars_by_paragraph[paragraph_number] ||= @list_of_paragraphs[paragraph_number].chars
      position = (@line_offset[line_index] + column).clamp(0, list_of_chars.size)
      sentence_begin = 0
      sentence_end = list_of_chars.size
      list_of_chars.each_with_index do |char, char_index|
        next unless sentence_edge?(list_of_chars, char_index)

        if char_index < position
          sentence_begin = char_index + 1
        else
          sentence_end = char_index + 1
          break
        end
      end
      list_of_chars[sentence_begin...sentence_end].join
    end

    # A full stop, question or exclamation mark before a space ends a
    # sentence. HTML tags and the quotes around a string in a script's data
    # ('a','b') end one too, so text in one element, attribute or string is
    # read on its own.
    private def sentence_edge?(list_of_chars : Array(Char), char_index : Int32) : Bool
      char = list_of_chars[char_index]
      before = char_index > 0 ? list_of_chars[char_index - 1] : ' '
      after = list_of_chars[char_index + 1]? || ' '
      case char
      when '<', '>'      then true
      when '.', '!', '?' then after == ' '
      when '\''          then {',', '[', ']', ':', '('}.includes?(before) || {',', '[', ']', ')'}.includes?(after)
      else                    false
      end
    end
  end
end
