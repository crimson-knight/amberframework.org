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

### The rule

1. **"The current release" is never typed.** Wherever text means "the version
   you should install" or "the latest", write a release token (Markdown, front
   matter, `blog/posts.yml`, `SiteContent` strings, `docs/versions.yml`) or call
   the view helper (ECR views).
2. **Every docs page and blog post that names a version declares it.** A page
   states the release of each tool it was written for (`written_for`) and the
   date (`written_on`). The page then shows a strip near the top:
   "Written for Amber 2.0.0-beta.N · Current release 2.0.0-beta.M · What
   changed", or "Written for … (current)" when they match.
3. **Historical versions stay literal, and are declared.** A benchmark run on
   an older beta, or a post announcing a release, keeps its number. That number
   must equal a version in the page's `written_for` or `cites`.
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

In ECR views, use the helper:

```ecr
<% amber_release = current_release("amber") %>
<a href="<%= amber_release.url %>"><%= amber_release.version %></a>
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

- `written_for`: for each tracked project the text names, the release the text
  was written and checked against. The strip compares it with the current
  release and links the GitHub compare view.
- `written_on`: the date the text last changed in substance.
- `cites`: every other version the text names literally: older releases it
  discusses, and versions of tools the catalog does not track (a Mica release,
  a Crystal version constraint).

Versions may be written with or without the leading "v", and `beta.N` counts
as `2.0.0-beta.N`.

### The check

```sh
crystal-alpha run scripts/check_version_references.cr
crystal-alpha run scripts/check_version_references.cr -- --inventory
```

It runs in the Docker build and in CI, and fails with the file, line, literal
and fix for each version of a tracked project that is neither a token nor
declared. It checks `docs/v2/**/*.md`, the posts listed in `blog/posts.yml`
and that file itself, `docs/versions.yml`, and `src/views`, `src/controllers`,
`src/services`, `src/helpers` and `src/models`. Frozen 1.x docs are not
checked. Tracked version shapes are Amber `2.0.0-beta.N` (and `beta.N`), Amber
CLI `2.x.y`, Grant / Asset Pipeline / Micrate `0.x.y`, Crystal Alpha
`1.x.y-incremental-N`, and Minecart's date versions. Crystal's own `1.x`
releases and Amber `1.x` are not tracked.

The escape is `scripts/version_literal_exceptions.yml`: one entry per file and
literal, each with a reason. It is for a fixed historical fact in a view or
app code, or a string that only looks like a tracked version. Docs pages and
posts use `cites` instead. Keep the list short; a reviewer questions every new
entry.

`scripts/check_v2_*.sh` read the current versions from the same resolver
through `scripts/version_references/print_current_releases.cr`.

### Reviewer checklist for every pull request that touches content

Apply this to every change under `docs/v2/`, `blog/`, `src/views/`,
`src/services/site_content.cr`, `docs/versions.yml`, or any controller or
helper that emits copy.

- [ ] `crystal-alpha run scripts/check_version_references.cr` passes; paste its
      last line into the review.
- [ ] Every sentence that means "the current release", "the latest", or "the
      version you install" uses a `{{release:KEY}}` token or `current_release`,
      not a number.
- [ ] Every literal version is a historical fact that stays true forever
      ("measured on beta.N", "since 2.0.N"), and it is declared in
      `written_for` or `cites`.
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
