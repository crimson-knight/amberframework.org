require "./homebrew_tap_pin_audit"

# Moves stale Homebrew tap pins to the commits the pin rule names, and the
# page's text with them: each version the old commit installed becomes the
# version the new one installs, the build commit a formula names follows it,
# and `written_on` (with the long form of that date in the page's "verified
# on" sentence) becomes today.
# The `cites:` line keeps its history. CONTRIBUTING.md ("Pinned Homebrew tap
# commits") has the rule; .github/workflows/homebrew-tap-pins-bump.yml opens
# the pull request that carries the result.
module HomebrewTapPinBump
  extend self

  LONG_DATE_FORMAT = "%B %-d, %Y"
  WRITTEN_ON       = /^written_on: (\d{4}-\d{2}-\d{2})$/

  # `list_of_changes` names each rewrite; `list_of_problems` stops the bump.
  record Result, list_of_changes : Array(String), list_of_problems : Array(String)

  def bump(root : String = ".", remote_base : String = "https://github.com", today : Time = Time.utc) : Result
    report = HomebrewTapPinAudit.audit(root, remote_base)
    list_of_problems = report.list_of_problems.dup
    list_of_problems.concat(report.list_of_unreadable_targets)
    report.list_of_comparisons.each do |comparison|
      next unless comparison.delivered_version == "no such formula"

      list_of_problems << "#{comparison.pin.path}:#{comparison.pin.line_number}: #{comparison.pin.tap} no longer has the formula #{comparison.formula}"
    end
    return Result.new([] of String, list_of_problems) unless list_of_problems.empty?

    list_of_moving_pins = report.list_of_comparisons.select(&.stale?).map(&.pin).uniq!
    list_of_changes = [] of String
    list_of_moving_pins.group_by(&.path).each do |path, list_of_page_pins|
      list_of_page_comparisons = report.list_of_comparisons.select { |comparison| list_of_page_pins.includes?(comparison.pin) }
      full_path = File.join(root, path)
      File.write(full_path, rewrite(File.read(full_path), list_of_page_comparisons, today, path, list_of_changes))
    end
    Result.new(list_of_changes, [] of String)
  end

  # The page with each pin moved and the versions, build commits and dates that
  # follow from it.
  def rewrite(page : String, list_of_comparisons : Array(HomebrewTapPinAudit::Comparison), today : Time, path : String, list_of_changes : Array(String)) : String
    list_of_lines = page.lines(chomp: false)
    list_of_comparisons.map(&.pin).uniq!.each do |pin|
      target_commit = list_of_comparisons.find! { |comparison| comparison.pin == pin }.target_commit
      list_of_lines[pin.line_number - 1] = list_of_lines[pin.line_number - 1].sub(pin.commit, target_commit)
      list_of_changes << "#{path}:#{pin.line_number}: #{pin.tap} #{pin.commit[0, 12]} -> #{target_commit[0, 12]}"
    end

    list_of_comparisons.each do |comparison|
      if comparison.stale?
        replace_in_text(list_of_lines, comparison.pinned_version, comparison.delivered_version)
        list_of_changes << "#{path}: #{comparison.formula} #{comparison.pinned_version} -> #{comparison.delivered_version}"
      end
      pinned_build_commit = comparison.pinned_build_commit
      delivered_build_commit = comparison.delivered_build_commit
      if pinned_build_commit && delivered_build_commit && pinned_build_commit != delivered_build_commit
        replace_in_text(list_of_lines, pinned_build_commit, delivered_build_commit)
        list_of_changes << "#{path}: #{comparison.formula} build commit #{pinned_build_commit} -> #{delivered_build_commit}"
      end
    end

    move_written_on(list_of_lines, today, path, list_of_changes)
    list_of_lines.join
  end

  # Replaces `old_text` where it stands as a whole version or commit: not
  # inside a longer number (2.0.250, 2.0.25.1) or a longer word. The `cites:`
  # line records history and keeps its versions.
  def replace_in_text(list_of_lines : Array(String), old_text : String, new_text : String) : Nil
    list_of_lines.map! do |line|
      line.starts_with?("cites:") ? line : replace_whole(line, old_text, new_text)
    end
  end

  def replace_whole(line : String, old_text : String, new_text : String) : String
    String.build do |io|
      position = 0
      while found_at = line.index(old_text, position)
        end_at = found_at + old_text.size
        io << line[position...found_at]
        io << (whole_at?(line, found_at, end_at) ? new_text : old_text)
        position = end_at
      end
      io << line[position..]
    end
  end

  # Whole means: no digit, letter or dot right before it (a `v` prefix is
  # fine, as in v2.0.25), and no digit, letter or `.digit` right after it.
  private def whole_at?(line : String, found_at : Int32, end_at : Int32) : Bool
    before = found_at > 0 ? line[found_at - 1] : nil
    before_previous = found_at > 1 ? line[found_at - 2] : nil
    after = line[end_at]?
    after_next = line[end_at + 1]?
    if before
      return false if before == '.'
      return false if before.alphanumeric? && !(before == 'v' && !(before_previous && before_previous.alphanumeric?))
    end
    if after
      return false if after.alphanumeric?
      return false if after == '.' && after_next && after_next.ascii_number?
    end
    true
  end

  private def move_written_on(list_of_lines : Array(String), today : Time, path : String, list_of_changes : Array(String)) : Nil
    index = list_of_lines.index { |line| WRITTEN_ON.matches?(line.chomp) }
    return unless index
    return unless written_on_match = WRITTEN_ON.match(list_of_lines[index].chomp)

    old_date = Time.parse_utc(written_on_match[1], "%Y-%m-%d")
    new_date_text = today.to_s("%Y-%m-%d")
    return if written_on_match[1] == new_date_text

    list_of_lines[index] = list_of_lines[index].sub(written_on_match[1], new_date_text)
    old_long_date = old_date.to_s(LONG_DATE_FORMAT)
    new_long_date = today.to_s(LONG_DATE_FORMAT)
    # Only the sentence that says when the page was verified follows the date;
    # other sentences with that date are history.
    verified_sentence = "verified on #{old_long_date}"
    list_of_lines.map! { |line| line.gsub(verified_sentence, "verified on #{new_long_date}") }
    list_of_changes << "#{path}: written_on #{written_on_match[1]} -> #{new_date_text}"
  end
end
