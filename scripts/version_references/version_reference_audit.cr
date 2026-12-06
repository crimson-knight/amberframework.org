require "yaml"
require "../../src/models/version_declaration"
require "../../src/services/release_tokens"

# Finds version literals of tracked projects that the site would publish
# without knowing whether they are current. A version on a V2 docs page or a
# blog post must be a `{{release:KEY}}` token or a version the page declares in
# `written_for` / `cites`. Views, controllers, services, helpers and models use
# `current_release(KEY)` or tokens only. The rule, the syntax and the escape
# file are documented in CONTRIBUTING.md ("Version references").
module VersionReferenceAudit
  extend self

  EXCEPTIONS_PATH = "scripts/version_literal_exceptions.yml"

  # A version-shaped run of text. Which runs belong to a tracked project is
  # decided by TRACKED_SHAPES; boundaries are checked in code so the pattern
  # stays free of lookaround (the Mica regex engine has none).
  CANDIDATE = /v?\d+(?:\.\d+)+(?:-(?:alpha|beta|rc)\.\d+|-incremental-\d+)?|(?:alpha|beta|rc)\.\d+/

  # Version shapes of the tracked projects in the release catalog:
  # Amber 2.0.0-beta.N (and the "beta.N" shorthand), Amber CLI 2.x.y,
  # Grant / Asset Pipeline / Micrate 0.x.y, Crystal Alpha 1.x.y-incremental-N,
  # and Minecart's date versions. Crystal's own 1.x releases and Amber 1.x are
  # not tracked by the catalog and are not checked.
  TRACKED_SHAPES = [
    /\Av?2\.0\.0-(?:alpha|beta|rc)\.\d+\z/,
    /\A(?:alpha|beta|rc)\.\d+\z/,
    /\Av?\d+\.\d+\.\d+-incremental-\d+\z/,
    /\Av?20\d\d\.\d+\.\d+\.\d+\z/,
    /\Av?2\.\d+\.\d+\z/,
    /\Av?0\.\d+\.\d+\z/,
  ]

  SHORTHAND = /\A(?:alpha|beta|rc)\.\d+\z/

  # Front-matter and posts.yml keys that declare versions rather than cite them.
  DECLARATION_KEY = /\A(?:written_for|written_on|cites):/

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

  struct VersionLiteralException
    include YAML::Serializable

    getter file : String
    getter literal : String
    getter reason : String
  end

  # One blog/posts.yml entry: the post file it describes.
  struct PostFileEntry
    include YAML::Serializable

    getter file : String = ""
  end

  def audit(root : String = ".", index : ReleaseIndex = CurrentReleases.current) : Array(Finding)
    list_of_findings = [] of Finding
    list_of_exceptions = load_exceptions(root)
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

    list_of_code_files(root).each do |relative_path|
      source = File.read(File.join(root, relative_path))
      list_of_findings.concat(audit_code(relative_path, source, index, list_of_exceptions))
    end

    list_of_findings
  end

  # Every tracked version literal in the checked text (declaration lines aside),
  # declared or not. Used
  # to measure how many hardcoded versions remain.
  def inventory(root : String = ".") : Array(Finding)
    list_of_literals = [] of Finding
    list_of_post_files = audit_posts_index(root, CurrentReleases.current, [] of VersionLiteralException, [] of Finding).keys
    (list_of_docs_files(root) + list_of_post_files + list_of_code_files(root) + ["blog/posts.yml"]).each do |relative_path|
      full_path = File.join(root, relative_path)
      next unless File.exists?(full_path)

      File.read(full_path).each_line.with_index(1) do |line, line_number|
        next if DECLARATION_KEY.matches?(line)

        literals_in(line).each { |literal| list_of_literals << Finding.new(relative_path, line_number, literal, "") }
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

    audit_lines(relative_path, list_of_lines, declaration, index, list_of_exceptions, list_of_findings, skip_declarations_until: front_matter_end)
    list_of_findings
  end

  # Views, controllers, services, helpers and models: tokens or helpers only.
  def audit_code(relative_path : String, source : String, index : ReleaseIndex, list_of_exceptions : Array(VersionLiteralException)) : Array(Finding)
    list_of_findings = [] of Finding
    audit_lines(relative_path, source.lines, nil, index, list_of_exceptions, list_of_findings, skip_declarations_until: -1)
    list_of_findings
  end

  # Version literals of tracked projects in one line of text.
  def literals_in(line : String) : Array(String)
    list_of_literals = [] of String
    line.scan(CANDIDATE) do |candidate_match|
      literal = candidate_match[0]
      next unless TRACKED_SHAPES.any?(&.matches?(literal))
      next unless standalone?(line, candidate_match.begin, candidate_match.end)

      list_of_literals << literal
    end
    list_of_literals
  end

  # "v2.0.0-beta.10" and "beta.10" => "2.0.0-beta.10"; "v0.30.0" => "0.30.0".
  def canonical_version(literal : String) : String
    bare_literal = literal.lchop('v')
    SHORTHAND.matches?(bare_literal) ? "2.0.0-#{bare_literal}" : bare_literal
  end

  def load_exceptions(root : String) : Array(VersionLiteralException)
    path = File.join(root, EXCEPTIONS_PATH)
    return [] of VersionLiteralException unless File.exists?(path)

    Array(VersionLiteralException).from_yaml(File.read(path))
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
        audit_lines(relative_path, list_of_entry_lines, declaration, index, list_of_exceptions, list_of_entry_findings, skip_declarations_until: list_of_entry_lines.size)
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
    declaration.written_for.each_key do |key|
      next if CurrentReleases::TRACKED_PROJECTS.has_key?(key)

      list_of_findings << Finding.new(relative_path, line_number, %(written_for names unknown project "#{key}"),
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
  private def audit_lines(relative_path : String, list_of_lines : Array(String), declaration : VersionDeclaration?, index : ReleaseIndex, list_of_exceptions : Array(VersionLiteralException), list_of_findings : Array(Finding), *, skip_declarations_until : Int32) : Nil
    list_of_declared_versions = declaration.try(&.list_of_declared_versions) || Set(String).new
    inside_declaration = false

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

      ReleaseTokens.list_of_unresolved_tokens(line, index).each do |token|
        list_of_findings << Finding.new(relative_path, line_number, "unknown release token #{token}",
          "Use {{release:KEY}} or {{release:KEY.FIELD}} with KEY one of #{CurrentReleases::TRACKED_PROJECTS.keys.join(", ")} and FIELD one of #{ReleaseTokens::LIST_OF_FIELDS.join(", ")}, for a project the catalog has a release for.")
      end

      literals_in(line).each do |literal|
        next if list_of_declared_versions.includes?(canonical_version(literal))
        next if excepted?(list_of_exceptions, relative_path, literal)

        list_of_findings << Finding.new(relative_path, line_number, %(version literal "#{literal}"), advice_for(relative_path, literal, declaration))
      end
    end
  end

  private def advice_for(relative_path : String, literal : String, declaration : VersionDeclaration?) : String
    if declaration
      where = relative_path.starts_with?("blog/") ? "the post's blog/posts.yml entry" : "the page's front matter"
      "If it means the current release, write {{release:KEY}} (KEY: #{CurrentReleases::TRACKED_PROJECTS.keys.join(", ")}). " \
      "If it is historical, declare #{canonical_version(literal)} in #{where}: under written_for (the release the text was written for) or cites (another version the text names). " \
      "If it is not a tracked project's version, add {file, literal, reason} to #{EXCEPTIONS_PATH}."
    else
      "Views and code publish versions through current_release(\"KEY\") or ReleaseTokens.resolve(\"{{release:KEY}}\"). " \
      "If it is a fixed historical fact or not a tracked project's version, add {file, literal, reason} to #{EXCEPTIONS_PATH}."
    end
  end

  private def excepted?(list_of_exceptions : Array(VersionLiteralException), relative_path : String, literal : String) : Bool
    list_of_exceptions.any? do |exception|
      exception.file == relative_path && (exception.literal == literal || canonical_version(exception.literal) == canonical_version(literal))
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

  private def list_of_code_files(root : String) : Array(String)
    list_of_patterns = ["src/views/**/*.ecr", "src/controllers/**/*.cr", "src/services/**/*.cr", "src/helpers/**/*.cr", "src/models/**/*.cr", "docs/versions.yml"]
    relative_glob(root, list_of_patterns)
  end

  private def relative_glob(root : String, list_of_patterns : Array(String)) : Array(String)
    Dir.glob(list_of_patterns.map { |pattern| File.join(root, pattern) }).sort.map do |full_path|
      Path[full_path].relative_to(root).to_s
    end
  end
end
