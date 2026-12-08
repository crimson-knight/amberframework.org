require "file_utils"

# Finds every Homebrew tap commit a published page pins and says when a page
# would install an older version than the tap delivers today. A commit hash
# hides its version, so the version-reference check cannot see a stale one.
# The rule is documented in CONTRIBUTING.md ("Pinned Homebrew tap commits").
module HomebrewTapPinAudit
  extend self

  # The page that must hold a pin: an audit that finds none there fails
  # instead of passing without having checked anything.
  INSTALL_PAGE_PATH = "docs/v2/getting-started/installation.md"

  INSTALL_PAGE_TAP = "amberframework/amber_cli"

  # Everything the site publishes as text, except the frozen 1.x docs.
  LIST_OF_PUBLISHED_PATTERNS = [
    "README.md", "public/llms.txt", "docs/v2/**/*.md", "blog/**/*.md",
    "site_content/**/*.{md,html}", "src/**/*.{cr,ecr}",
  ]

  # `brew --repo OWNER/NAME` names the tap the next checkout moves.
  TAP_REPOSITORY = /brew --repo(?:sitory)? "?([A-Za-z0-9_-]+\/[A-Za-z0-9_-]+)/
  TAP_CHECKOUT   = /git -C .*checkout .*?([0-9a-f]{40})/

  # The formula's own lines have two spaces; a resource's have more.
  FORMULA_VERSION = /^  version "([^"]+)"/m
  FORMULA_URL     = /^  url "([^"]+)"/m
  URL_VERSION     = /(\d+(?:\.\d+)+)\.(?:tar\.gz|tar\.xz|tgz|zip)\z/

  class Error < Exception
  end

  record Pin, path : String, line_number : Int32, tap : String, commit : String

  # What one formula installs at the pinned commit and at the tap's head.
  record Comparison, pin : Pin, formula : String, pinned_version : String, head_version : String do
    def stale? : Bool
      HomebrewTapPinAudit.older?(pinned_version, head_version)
    end

    def to_s(io : IO) : Nil
      io << pin.path << ':' << pin.line_number << ": " << pin.tap << ' ' << pin.commit[0, 12]
      io << " installs " << formula << ' ' << pinned_version << "; the tap's head delivers " << head_version
    end
  end

  record Report, list_of_comparisons : Array(Comparison), list_of_problems : Array(String)

  # `remote_base` is where taps are cloned from; specs pass a local folder.
  def audit(root : String = ".", remote_base : String = "https://github.com") : Report
    list_of_comparisons = [] of Comparison
    list_of_problems = [] of String
    list_of_pins = pins_under(root, list_of_problems)

    unless list_of_pins.any? { |pin| pin.path == INSTALL_PAGE_PATH && pin.tap == INSTALL_PAGE_TAP }
      list_of_problems << "#{INSTALL_PAGE_PATH}: found no pinned commit of #{INSTALL_PAGE_TAP}"
    end

    list_of_pins.group_by(&.tap).each do |tap, list_of_tap_pins|
      with_tap_clone(tap, remote_base) do |clone_path|
        list_of_tap_pins.each do |pin|
          list_of_comparisons.concat(compare(pin, clone_path))
        rescue error : Error
          list_of_problems << "#{pin.path}:#{pin.line_number}: #{error.message}"
        end
      end
    end

    list_of_comparisons.select(&.stale?).each { |comparison| list_of_problems << comparison.to_s }
    list_of_problems.concat(unnamed_versions(root, list_of_comparisons))
    Report.new(list_of_comparisons, list_of_problems)
  end

  def pins_under(root : String, list_of_problems : Array(String)) : Array(Pin)
    list_of_pins = [] of Pin
    list_of_paths = LIST_OF_PUBLISHED_PATTERNS.flat_map { |pattern| Dir.glob(File.join(root, pattern)) }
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
    list_of_pins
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

  # Compares the numbers in order, so 2.0.9 < 2.0.21 and
  # 1.22.3-incremental-9 < 1.22.3-incremental-10.
  def older?(version : String, other_version : String) : Bool
    (numbers_in(version) <=> numbers_in(other_version)) < 0
  end

  private def numbers_in(version : String) : Array(Int64)
    version.scan(/\d+/).map(&.[0].to_i64)
  end

  # A commit outside the tap's own history (GitHub also serves the commits of
  # its forks) is a problem, and so is a formula the head no longer has.
  private def compare(pin : Pin, clone_path : String) : Array(Comparison)
    unless git?(clone_path, "merge-base", "--is-ancestor", pin.commit, "HEAD")
      raise Error.new("#{pin.commit} is not in the history of #{pin.tap}'s default branch")
    end

    list_of_formula_paths = git(clone_path, "ls-tree", "--name-only", pin.commit, "Formula/").lines.select(&.ends_with?(".rb"))
    raise Error.new("#{pin.tap} has no formula at #{pin.commit}") if list_of_formula_paths.empty?

    list_of_formula_paths.map do |formula_path|
      pinned_version = formula_version(git(clone_path, "show", "#{pin.commit}:#{formula_path}"))
      head_version = formula_version(git(clone_path, "show", "HEAD:#{formula_path}"))
      Comparison.new(pin, File.basename(formula_path, ".rb"), pinned_version, head_version)
    end
  end

  # A page that pins a commit names each version the commit installs, so the
  # text and the hash cannot drift apart.
  private def unnamed_versions(root : String, list_of_comparisons : Array(Comparison)) : Array(String)
    list_of_comparisons.compact_map do |comparison|
      pin = comparison.pin
      version_pattern = /(?:\A|[^0-9.])#{Regex.escape(comparison.pinned_version)}(?:\z|[^0-9.]|\.(?:\z|[^0-9]))/
      next if version_pattern.matches?(File.read(File.join(root, pin.path)))

      "#{pin.path}:#{pin.line_number}: the page never names #{comparison.formula} #{comparison.pinned_version}, which #{pin.commit[0, 12]} installs"
    end
  end

  private def with_tap_clone(tap : String, remote_base : String, & : String ->) : Nil
    owner, tap_name = tap.split('/', 2)
    clone_path = File.join(Dir.tempdir, "homebrew-tap-#{Random::Secure.hex(6)}")
    begin
      git(nil, "clone", "--quiet", "--bare", "#{remote_base}/#{owner}/homebrew-#{tap_name}", clone_path)
      yield clone_path
    ensure
      FileUtils.rm_rf(clone_path)
    end
  end

  private def git(folder : String?, *arguments : String) : String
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
