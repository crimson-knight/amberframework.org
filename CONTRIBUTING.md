# Contributing to amberframework.org

Start with the README: it has local development, the verification commands,
and the production boundary. Releases ship only from approved `site-*` tags;
see [RELEASING.md](RELEASING.md).

Every pull request runs the commands in the README's Verification section, and
any change to pages, posts, views or site copy also passes the review checklist
below.

## Version references

A version number written into a page goes stale the day the next release
ships. The site therefore publishes versions from one source, the release
catalog `config/github_releases.json`, which `.github/workflows/sync-releases.yml`
refreshes every hour from the repositories in `config/release_repositories.json`.
`CurrentReleases` (`src/services/current_releases.cr`) resolves the current
release of each project from it, and every page reads from that resolver.

**When the live site changes.** The sync commits the refreshed catalog to
`master`. The deployment image copies `config/` at build time, so production
serves the catalog that was baked into the image it runs: the live site's
current versions change when a new site release is built and deployed, not
hourly. In development, and in any process whose `config/github_releases.json`
is replaced on disk, the resolver notices the file's new modification time and
uses it without a restart. If the file cannot be read, the resolver keeps the
last catalog it read and logs why.

### The rule

1. **"The current release" is never typed.** Wherever text means "the version
   you should install" or "the latest", write a release token (Markdown, front
   matter, `blog/posts.yml`, `SiteContent` strings, `docs/versions.yml`) or call
   the view helper (ECR views).
2. **Every page that names a version declares it.** A page
   states the release of each tool it was written for (`written_for`) and the
   date (`written_on`). The page then shows a strip near the top:
   "Written for Amber 2.0.0-beta.N · Current release 2.0.0-beta.M · What
   changed", or "Written for … (current)" when they match.
3. **Historical versions stay literal, are declared, and read as history.** A
   benchmark run on an older beta, steps verified on one release, or a post
   announcing a release keeps its number. That number must equal a version
   the page declares for the same project in `written_for` or `cites`, and
   the sentence around it says when it held: "These steps were verified with
   Amber CLI 2.0.10", "As of CLI 2.0.6, every generated app included Grant".
   A page states only what was verified: never attach an old release's
   checked properties to "the latest" release.
4. **Views, controllers, services, helpers and models use helpers or tokens
   only.** A fixed historical fact in a view (a benchmark label) goes in the
   exceptions file with its reason.

### Token syntax

| Write | Renders | Example output |
| --- | --- | --- |
| `{{release:KEY}}` | Newest release, no leading "v" | `2.0.0-beta.N` |
| `{{release:KEY.tag}}` | The GitHub tag | `v2.0.0-beta.N` |
| `{{release:KEY.url}}` | The GitHub release page | `https://github.com/amberframework/amber/releases/tag/v2.0.0-beta.N` |
| `{{release:KEY.date}}` | Publication date | `December 4, 2026` |
| `{{release:KEY.stable}}` | Newest release not marked prerelease | `2025.11.25.N` |

`KEY` is one of `amber`, `amber_cli`, `grant`, `asset_pipeline`, `micrate`,
`minecart`, `crystal_alpha`, `gemma` (`CurrentReleases::TRACKED_PROJECTS`). A
key needs at least one release in the catalog; a token the catalog cannot
resolve fails the check.

Tokens resolve at render time everywhere the text is published: the HTML page,
code samples inside it, front matter titles and descriptions, the `.md` and
`.json` copies, the knowledge bundle, and the blog's title and summary. A
synced catalog updates every page without an edit.

Use a token only where the sentence is true of whatever the newest release
is ("The newest Amber CLI release is {{release:amber_cli}}"). A sentence about
what a page's steps install, what a CLI generates, or which release has a
property stays literal and dated.

In ECR views, use the helper, and escape what it returns (the catalog comes
from an outside sync):

```ecr
<% amber_release = current_release("amber") %>
<a href="<%= HTML.escape(amber_release.url) %>"><%= HTML.escape(amber_release.version) %></a>
```

`current_release(KEY)` returns a `CurrentRelease` with `version`, `tag`, `url`,
`published_on`, `published_time`, `stable_version`, `releases_url` and
`compare_url(written_version)`. `release_text("…{{release:KEY}}…")` resolves a
string with tokens.

