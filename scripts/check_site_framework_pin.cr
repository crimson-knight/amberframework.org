require "./site_framework_pin"

approved = begin
  SiteFrameworkPin.reviewed?(File.read("shard.yml"), File.read("shard.lock"))
rescue File::Error
  false
end

unless approved
  STDERR.puts "The site requires a reviewed Amber commit and its matching lock."
  exit 1
end
