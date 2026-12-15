#!/usr/bin/env bash
# Runs the install page's own commands, in page order and in one shell, from
# "1. Install the tools" through "4. See the rules work". Use a throwaway
# machine: the steps install Homebrew packages.
#
#   scripts/homebrew_tap_pins/run_install_page_steps.sh docs/v2/getting-started/installation.md
#
# One command differs from what a reader types: `amber watch` runs in the
# background until /pets/new answers 200.
#
# Then it checks the values the page quotes from what the CLI generates, against
# the app step 2 made: each `# checksum:` after a `grep -A3 '^  NAME:' shard.lock`,
# the Mica `version:` the page lists, and each `commit:` in the upgrade example.
# A tap pin move changes them all; a mismatch names the value to write.
set -euo pipefail

page_path="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
work_folder="$(mktemp -d)"
export server_log="$work_folder/server.log"

answer_one_request() {
  amber watch >"$server_log" 2>&1 &
  local watch_pid=$! status=""
  for _ in $(seq 1 300); do
    status="$(curl --silent --output /dev/null --write-out '%{http_code}' http://127.0.0.1:3000/pets/new || true)"
    [ "$status" = 200 ] && break
    sleep 1
  done
  pkill -P "$watch_pid" 2>/dev/null || true
  kill "$watch_pid" 2>/dev/null || true
  cat "$server_log"
  echo "GET /pets/new answered $status"
  [ "$status" = 200 ]
}
export -f answer_one_request

{
  echo 'set -exuo pipefail'
  awk '
    /^## /       { wanted = ($2 ~ /^[1-4]\.$/) }
    /^```/       { inside = (wanted && $0 == "```bash"); next }
    inside && $0 == "amber watch" { print "answer_one_request"; next }
    inside       { print }
  ' "$page_path"
} >"$work_folder/steps.sh"

# An empty or reshaped page must fail, not pass without running anything.
for required_command in 'brew install amberframework/amber_cli/amber_cli' 'amber new my_app' 'answer_one_request'; do
  grep -qF "$required_command" "$work_folder/steps.sh"
done

cd "$work_folder"
bash steps.sh </dev/null
echo "Install page steps passed on $(uname -sm)"

app_folder="$work_folder/my_app"
mismatches=0
mismatch() {
  echo "::error::$1"
  mismatches=$((mismatches + 1))
}

# FIELD of the shard.lock entry NAME, for example `checksum` or `version`.
lock_field() {
  awk -v name="  $1:" -v field="    $2: " '
    $0 == name { inside = 1; next }
    inside && /^  [^ ]/ { inside = 0 }
    inside && index($0, field) == 1 { print substr($0, length(field) + 1); exit }
  ' "$app_folder/shard.lock"
}

# The `commit:` line under `github: REPOSITORY` in FILE.
commit_under() {
  awk -v repository="$1" '
    $1 == "github:" { current = $2 }
    $1 == "commit:" && current == repository { sub(/^ *commit: */, ""); print; exit }
  ' "$2"
}

while read -r shard_name quoted_checksum; do
  actual_checksum="$(lock_field "$shard_name" checksum)"
  [ "$quoted_checksum" = "$actual_checksum" ] ||
    mismatch "the page quotes $shard_name checksum $quoted_checksum; the generated shard.lock has $actual_checksum"
done < <(sed -n "s/^grep -A3 '^  \([a-z_]*\):' shard.lock *# checksum: \(.*\)$/\1 \2/p" "$page_path")

quoted_mica_version="$(awk '/^  mica:$/ { inside = 1; next } inside && /^    version: / { gsub(/[" ]|version:/, ""); print; exit }' "$page_path")"
actual_mica_version="$(lock_field mica version)"
[ "$quoted_mica_version" = "$actual_mica_version" ] ||
  mismatch "the page lists Mica version \"$quoted_mica_version\"; the generated shard.lock has $actual_mica_version"

awk '/^## Upgrade an existing app$/ { inside = 1 } inside && /^```yaml$/ { block = 1; next } block && /^```$/ { exit } block' "$page_path" >"$work_folder/upgrade.yml"
grep -q 'commit:' "$work_folder/upgrade.yml" || mismatch "the upgrade example lists no commit"
while read -r repository; do
  quoted_commit="$(commit_under "$repository" "$work_folder/upgrade.yml")"
  actual_commit="$(commit_under "$repository" "$app_folder/shard.yml")"
  [ "$quoted_commit" = "$actual_commit" ] ||
    mismatch "the upgrade example pins $repository at '$quoted_commit'; amber new wrote '$actual_commit'"
done < <(awk '$1 == "github:" { print $2 }' "$work_folder/upgrade.yml")

[ "$mismatches" -eq 0 ] || { echo "$mismatches quoted value(s) differ from what the CLI generates"; exit 1; }
echo "Every quoted checksum, the Mica version and the upgrade pins match the generated app"
