require_relative "check_toolchain_snapshot"

digest = "a" * 64
packages = {["libstdc++-13-dev", "1:2.3~1"] => digest}
pin = "libstdc++-13-dev 1:2.3~1 #{digest}"
ToolchainSnapshot.check_lock(pin, packages)
{
  "" => "Empty toolchain lock",
  pin.chop => "Invalid package pin: #{pin.chop}",
  pin.sub("~1", "~2") => "Missing package: libstdc++-13-dev=1:2.3~2",
  pin.chop + "b" => "SHA256 mismatch: libstdc++-13-dev=1:2.3~1"
}.each do |lock, expected|
  begin
    ToolchainSnapshot.check_lock(lock, packages)
  rescue RuntimeError => error
    raise unless error.message == expected
    next
  end
  abort "Accepted invalid lock: #{lock}"
end
puts "Snapshot lock passed one valid and four refusal cases"
