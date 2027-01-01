require "date"
require "json"
require "open3"
require "time"
require "rubygems/version"

module LiveReleases
  HOME = "https://amberframework.org/"
  MAX_PAGES = 10
  PROJECTS = {"amber" => "Amber", "amber_cli" => "Amber CLI"}
  VERSION = /2\.\d+\.\d+(?:-(?:alpha|beta|rc|pre|dev)\.\d+(?:\.\d+)*)?/

  def self.read(url)
    args = ["curl", "--fail", "--silent", "--max-time", "30", "--retry", "2"]
    if url.start_with?("https://api.github.com/") && ENV["GITHUB_TOKEN"]
      args += ["-H", "Authorization: Bearer #{ENV.fetch('GITHUB_TOKEN')}"]
    end
    # Append only the final response's Link header, separated from the body.
    response, status = Open3.capture2(*args, "--write-out", "\n%header{link}", url)
    raise "unavailable" unless status.success?
    body, _, links = response.rpartition("\n")
    yield links if block_given?
    body
  end

  def self.check(now: Time.now.utc, &fetch)
    url = HOME
    page = fetch.call(url)
    failures = []
    PROJECTS.each do |repo, label|
      # Only the dated release links count. The replay contains older versions.
      link = %r{href="https://github.com/amberframework/#{repo}/releases/tag/v?(#{VERSION})">\1</a>\s*·\s*(\w+ \d{1,2}, \d{4})}
      match = page.match(link)
      unless match
        return [1, "ERROR: missing or invalid #{label} version on #{HOME}."]
      end
      live = Gem::Version.new(match[1])
      date = Date.strptime(match[2], "%b %d, %Y")
      url = "https://api.github.com/repos/amberframework/#{repo}/releases?per_page=100"
      releases = []
      1.upto(MAX_PAGES) do |number|
        next_url = nil
        body = fetch.call(url) do |links|
          next_url = links[/<([^>]+)>;\s*rel="next"/i, 1]
        end
        entries = JSON.parse(body)
        raise "invalid release page" unless entries.is_a?(Array)
        entries.each do |entry|
          next unless entry.fetch("draft") == false
          version = entry.fetch("tag_name")[/\Av?(#{VERSION})\z/, 1]
          next unless version && entry["published_at"]
          releases << [version, Time.iso8601(entry.fetch("published_at")).utc]
        end
        break unless next_url
        if number == MAX_PAGES
          return [1, "ERROR: #{label} releases exceed the #{MAX_PAGES}-page limit."]
        end
        raise "invalid next link" unless next_url.start_with?("https://api.github.com/")
        url = next_url
      end
      return [1, "ERROR: no published #{label} releases."] if releases.empty?
      # A second release during the grace period cannot hide an overdue one.
      overdue = releases.select { |version, time| Gem::Version.new(version) > live && now > time + 86_400 }
      next if overdue.empty?
      version, time = overdue.max_by(&:last)
      report = "STALE #{label}: live #{match[1]} (#{date}), GitHub #{version} (#{time.iso8601})."
      newest, published = releases.max_by(&:last)
      if published > time && Gem::Version.new(newest) > live
        report << " Newer #{newest} (#{published.iso8601}) is within 24 hours."
      end
      failures << report
    end
    return [0, "OK: Amber and Amber CLI have no overdue releases."] if failures.empty?
    [1, failures.join(" ")]
  rescue RuntimeError, JSON::ParserError, KeyError, TypeError, ArgumentError, NoMethodError
    [1, "ERROR: cannot read #{url}."]
  end
end

if $PROGRAM_NAME == __FILE__
  status, line = LiveReleases.check(&LiveReleases.method(:read))
  puts line
  exit status
end
