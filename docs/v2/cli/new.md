---
title: "amber new"
section: "cli"
order: 10
description: "Create the supported Amber V2 beta web application"
written_for: {amber: 2.0.0-beta.26, amber_cli: 2.0.34, grant: 0.32.5, asset_pipeline: 0.44.3}
written_on: 2026-12-26
cites: [amber_cli:2.0.35]
---

# `amber new`

**Run from: any directory; `NAME` controls where the project is created.**

```bash
amber new NAME [options]
```

## Options

| Option | Default | Meaning |
|---|---|---|
| `--type` | `web` | Web is supported. The `native` and `game` types have separate requirements. |
| `-d`, `--database` | `sqlite` | Select `sqlite`, `pg` or `mysql` for the connection and environment URLs |
| `-t`, `--template ecr` | `ecr` | Amber V2 supports ECR only |
| `--tls` | off | Enable direct HTTPS with Amber TLS |
| `--skip-agent-setup` | off | Skip Claude Code and Codex setup |
| `--no-deps` | off | Skip automatic `minecart install` |
| `-y`, `--assume-yes` | off | Disable interactive prompts |

`NAME` may be a simple name, relative path, absolute path, or `.`. For a path,
the final component becomes the project name. Paths containing spaces are
rejected.

```bash
amber new my_app
amber new my_app --type web
amber new projects/admin --type web -d sqlite
amber new /tmp/amber_smoke --type web --no-deps
amber new . --type web
```

The first two commands generate the same web application. Omitting `--type`
is the recommended first run; the explicit form is useful in automation.

## Web template contract

The web app generated with CLI `2.0.34` contained these dependencies and files.

- `amberframework/amber`, pinned to the framework release the CLI was built
  for (`2.0.0-beta.26` in this example)
- Grant `0.32.5` and asset_pipeline `0.44.3` pinned by commit
- SQLite by default, or the selected PostgreSQL/MySQL driver
- `config/database.cr` and typed per-environment database URLs
- Grant-powered database commands in the compiled CLI
- Crystal `>= 1.22.0, < 2.0`
- ECR layout and homepage
- authored CSS, JavaScript, images, fonts, and files under `app/assets/`
- fingerprinted output and a strict manifest under ignored `public/assets/`
- manifest-aware ECR helpers and `amber assets build` and `amber assets check`
- typed development, test, and production YAML
- web, API, and static pipelines plus routes
- homepage request spec and `bin/` build directory
- Gemma for file attachments starting with CLI version `2.0.35`
- no personal Amber fork, moving framework branch, or
  unselected database driver

The database option installs a complete persistence choice. SQLite is the
zero-server first run; PostgreSQL and MySQL require their matching server.

The generator builds the initial manifest before it finishes, including with
`--no-deps`. Authored files belong in source control; generated
`public/assets/` output does not. See the [web template
guide](../guides/web-template/) for the exact file map and ownership boundary.

## After generation

**Run from: the generated application root after `cd my_app`.**

```bash
cd my_app
# Needed only when --no-deps was used:
minecart install
amber assets check
crystal-alpha spec
crystal-alpha build src/my_app.cr -o bin/my_app
amber generate scaffold Pet name:string:required species:string:required adopted:bool
amber database migrate
amber watch
```

Verify `/`, then follow the fingerprinted CSS, JavaScript, image, and font URLs
rendered into the HTML and compiled CSS. Those URLs come from
`public/assets/manifest.json`; a request to an old raw `/css` or `/js` path is
not an asset-manifest verification.

`--type native` remains available for contributors and early adopters, but it
is not part of the Amber V2 beta install/build guarantee. Read the [native
preview guide](../guides/native-preview/) before evaluating it.
