---
title: "Installation"
section: "getting-started"
order: 10
description: "Install released Amber V2 tools on Apple Silicon macOS and Linux, create a web app and upgrade an existing one."
written_for: {amber: 2.0.0-beta.24, amber_cli: 2.0.30, minecart: 2025.11.25.13, grant: 0.32.2, asset_pipeline: 0.44.2, crystal_alpha: 1.22.3-incremental-11}
written_on: 2026-12-23
cites: [0.10.6, 0.2.10, 0.22.0, amber:2.0.0-beta.15, amber:2.0.0-beta.22, amber:2.0.0-beta.23]
---

# Install Amber V2

Start with Homebrew and Git on Apple Silicon macOS or Linux. The released tools
are Amber CLI `{{release:amber_cli}}`, Minecart `{{release:minecart}}` and
Crystal Alpha `{{release:crystal_alpha}}`. The newest framework release is
[Amber `{{release:amber}}`]({{release:amber.url}}).

Already installed the tools? [Update them](#update-the-tools) first.
[Upgrading an existing app](#upgrade-an-existing-app) is a separate step.

## What you get

| Tool | What it does | How it arrives |
|---|---|---|
| `amber` | Generates, runs and migrates apps | Homebrew formula |
| `amber-lsp` | Language server, API lookup and rule checks | Same formula |
| `minecart` | Installs dependencies and verifies their checksums | Dependency of the formula |
| Crystal Alpha (`crystal-alpha`) | Compiles the app, with incremental builds | Dependency of the formula |
| Amber V2 | The framework, its rule pack and its guides | Pinned in each new app |
| Grant | The ORM, tenancy rules and migrations | Pinned in each new app |
| Asset Pipeline | CSS, JavaScript and image assets | Pinned in each new app |
| Mica | XML request bodies | Comes with Amber, opt in to use it |

## 1. Install the tools

**Run from: any folder for the install steps, then your new app's folder from step 3 on.**

Use Homebrew 7 or newer. Trust the three formulas the CLI needs. Homebrew
checks the source and prebuilt packages against their formula SHA-256 hashes.

```bash
brew tap crimson-knight/agent-crystal
brew tap amberframework/amber_cli
brew trust --formula crimson-knight/agent-crystal/agent-crystal amberframework/amber_cli/minecart amberframework/amber_cli/amber_cli
brew install amberframework/amber_cli/amber_cli
```

Compare the results with the releases above. The language server reports the
CLI version alongside its own.

```bash
amber --version
amber-lsp --version
minecart --version
brew list --versions agent-crystal
```

## 2. Create an app

```bash
amber new my_app --type web -y
cd my_app
amber doctor
```

`amber new` pins every dependency, writes a `shard.lock` with SHA-256 checksums,
installs the assistant guides and connects Claude Code and Codex to `amber-lsp`.
SQLite is the default database, and it needs no server. Pass `-d pg` or `-d mysql`
to choose another.

Commit everything it generated, including `shard.lock`, `.minecart-policy.yml`,
`.amber/`, `.claude/` and `.codex/`, so every clone gets the same setup.

`amber doctor` ends with exit 0 when the project is ready. It names the fix for
each item it reports. On a new project it asks you to open it once in Claude Code
and accept the trust prompt. For Codex, trust `.codex/hooks.json`.

## 3. Run it

```bash
amber generate scaffold Pet name:string:required species:string:required adopted:bool
amber database migrate
AMBER_ENV=test amber database migrate
crystal-alpha spec
amber watch
```

Open <http://127.0.0.1:3000/pets/new>.

Teammates who clone the app run one command to install exactly what the lock says:

```bash
minecart install --frozen
```

Use the released Minecart on every machine so the team verifies the same checksums.

## 4. See the rules work

Amber ships its rules with the framework, and they apply with no setup. Print the
rules for your project:

```bash
amber-lsp context
```

Check a file by hand:

```bash
amber-lsp --check src/controllers/pet_controller.cr
```

| Rule | Severity | What it asks for |
|---|---|---|
| `amber/models-inherit-grant` | Error | Models inherit from `Grant::Base` |
| `amber/security-headers-pipe` | Error | `Amber::Pipe::SecurityHeaders` |
| `amber/views-are-ecr` | Error | ECR views |
| `amber/json-perimeter` | Warning | Payloads parsed into `JSON::Serializable` types |
| `amber/narrow-nil` | Warning | `if value = maybe`, or a named error |
| `amber/output-through-log` | Warning | `Log.info { "message" }` |
| `grant/*` | Error or warning | Tenant-scoped queries, when the app uses tenancy |

These sit alongside the built-in checks for controllers, routes, schemas, jobs,
mailers, sockets, file names and type signatures. Turn off a rule or change its
severity in `.amber-lsp.yml`.

Before calling a library method, look it up. The answer comes from the source your
project actually compiles against:

```bash
amber-lsp lookup 'Grant::Base.where'
amber-lsp lookup 'String#split'
```

### In Claude Code and Codex

The generated hooks do this for you. Each session starts with the rules, each
Crystal edit is formatted and checked, and the project builds when the assistant
stops. Each dependency's guides are in `.claude/skills/`.

### In another editor

Point your editor's language server client at the `amber-lsp` command for `.cr`
files; it speaks LSP over standard input and output. It provides diagnostics, hover,
go-to-definition and workspace symbols. It has no autocomplete yet.

## 5. Accept XML with Mica

Amber returns `415` for XML until you opt in. Mica comes with Amber.
Register its XML reader in `config/initializers/request_body_parsers.cr`.

```crystal
require "mica/xml/fields"

{"application/xml", "text/xml"}.each do |media_type|
  Amber::Schema::Parser::ParserRegistry.register_body_parser(media_type) do |body|
    Mica::XML::Fields.read(body)
  end
end
```

## 6. Before production

- Build with `mkdir -p bin && crystal-alpha build src/my_app.cr --release -o bin/my_app`.
- Behind a load balancer or reverse proxy, list it in `server.trusted_proxies`.
  Amber reads the client address and scheme only from listed proxies.
- New apps plug `Amber::Pipe::SecurityHeaders` into the web, static and API
  pipelines. Tune it in the `security_headers` settings section.
- Generate a secret once with `openssl rand -hex 32` and set the same
  `AMBER_SERVER_SECRET_KEY_BASE` on every host and process.
- Set `AMBER_ENV=production` and run `amber database migrate` as a release step.
- Amber V2 is a beta. See [Beta Support](../beta-support/) for which
  generators are release-gated and which are previews.

## Update the tools

If an earlier guide left your taps at fixed commits, run all four commands.
If both already track `main`, run the last two.

```bash
git -C "$(brew --repo crimson-knight/agent-crystal)" checkout main
git -C "$(brew --repo amberframework/amber_cli)" checkout main
brew update
brew upgrade amberframework/amber_cli/amber_cli
```

## Upgrade an existing app

Installing the CLI leaves your app unchanged. **Before migrating or starting
the app**, check any SQLite files written by Grant's own engine, even if you
later changed drivers. Follow the [SQLite upgrade steps](https://github.com/crimson-knight/grant/blob/v0.32.2/docs/migration/check-and-repair-sqlite-files.md).
Read [the migration guide](../../migration-guide/) for the redirect, sign-in
and configuration changes.

The following pins come from [Amber CLI 2.0.30](https://github.com/amberframework/amber_cli/blob/v2.0.30/scripts/pinned_releases.lock.yml).
For an app already on beta.23 with matching companion shards, change just
Amber and run `minecart update amber`. From beta.22, set
`crystal: ">= 1.22.0, < 2.0"` in `shard.yml` and update these entries together.
Keep the rest of your dependencies.

```yaml
dependencies:
  amber:
    github: amberframework/amber
    commit: f8f542f406798c284e12acdf111b27d18887844a # v2.0.0-beta.24
  grant:
    github: crimson-knight/grant
    commit: db6cea351c9b2a7df5821911f035f8bbea3f7ffa # v0.32.2
  asset_pipeline:
    github: amberframework/asset_pipeline
    commit: 40e1f534c3dbc9eb98d4afc86b6e839d5513b8ea # v0.44.2
```

Amber also brings Mica and Beryl. If you list them directly, use these
commits. Only MySQL apps need the last entry.

| Shard | Release | Commit |
|---|---|---|
| Mica | `0.10.6` | `6ca707ab9a78413087b37b6c9863f72c37ccea9c` |
| Beryl | `0.2.10` | `9a21a4b6ec97c81e07bc89ec1089742b19578eb5` |
| `mysql` (crimson-knight/crystal-mysql) | `0.22.0` | `ab5128bfe473618e9c86d6303fbf486d61430e8a` |

For the coordinated update, include `beryl` and `mysql` when listed directly.

```bash
minecart update amber grant asset_pipeline mica
```

For either path, compare the Amber checksum on macOS or Linux with the one
below. Stop if it differs or is absent. Check the other changed entries against
[the CLI release notes](https://github.com/amberframework/amber_cli/blob/v2.0.30/docs/releases/2.0.30.md#pinned-versions).

```bash
grep -A3 '^  amber:' shard.lock   # checksum: sha256-v2:5b5e3a25033e103788ab0fdb2f27704d4221248e705c904597b8d2cd1936c27e
```

```bash
minecart install --frozen
amber setup:agent
crystal-alpha spec
```

Test sign-in and redirects. Commit `shard.yml` and `shard.lock` together.
Since Amber 2.0.0-beta.15, apps that serve HTTPS directly or use mailer
`use_tls` need `require "amber/tls"` after `require "amber"` in `config/application.cr`.