### The written_for format

Docs pages declare it in front matter:

```yaml
---
title: "Installation"
written_for: {amber: 2.0.0-beta.N, amber_cli: 2.0.N}
written_on: 2026-11-07
cites: [2.0.0-beta.M]
---
```

Blog posts declare it in their `blog/posts.yml` entry, with the same three keys.
Pages without front matter (`site_content/`, `README.md`, `public/llms.txt`,
and the text replacements in `scripts/build_publication_pages.py`) declare it
in `scripts/version_declarations.yml`, keyed by file path.

The `.md` and `.json` copies of a docs page or post, the knowledge bundle and
the MCP `read_doc` result carry the same information as the strip, as a
"Written for Amber 2.0.0-beta.N (current release 2.0.0-beta.M) on November 7,
2026." line (and `written_for`, `written_on` and `written_for_text` fields in
JSON).

- `written_for`: for each tracked project the text names, the release the text
  was written and checked against. The strip compares it with the current
  release and links the GitHub compare view.
- `written_on`: the date the text last changed in substance.
- `cites`: every other version the text names literally, as
  `project:version` (`micrate:0.16.0-beta.1`, `amber:2.0.0-beta.6`). A bare
  version is accepted for any project whose version shape it fits.

A version declared for one project does not cover the same number next to
another project's name: with `written_for: {amber_cli: 2.0.10}`, "Grant
2.0.10" fails. The check ties each version to the last project named before it
on its line (after any earlier version), or to its shape when no project is
named. Versions next to the name of a project the catalog does not track
(Mica, Beryl, Crystal, crystal-pg, crystal-mysql) are not checked, and neither
is Amber 0.x. Versions may be written with or without the leading "v", in any
case, as `2.0.0.beta.N` or `2.0.0-betaN`; `beta.N` on its own always counts as
Amber `2.0.0-beta.N`.

### The check

```sh
crystal-alpha run scripts/check_version_references.cr
crystal-alpha run scripts/check_version_references.cr -- --inventory
```

It runs in the Docker build and in CI, and fails with the file, line, literal
and fix for each of these:

- a version of a tracked project that is neither a token nor declared for
  that project;
- a declared version in a page's opening sentence (the `description` and the
  first paragraph after the `# ` title), or in any sentence that says
  "latest", "current", "currently", "newest", "now", "today" or "Supported web
  path", unless the same sentence marks it as history ("was", "were", "had",
  "as of", "checked", "verified", "written for", "written against", "since",
  "released in", and similar);
- a release token the site cannot resolve, or one written with spaces
  (`{{ release:amber }}`), which would be published raw.

It checks `docs/v2/**/*.md`, the posts listed in `blog/posts.yml` and that
file itself, `site_content/**/*.md` and `*.html` (the sources of `/roadmap`,
`/pioneers`, `/research` and `/pioneers/release-contract`), `README.md`,
`public/llms.txt`, `scripts/build_publication_pages.py`, `docs/versions.yml`,
and `src/views`, `src/controllers`, `src/services`, `src/helpers` and
`src/models`. Frozen 1.x docs, generated evidence under `public/` (release
tracker bundles, benchmark JSON) and the copies the publication build writes
into `public/` are not checked; their sources are. Blog posts skip the
history-sentence rule: a post is dated history by nature.

Tracked version shapes are Amber `2.0.0-beta.N` (and `beta.N`), Amber CLI
`2.x.y`, Grant / Asset Pipeline / Micrate / Gemma `0.x.y`, each with an
optional `-alpha.N`, `-beta.N`, `-rc.N`, `-pre.N` or `-dev.N` suffix, Crystal
Alpha `1.x.y-incremental-N`, and Minecart's date versions. A spec checks every
tag in the catalog against its project's shape, so a new tag shape fails CI
instead of passing unseen. Crystal's own `1.x` releases and Amber `1.x` are not
tracked.

**What the check cannot judge.** The history-sentence rule reads words, not
meaning. A present-tense claim with none of its trigger words in the middle of
a page ("Its `shard.yml` pins Amber 2.0.0-beta.N") passes the check; the
reviewer catches it (see the checklist).

