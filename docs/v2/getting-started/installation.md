---
title: "Installation"
section: "getting-started"
order: 10
description: "Install Amber CLI, Minecart and the Amber V2 rules on Apple Silicon macOS and Linux; steps 1 to 4 verified with Amber CLI 2.0.25 and Amber 2.0.0-beta.21"
written_for: {amber: 2.0.0-beta.21, amber_cli: 2.0.25, minecart: 2025.11.25.10, grant: 0.31.2, asset_pipeline: 0.42.1, crystal_alpha: 1.22.3-incremental-10}
written_on: 2026-12-10
cites: [0.10.3, minecart:2025.11.25.9, amber:2.0.0-beta.15]
---

# Install Amber V2

This page takes a new developer from a bare machine to an Amber V2 app with
checksum-verified dependencies, and with editor and coding-assistant rules active
from the first edit. Steps 1 to 4 were verified on December 10, 2026 with Amber CLI
2.0.25, Amber 2.0.0-beta.21, Minecart 2025.11.25.10 and Crystal Alpha
1.22.3-incremental-10 on macOS 26 (Apple Silicon) and x86-64 Linux, and the tap
commits below install exactly those versions. Older macOS versions build the
tools from source, which takes longer and was not part of that check. The newest
releases are Amber CLI {{release:amber_cli}}, Amber {{release:amber}} and Minecart
{{release:minecart}}; the strip above links to what changed since.

## What you get

| Tool | What it does | How it arrives |
|---|---|---|
| `amber` | Generates, runs and migrates apps | Homebrew formula |
| `amber-lsp` | Language server, API lookup and rule checks | Same formula |
| `minecart` | Installs dependencies and verifies their checksums | Dependency of the formula |
| Crystal Alpha (`crystal-alpha`) | Compiles the app, with incremental builds | Dependency of the formula |
| Amber V2 | The framework, its rule pack and its guides | Pinned in each new app |
| Grant | The ORM and its tenancy rule pack | Pinned in each new app |
| Asset Pipeline | CSS, JavaScript and image assets | Pinned in each new app |
| micrate | Database migrations | Built into `amber database` |
| Mica | XML request bodies | Add it when an app accepts XML |

## 1. Install the tools

**Run from: any folder for the install steps, then your new app's folder from step 3 on.**

You need [Homebrew](https://brew.sh) 7 or newer and Git. This pins both taps, the
compiler's and the CLI's, to reviewed formula commits, so everyone on the team gets
the same versions. Homebrew checks each download against the SHA-256 in its formula:

```bash
brew tap crimson-knight/agent-crystal
brew trust --tap crimson-knight/agent-crystal
compiler_tap_path="$(brew --repo crimson-knight/agent-crystal)"
git -C "$compiler_tap_path" fetch origin
git -C "$compiler_tap_path" checkout --detach 0f9253ae5b38c046ae06eebb09461812cb59d69a

brew tap amberframework/amber_cli
brew trust --tap amberframework/amber_cli
tap_path="$(brew --repo amberframework/amber_cli)"
git -C "$tap_path" fetch origin
git -C "$tap_path" checkout --detach 3514efee814ac622976c8e722f364cc6566f9760
HOMEBREW_NO_AUTO_UPDATE=1 brew install amberframework/amber_cli/amber_cli
```

Check the result:

```bash
amber --version          # Amber CLI v2.0.25
amber-lsp --version      # amber-lsp 1.0.0 (amber_cli 2.0.25, commit c79da832e4b0)
minecart --version       # Minecart 2025.11.25.10
brew list --versions agent-crystal   # agent-crystal 1.22.3-incremental-10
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

On a new app it also prints one `[WARN]`: `amber-lsp` has no fresh API index for
the Mica, Amber and app layers, so `amber-lsp lookup` may answer unknown for those
APIs. The warning quotes the errors `crystal-alpha docs` reports while building
that index, such as `lib/mica/src/mica/hpack/header.cr:19:13 Error: unexpected
token`. Those come from the documentation tool, and your app still builds and runs.
Standard library lookups work, and the warning leaves the exit code at 0.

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

Everyone on the team uses Minecart 2025.11.25.9 or newer; the tap commit above
installs 2025.11.25.10. An older Minecart reports a checksum mismatch on this `shard.lock`.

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

Amber answers XML requests with `415` until an app opts in. Amber already depends on
Mica, so the lock holds it; list it in `shard.yml` at Amber's exact version, because
the app requires it itself:

```yaml
dependencies:
  mica:
    github: amberframework/mica
    version: "0.10.3"
```

```bash
minecart update mica
grep -A3 '^  mica:' shard.lock   # checksum: sha256-v2:ef02311320ba955b07f7f4bde4c606fe32ad48f66f3349fe5bed4c265bf32a79
```

Another version or commit stops the install with a resolution conflict against
Amber's pin. When Amber moves to a new Mica, move this entry with it.

Then register it in `config/initializers/request_body_parsers.cr`:

```crystal
require "mica/xml/fields"

{"application/xml", "text/xml"}.each do |media_type|
  Amber::Schema::Parser::ParserRegistry.register_body_parser(media_type) do |body|
    Mica::XML::Fields.read(body)
  end
end
```

## 6. Before production

- Build with `crystal-alpha build src/my_app.cr --release -o bin/my_app`.
- Behind a load balancer or reverse proxy, list it in `server.trusted_proxies`.
  Amber reads the client address and scheme only from listed proxies.
- New apps plug `Amber::Pipe::SecurityHeaders` into the web, static and API
  pipelines. Tune it in the `security_headers` settings section.
- Set `AMBER_ENV=production` and run `amber database migrate` as a release step.
- Amber V2 is a beta. See [Beta Support](../beta-support/) for which
  generators are release-gated and which are previews.

## Upgrade an existing app

Pin the release commits and move the lock. The example holds the pins that Amber
CLI 2.0.25 wrote into new apps when steps 1 to 4 were verified; use the commits
of the releases you are moving to:

```yaml
dependencies:
  amber:
    github: amberframework/amber
    commit: 19ee27724652306fc28453f621a4110aaa3c56d1 # v2.0.0-beta.21
  grant:
    github: crimson-knight/grant
    commit: 4f8363ecfa22504dafa618554ec7b0a61ce9a5a3 # v0.31.2
  asset_pipeline:
    github: amberframework/asset_pipeline
    commit: 86e3170302421fbb0d9f91a0f570f6940079cb49 # v0.42.1
```

```bash
minecart update amber grant asset_pipeline
grep -A3 '^  amber:' shard.lock   # checksum: sha256-v2:953a523467bd9427ef1cb2545c6d2cc60b2cb5ddb6e12cf8ea4585af7f3203d2
amber setup:agent
```

An app that serves HTTPS itself (`server.ssl`) or sends mail with mailer `use_tls`
adds `require "amber/tls"` right after `require "amber"` in `config/application.cr`.
TLS has been opt-in since Amber 2.0.0-beta.15.

`git-tree:` entries already in your lock keep verifying, and Minecart prints a
notice about them. Since 2025.11.25.9, Minecart stops on a folder in `lib/` that
`shard.lock` does not pin, and names it. Remove that folder and install again.

Then read the release notes of each release you pass, such as
[beta.21](https://github.com/amberframework/amber/blob/v2.0.0-beta.21/RELEASE_NOTES_V2_BETA21.md).
