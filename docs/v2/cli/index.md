---
title: "Amber CLI"
section: ""
order: 30
is_section: true
description: "Standalone Amber V2 CLI installation and command reference"
written_for: {amber: 2.0.0-beta.24, amber_cli: 2.0.30}
written_on: 2026-12-23
---

# Amber CLI

Amber CLI `{{release:amber_cli}}` is the standalone project generator, development watcher,
generator suite, database tool, and diagnostics LSP for Amber V2.

```bash
brew tap crimson-knight/agent-crystal
brew tap amberframework/amber_cli
brew trust --formula crimson-knight/agent-crystal/agent-crystal amberframework/amber_cli/minecart amberframework/amber_cli/amber_cli
brew install amberframework/amber_cli/amber_cli
amber --version
minecart --version
```

For taps left at a fixed commit, follow [Update the tools](../getting-started/installation.md#update-the-tools). The formula is
`amber_cli`; the executable is `amber`.

## Supported quick start

**Run from: a parent directory where `my_app/` can be created. Commands after
`cd my_app` run from the generated application root.**

```bash
amber new my_app --type web
cd my_app
minecart install --frozen
amber assets check
amber generate scaffold Pet name:string:required species:string:required adopted:bool
amber database migrate
AMBER_ENV=test amber database migrate
crystal-alpha spec
amber watch
```

## Commands

| Command | Beta status | Purpose |
|---|---|---|
| [`new`](new/) | Supported for web | Create web or preview native apps |
| [`generate`](generate/) | Mixed | Generate core or preview components |
| [`watch`](watch/) | Supported | Rebuild and restart the app |
| `routes` | Supported | List configured routes |
| `pipelines` | Supported | Inspect pipelines |
| `database` | Supported | Migrate, inspect, roll back, redo, and seed the generated database |
| `assets` | Supported | Build or verify the fingerprinted asset manifest |
| `setup:agent` | Available | Configure the bundled diagnostics LSP |

Use `amber --help` and `amber COMMAND --help` for the installed version's exact
syntax.

## Asset commands

Run these from the generated application root.

```bash
amber assets build
amber assets check
```

`build` fingerprints `app/assets/` into `public/assets/` and writes the manifest.
`check` verifies the manifest, emitted bytes, digests, SRI metadata, MIME types,
and precompressed files without changing them. `amber new` performs the first
build, and `amber watch` rebuilds assets before recompiling the application when
authored files change.
