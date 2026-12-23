# Releasing amberframework.org

The live site runs only from release tags.
Seth Tucker approved this policy on 2026-11-01.

## Who decides

Seth Tucker decides what goes into each release.
Seth Tucker decides when a release is tagged and deployed.
Anyone else who cuts or deploys a release does so with his recorded approval.

## The branches

`master` is where work lands.
`master` is never live.
`release/next` collects the next group of changes.
`release/next` only receives commits that are already on `master`.
Feature branches start from `master` and return to `master` through a pull request.

## Refresh every published version

From the repository root with frozen dependencies installed, Python 3, Ruby,
`crystal-alpha` and a signed-in `gh` (or `GITHUB_TOKEN`), run one command.

```sh
ruby scripts/sync_site_releases.rb
```

The nine-repository publisher verifies published tag commits, refreshes
`config/github_releases.json` and writes the matching immutable bundle,
pointer and health files under `public/release-tracker/`. Unchanged release
content keeps its timestamps. Use this publisher for the full roster.
The older `scripts/sync_github_releases.cr` covers only two repositories.

The catalog supplies live version tokens, dates and links across the home
page, Releases, guides, posts and machine-readable copies. The command
compares the catalog with the three Homebrew formulas. It reads the starter
lock at the released CLI tag and updates the V2 and CLI indexes, Getting
Started, Installation, Beta Support, `amber new`, Migration, Web Template,
the three asset guides and the README declaration. Changes include the
written-for versions and dates, starter examples, source links, six commit
pins and the Amber checksum. A starter may pin an older framework or asset
release. Recorded sessions, benchmarks, the dated migration procedure and
the website's runtime lock keep their original versions.

The install audit and version checker must pass. If a tap is still catching
up, rerun after it publishes. Review the diff and release notes for behavior
changes before merging. The command writes local files and leaves publishing
to the release process below.

The hourly release sync and daily install refresh share
`automation/release-snapshot`. When Actions cannot create the pull request,
follow the comparison link in the notice. The first pending commit starts
the clock. Refreshes preserve that time. At 24 hours the run fails until a
pull request is open. Other publication errors fail immediately.

The daily live check reads the dated release links on the public home page.
It fails for a missing or unreachable page or any newer release public for
more than 24 hours, even when another release just shipped. The failed run
is the alert because the site token cannot write issues in the upstream
repository. Run `ruby scripts/check_live_releases.rb` to reproduce it.

## How a change gets into `master`

Open a pull request against `master`.
CI must pass: specs, the docs checks, the deployment image and its public routes.
A maintainer reviews it and merges it.
Merging to `master` changes nothing on the live site.

## How a change gets into `release/next`

Open a pull request from `master` (or from a branch of chosen `master` commits) into `release/next`.
The pull request lists the changes it brings.
Seth reviews the list and merges it when he wants those changes in the next release.
CI runs on `release/next` after every merge.

## How a release is cut

First, run the macOS workflow manually on the release commit and wait for every macOS job to pass before tagging; the commands below do that (`gh workflow run install-page.yml -R crimson-knight/amberframework.org --ref release/next`, or Actions > Install page > Run workflow, starts the same run by hand).
Pull requests and default-branch pushes skip macOS until our own macOS test VMs take over.

The release is the exact commit that manual run checked, with CI on it green.
The commands record that commit before starting the run, find the run by that commit, and tag that commit, not whatever `release/next` points at when the run ends.
Run them as one script (`bash -e`), so a failed step stops it before anything is tagged:

```sh
set -euo pipefail
git fetch origin
release_commit=$(git rev-parse origin/release/next)
gh workflow run install-page.yml -R crimson-knight/amberframework.org --ref release/next
run_id=""
for attempt in 1 2 3 4 5 6 7 8 9 10 11 12; do   # the run takes a few seconds to be listed
  sleep 10
  run_id=$(gh run list -R crimson-knight/amberframework.org -w install-page.yml -e workflow_dispatch \
    -c "$release_commit" -L 1 --json databaseId -q '.[0].databaseId')
  [ -n "$run_id" ] && break
done
# Still empty after two minutes: release/next moved before the run started. Start again.
test -n "$run_id"
gh run watch "$run_id" -R crimson-knight/amberframework.org --exit-status
git tag -a site-2026.11.1 -m "amberframework.org site-2026.11.1" "$release_commit"
git push origin site-2026.11.1
```

Pushing the tag starts CI for that exact commit.
CI builds the deployment image, runs every check, and exports the site bundle.
CI publishes a GitHub Release named for the tag.
The release holds `amberframework-bundle.tar.gz`, `release-manifest.json` and `SHA256SUMS`.
The release notes state the commit hash, the bundle sha256 and the binary sha256.

## Tag names

A release tag is `site-YYYY.MM.N`, for example `site-2026.11.1`.
`YYYY.MM` is the year and month the release is cut.
`N` starts at 1 each month and goes up by one for each release that month.
A test tag adds a label, for example `site-2026.11.0-test`.
A test tag is published as a prerelease and is deleted after its test.
A release tag never moves and is never reused.
A fix after a release ships as a new tag.

## How deploy works

Deploy from a checkout of this repository with `gh` signed in and the droplet key present.

```sh
scripts/deploy_droplet.sh site-2026.11.1   # deploy exactly this tag
scripts/deploy_droplet.sh                  # deploy the newest release tag
scripts/deploy_droplet.sh --dry-run site-2026.11.1   # select and verify only; change nothing
```

The script accepts only tags; it refuses branch names and commit hashes.
It downloads the tag's GitHub Release.
It checks `SHA256SUMS`, GitHub's asset digest and the manifest against the bundle.
It checks that the manifest names the tag's commit and that CI passed for that commit.
It checks the bundle and the binary again on the server.
It installs the release in `/srv/site/amberframework/releases/<tag>_<sha12>_<time>/`.
It writes the tag into `DEPLOYED_TAG` in that directory.
It moves the `current` link, restarts the service and checks the site through Caddy.
If the site fails that check, the script puts the previous release back.

## How rollback works

Rolling back means redeploying the previous tag.

```sh
scripts/deploy_droplet.sh --rollback             # the release tag just before the one live now
scripts/deploy_droplet.sh site-2026.11.1         # or any earlier tag by name
```

`--rollback` reads `DEPLOYED_TAG` on the server and deploys the release tag before it.
Every rollback goes through the same checks as a deploy.
GitHub Releases keep every tag's bundle, so any past tag can be redeployed.
CI also keeps each tag's bundle as a workflow artifact for 90 days.

## Where things live

The droplet and its services: `agentc-agency-01` (see that server's `SERVER.md`).
The deploy script: `scripts/deploy_droplet.sh`.
The one-time server setup: `scripts/setup_droplet.sh`.
The CI workflow: `.github/workflows/ci.yml`.