The escape is `scripts/version_literal_exceptions.yml`: each entry names a
file, a `phrase` that must appear on the same line and contains the version,
and a reason. It is for a fixed historical fact in a view or app code, or a
string that only looks like a tracked version. Pages use `written_for` and
`cites` instead. Keep the list short; a reviewer questions every new entry.

`scripts/check_v2_*.sh` read the current versions from the same resolver
through `scripts/version_references/print_current_releases.cr`.

### Pinned Homebrew tap commits

The install page pins Homebrew taps by commit, and a commit hash does not show
its version. The rule: **pin the newest commit of `amberframework/homebrew-amber_cli`
whose formulas have bottles, and the compiler commit it names**
(`COMPILER_TAP_COMMIT` in its `.github/workflows/verify-bottles.yml`).

```sh
crystal-alpha run scripts/check_homebrew_tap_pins.cr
```

The check resolves each pinned commit on a living page to the versions its
formulas install. A pin is stale when those differ from the versions at the
commits the rule names. Formula revisions are not compared. It also fails when a
page never names a version its pin installs, or when a pinned commit has no
bottles or is outside the tap's default branch. Dated posts and the 1.x docs are
not checked.

`.github/workflows/install-page.yml` runs it. A stale pin fails the runs on
`master`, the daily run, manual runs, and pull requests that change a page that
pins a tap, add a pin to one, or change the check. Other pull requests report it
and pass.

Nobody has to notice a stale pin: `.github/workflows/homebrew-tap-pins-bump.yml`
runs every six hours, moves each stale pin by the rule with
`crystal-alpha run scripts/bump_homebrew_tap_pins.cr` (the versions the formulas
install, the build commit `amber-lsp --version` reports, and `written_on` with
its "verified on <long date>" sentence follow; that sentence is matched in any
letter case and across line breaks, and a page whose `written_on` would move
without one stops the bump with a message naming the page and moves nothing),
and opens or updates the pull request from
`automation/homebrew-tap-pins`. It rewrites that branch only when the pins it
would push differ from the branch's, so fixes committed there stay. The same
command fixes a stale pin by hand.

Its pull request runs the page's own commands (steps 1 to 4) on clean macOS and
Linux machines, through a new app that answers one request, and then compares
what the page quotes from the generated app with that app: each
`# checksum:` after `grep -A3 '^  NAME:' shard.lock`, the Mica `version:`, and
each `commit:` in the upgrade example. A mismatch names the value to write. The
page says "verified" only for what that run passed.

### Reviewer checklist for every pull request that touches content

Apply this to every change under `docs/v2/`, `blog/`, `site_content/`,
`src/views/`, `src/services/site_content.cr`, `docs/versions.yml`,
`README.md`, `public/llms.txt`, `scripts/build_publication_pages.py`, or any
controller or helper that emits copy. Report any miss as MAJOR.

- [ ] `crystal-alpha run scripts/check_version_references.cr` passes; paste its
      last line into the review.
- [ ] Every sentence that means "the current release", "the latest", or "the
      version you install" uses a `{{release:KEY}}` token or `current_release`,
      not a number.
- [ ] Every literal version is a historical fact that stays true forever
      ("measured on beta.N", "since 2.0.N"), and it is declared for its
      project in `written_for` or `cites`.
- [ ] Read every sentence that holds a declared literal, including those the
      check passes: it reads as history ("was", "as of", "verified with"),
      never as a present-tense claim ("pins", "generates", "is supported").
      The check cannot judge tense away from its trigger words.
- [ ] Every token sentence is true of whatever the newest release is. Steps,
      pins, benchmark results and checked properties stay tied to the
      release they were verified on.
- [ ] A sentence that ties two projects together ("CLI 2.0.N pins Amber
      2.0.0-beta.M") stays literal: the current CLI does not always pin the
      current framework release. Check the CLI's release notes before turning
      either side into a token.
- [ ] Code samples with a commit SHA keep the literal tag that matches the
      SHA; a token next to a fixed SHA would lie.
- [ ] Each new or substantially changed page or post has `written_for` naming
      the release it was checked against and a fresh `written_on`.
- [ ] Any new entry in `scripts/version_literal_exceptions.yml` has a reason
      that holds for a reader a year from now.
- [ ] The rendered page shows the written-for strip with the right current
      release (open it locally, or read the CI route checks).
