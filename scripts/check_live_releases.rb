require "date"
require "json"
require "open3"
require "time"
require "rubygems/version"

module LiveReleases
  HOME = "https://amberframework.org/"
  PROJECTS = {"amber" => "Amber", "amber_cli" => "Amber CLI"}
  VERSION = /2\.\d+\.\d+(?:-(?:alpha|beta|rc|pre|dev)\.\d+)?/

  def self.read(url)
    args = ["curl", "--fail", "--silent", "--max-time", "30", "--retry", "2"]
    if url.start_with?("https://api.github.com/") && ENV["GITHUB_TOKEN"]
      args += ["-H", "Authorization: Bearer #{ENV.fetch('GITHUB_TOKEN')}"]
    end
    body, status = Open3.capture2(*args, url)
    raise "unavailable" unless status.success?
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
      releases = JSON.parse(fetch.call(url)).filter_map do |entry|
        next unless entry.fetch("draft") == false
        version = entry.fetch("tag_name")[/\Av?(#{VERSION})\z/, 1]
        next unless version && entry["published_at"]
        [version, Time.iso8601(entry.fetch("published_at")).utc]
      end
      return [1, "ERROR: no published #{label} releases."] if releases.empty?
      # A second release during the grace period cannot hide an overdue one.
      overdue = releases.select { |version, time| Gem::Version.new(version) > live && now.to_i - time.to_i > 86_400 }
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
