#!/usr/bin/env bash
# Run the numbered sections of Getting Started, then Installation, in one shell.
# Use a throwaway machine. The steps install Homebrew packages.
#
#   scripts/install_page/run_install_page_steps.sh docs/v2/getting-started/installation.md
#
# Keep the watcher running for the second terminal's checks.
set -euo pipefail

page_path="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
first_app="$(dirname "$page_path")/index.md"
work_folder="$(mktemp -d)"
trap 'rm -rf -- "$work_folder"' EXIT
export server_log="$work_folder/server.log"

stop_watch() {
  [ -n "${watch_pid:-}" ] || return 0
  pkill -P "$watch_pid" 2>/dev/null || true
  kill "$watch_pid" 2>/dev/null || true
  wait "$watch_pid" 2>/dev/null || true
  watch_pid=""
  cat "$server_log"
}

start_watch() {
  local route="$1" status=""
  shift
  "$@" >"$server_log" 2>&1 &
  watch_pid=$!
  for _ in $(seq 1 300); do
    kill -0 "$watch_pid" 2>/dev/null || break
    status="$(curl --silent --max-time 3 --output "$server_log.html" --write-out '%{http_code}' "http://127.0.0.1:3000$route" || true)"
    [ "$status" = 200 ] && break
    sleep 1
  done
  echo "GET $route answered $status"
  [ "$status" = 200 ] || return 1
  local expected='Your new idea'
  if [ "$route" = /pets/new ]; then expected='action="/pets"'; fi
  grep -Fq "$expected" "$server_log.html" || { echo "Unexpected page at $route" >&2; return 1; }
}
export -f start_watch stop_watch

{
  echo 'set -exuo pipefail'
  echo 'trap stop_watch EXIT'
  awk '
    /^## / {
      if (watching) { print "stop_watch"; watching = 0 }
      wanted = ($2 ~ /^[1-4]\.$/)
      route = ($2 == "2." ? "/" : "/pets/new")
    }
    /^```/       { inside = (wanted && $0 == "```bash"); next }
    inside && $0 == "amber watch" { print "start_watch", route, $0; watching = 1; next }
    inside && $0 == "git add -- ." { print "test -d .git" }
    inside && $0 == "minecart install --frozen" {
      print "git clone --quiet --no-local . ../clone"
      print "(cd ../clone && " $0 ")"
      next
    }
    inside       { print }
  ' "$first_app" "$page_path"
} >"$work_folder/steps.sh"

# An empty or reshaped page must fail, not pass without running anything.
for required_command in 'brew trust --formula' 'brew install amberframework/amber_cli/amber_cli' \
    'amber new my_app --type web -y' 'amber assets check' 'start_watch / amber watch' \
    'crystal-alpha spec' 'crystal-alpha build src/my_app.cr -o bin/my_app' 'git commit' \
    'minecart install --frozen' 'AMBER_ENV=test amber database migrate' 'start_watch /pets/new amber watch' \
    'amber doctor' 'amber-lsp --check'; do
  grep -qF "$required_command" "$work_folder/steps.sh" || { echo "Missing step: $required_command" >&2; exit 1; }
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

awk '/^## Upgrade an existing app$/ { inside = 1 } inside && /^```yaml$/ { block = 1; next } block && /^```$/ { exit } block' "$page_path" >"$work_folder/upgrade.yml"
grep -q 'commit:' "$work_folder/upgrade.yml" || mismatch "the upgrade example lists no commit"
while read -r repository; do
  quoted_commit="$(commit_under "$repository" "$work_folder/upgrade.yml")"
  actual_commit="$(commit_under "$repository" "$app_folder/shard.yml")"
  [ "$quoted_commit" = "$actual_commit" ] ||
    mismatch "the upgrade example pins $repository at '$quoted_commit'; amber new wrote '$actual_commit'"
done < <(awk '$1 == "github:" { print $2 }' "$work_folder/upgrade.yml")

[ "$mismatches" -eq 0 ] || { echo "$mismatches quoted value(s) differ from what the CLI generates"; exit 1; }
echo "Every quoted checksum and the upgrade pins match the generated app"
