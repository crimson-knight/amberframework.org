require "file_utils"

# Finds every Homebrew tap commit a living page pins and says when the page
# would install another version than Homebrew delivers today. A commit hash
# hides its version, so the version-reference check cannot see a stale one.
#
# The target is the CLI tap's newest commit with bottles and the compiler
# commit it names. A version bump reaches a tap before its bottles do, and a
# compiler release reaches its tap before the CLI is rebuilt on it; neither
# makes a page stale. CONTRIBUTING.md ("Pinned Homebrew tap commits") has the
# rule.
module HomebrewTapPinAudit
  extend self

  # The page that must pin the CLI tap: an audit that finds no pin there fails
  # instead of passing without having checked anything.
  INSTALL_PAGE_PATH = "docs/v2/getting-started/installation.md"

  CLI_TAP      = "amberframework/amber_cli"
  COMPILER_TAP = "crimson-knight/agent-crystal"

  # Where the CLI tap names the compiler commit its bottles are checked with.
  COMPILER_COMMIT_PATH = ".github/workflows/verify-bottles.yml"
  COMPILER_COMMIT      = /^ +COMPILER_TAP_COMMIT: ([0-9a-f]{40})$/m

  # Living pages only: dated posts and the 1.x docs keep the pins they had.
  LIST_OF_LIVING_PATTERNS = [
    "README.md", "public/llms.txt", "docs/v2/**/*.md", "site_content/**/*.{md,html}", "src/**/*.{cr,ecr}",
  ]

  # The files that make up this check.
  LIST_OF_CHECK_PATHS = ["scripts/check_homebrew_tap_pins.cr", "scripts/homebrew_tap_pins/", ".github/workflows/install-page.yml"]

  # `brew --repo OWNER/NAME` names the tap the next checkout moves.
  TAP_REPOSITORY = /brew --repo(?:sitory)? "?([A-Za-z0-9_-]+\/[A-Za-z0-9_-]+)/
  TAP_CHECKOUT   = /git -C .*checkout .*?([0-9a-f]{40})/

  # The formula's own lines have two spaces; a resource's have more.
  FORMULA_VERSION = /^  version "([^"]+)"/m
  FORMULA_URL     = /^  url "([^"]+)"/m
  FORMULA_BOTTLE  = /^  bottle do$/m
  URL_VERSION     = /(\d+(?:\.\d+)+)\.(?:tar\.gz|tar\.xz|tgz|zip)\z/

  class Error < Exception
  end

  record Pin, path : String, line_number : Int32, tap : String, commit : String

  # A formula built from a source archive names the commit its tools report
  # (`amber-lsp --version`), and the page quotes that commit.
  FORMULA_BUILD_COMMIT = /^ +ENV\["[A-Z_]*BUILD_COMMIT"\] = "([0-9a-f]{7,40})"$/m

  # What one formula installs at the pinned commit and at the target commit,
  # and the build commit it names at each, when it names one.
  record Comparison, pin : Pin, formula : String, pinned_version : String, delivered_version : String,
    target_commit : String, pinned_build_commit : String? = nil, delivered_build_commit : String? = nil do
    def stale? : Bool
      pinned_version != delivered_version
    end

    def to_s(io : IO) : Nil
      io << pin.path << ':' << pin.line_number << ": " << pin.tap << ' ' << pin.commit[0, 12]
      io << " installs " << formula << ' ' << pinned_version << "; Homebrew delivers " << delivered_version
    end
  end

  # `list_of_problems` are mistakes in the pages. `list_of_stale_pins` appear
  # when a tap moves, with no change to the site; those whose target could not
  # be read are also in `list_of_unreadable_targets`.
  record Report, list_of_pins : Array(Pin), list_of_comparisons : Array(Comparison), list_of_problems : Array(String),
    list_of_stale_pins : Array(String), list_of_unreadable_targets : Array(String) = [] of String do
    # Whether a change to these files answers for stale pins: it touches a
    # page that pins a tap, or this check.
    def stale_pins_fail_a_change_to?(list_of_changed_paths : Array(String)) : Bool
      list_of_changed_paths.any? do |path|
        list_of_pins.any? { |pin| pin.path == path } || LIST_OF_CHECK_PATHS.any? { |check_path| path.starts_with?(check_path) }
      end
    end
  end

  # `remote_base` is where taps are cloned from; specs pass a local folder.
  def audit(root : String = ".", remote_base : String = "https://github.com") : Report
    list_of_pins, list_of_problems = pins_under(root)
    list_of_comparisons = [] of Comparison
    list_of_stale_pins = [] of String
    list_of_unreadable_targets = [] of String

    unless list_of_pins.any? { |pin| pin.path == INSTALL_PAGE_PATH && pin.tap == CLI_TAP }
      list_of_problems << "#{INSTALL_PAGE_PATH}: found no pinned commit of #{CLI_TAP}"
    end

    with_tap_clones(list_of_pins.map(&.tap).push(CLI_TAP).uniq!, remote_base) do |clone_path_by_tap|
      list_of_pins.each do |pin|
        clone_path = clone_path_by_tap[pin.tap]
        begin
          version_by_formula = pinned_versions(pin, clone_path)
        rescue error : Error
          list_of_problems << "#{pin.path}:#{pin.line_number}: #{error.message}"
          next
        end
        list_of_problems.concat(unnamed_versions(root, pin, version_by_formula))

        begin
          delivered_commit = target_commit(pin.tap, clone_path_by_tap)
          delivered_version_by_formula = versions_at(clone_path, delivered_commit)
          delivered_build_commit_by_formula = build_commits_at(clone_path, delivered_commit)
        rescue error : Error
          list_of_unreadable_targets << "#{pin.path}:#{pin.line_number}: cannot tell what #{pin.tap} delivers: #{error.message}"
          next
        end
        build_commit_by_formula = build_commits_at(clone_path, pin.commit)
        version_by_formula.each do |formula, version|
          list_of_comparisons << Comparison.new(pin, formula, version, delivered_version_by_formula.fetch(formula, "no such formula"),
            delivered_commit, build_commit_by_formula[formula]?, delivered_build_commit_by_formula[formula]?)
        end
      end
    end

    list_of_stale_pins.concat(list_of_unreadable_targets)
    list_of_stale_pins.concat(list_of_comparisons.select(&.stale?).map(&.to_s))
    Report.new(list_of_pins, list_of_comparisons, list_of_problems, list_of_stale_pins, list_of_unreadable_targets)
  end

  # The version a formula installs: its `version` line, or else the version at
  # the end of its source archive's name.
  def formula_version(source : String) : String
    if version_match = FORMULA_VERSION.match(source)
      return version_match[1]
    end
    if (url_match = FORMULA_URL.match(source)) && (archive_match = URL_VERSION.match(url_match[1]))
      return archive_match[1]
    end
    raise Error.new("cannot read the formula's version")
  end

  # The pins on the living pages, and a problem for each checkout whose tap
  # the page does not name.
  private def pins_under(root : String) : {Array(Pin), Array(String)}
    list_of_pins = [] of Pin
    list_of_problems = [] of String
    list_of_paths = LIST_OF_LIVING_PATTERNS.flat_map { |pattern| Dir.glob(File.join(root, pattern)) }
    list_of_paths.sort.each do |full_path|
      relative_path = Path[full_path].relative_to(root).to_s
      tap = nil
      File.read(full_path).each_line.with_index(1) do |line, line_number|
        if repository_match = TAP_REPOSITORY.match(line)
          tap = repository_match[1]
        end
        next unless checkout_match = TAP_CHECKOUT.match(line)

        if tap
          list_of_pins << Pin.new(relative_path, line_number, tap, checkout_match[1])
        else
          list_of_problems << "#{relative_path}:#{line_number}: no `brew --repo OWNER/NAME` line says which tap this checkout pins"
        end
      end
    end
    {list_of_pins, list_of_problems}
  end

  # GitHub also serves the commits of a tap's forks, so a pin must be in the
  # tap's own history. A commit without bottles compiles from source.
  private def pinned_versions(pin : Pin, clone_path : String) : Hash(String, String)
    unless git?(clone_path, "merge-base", "--is-ancestor", pin.commit, "HEAD")
      raise Error.new("#{pin.commit} is not in the history of #{pin.tap}'s default branch")
    end
    raise Error.new("#{pin.tap} #{pin.commit[0, 12]} has no bottles") unless has_bottles?(clone_path, pin.commit)

    versions_at(clone_path, pin.commit)
  end

  # The commit a pin of `tap` is judged against.
  private def target_commit(tap : String, clone_path_by_tap : Hash(String, String)) : String
    return newest_commit_with_bottles(clone_path_by_tap[tap]) unless tap == COMPILER_TAP

    cli_clone_path = clone_path_by_tap[CLI_TAP]
    cli_commit = newest_commit_with_bottles(cli_clone_path)
    workflow = git(cli_clone_path, "show", "#{cli_commit}:#{COMPILER_COMMIT_PATH}")
    if commit_match = COMPILER_COMMIT.match(workflow)
      return commit_match[1]
    end
    raise Error.new("#{COMPILER_COMMIT_PATH} of #{CLI_TAP} names no COMPILER_TAP_COMMIT")
  end

  private def newest_commit_with_bottles(clone_path : String) : String
    list_of_commits = git(clone_path, "rev-list", "--first-parent", "HEAD").lines
    list_of_commits.find { |commit| has_bottles?(clone_path, commit) } || raise Error.new("no commit has bottles")
  end

  # A version bump drops a formula's bottle block; publishing puts it back.
  private def has_bottles?(clone_path : String, commit : String) : Bool
    source_by_formula = formulas_at(clone_path, commit)
    !source_by_formula.empty? && source_by_formula.values.all? { |source| FORMULA_BOTTLE.matches?(source) }
  end

  private def versions_at(clone_path : String, commit : String) : Hash(String, String)
    formulas_at(clone_path, commit).transform_values { |source| formula_version(source) }
  end

  private def build_commits_at(clone_path : String, commit : String) : Hash(String, String)
    build_commit_by_formula = {} of String => String
    formulas_at(clone_path, commit).each do |formula, source|
      if build_commit_match = FORMULA_BUILD_COMMIT.match(source)
        build_commit_by_formula[formula] = build_commit_match[1]
      end
    end
    build_commit_by_formula
  end

  private def formulas_at(clone_path : String, commit : String) : Hash(String, String)
    list_of_paths = git(clone_path, "ls-tree", "--name-only", commit, "Formula/").lines.select(&.ends_with?(".rb"))
    list_of_paths.to_h { |path| {File.basename(path, ".rb"), git(clone_path, "show", "#{commit}:#{path}")} }
  end

  # A page that pins a commit names each version the commit installs, so the
  # text and the hash cannot drift apart.
  private def unnamed_versions(root : String, pin : Pin, version_by_formula : Hash(String, String)) : Array(String)
    page = File.read(File.join(root, pin.path))
    version_by_formula.compact_map do |formula, version|
      next if /(?:\A|[^0-9.])#{Regex.escape(version)}(?:\z|[^0-9.]|\.(?:\z|[^0-9]))/.matches?(page)

      "#{pin.path}:#{pin.line_number}: the page never names #{formula} #{version}, which #{pin.commit[0, 12]} installs"
    end
  end

  private def with_tap_clones(list_of_taps : Array(String), remote_base : String, & : Hash(String, String) ->) : Nil
    folder = File.join(Dir.tempdir, "homebrew-taps-#{Random::Secure.hex(6)}")
    Dir.mkdir(folder)
    begin
      clone_path_by_tap = list_of_taps.to_h do |tap|
        owner, tap_name = tap.split('/', 2)
        clone_path = File.join(folder, "#{owner}-#{tap_name}")
        git(folder, "clone", "--quiet", "--bare", "#{remote_base}/#{owner}/homebrew-#{tap_name}", clone_path)
        {tap, clone_path}
      end
      yield clone_path_by_tap
    ensure
      FileUtils.rm_rf(folder)
    end
  end

  private def git(folder : String, *arguments : String) : String
    output = IO::Memory.new
    problem = IO::Memory.new
    status = Process.run("git", arguments.to_a, chdir: folder, output: output, error: problem)
    raise Error.new("git #{arguments.join(' ')} failed: #{problem.to_s.strip}") unless status.success?

    output.to_s
  end

  private def git?(folder : String, *arguments : String) : Bool
    Process.run("git", arguments.to_a, chdir: folder).success?
  end
end
