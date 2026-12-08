#!/usr/bin/env bash
# Runs the install page's own commands, in page order and in one shell, from
# "1. Install the tools" through "4. See the rules work". Use a throwaway
# machine: the steps install Homebrew packages.
#
#   scripts/homebrew_tap_pins/run_install_page_steps.sh docs/v2/getting-started/installation.md
#
# Two commands differ from what a reader types. `amber watch` runs in the
# background until /pets/new answers 200. `amber doctor` exits 1 until a person
# accepts the assistants' trust prompts, so its exit status is printed.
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
    inside && $0 == "amber watch"  { print "answer_one_request"; next }
    inside && $0 == "amber doctor" { print "amber doctor || echo \"amber doctor exit $?\""; next }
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
