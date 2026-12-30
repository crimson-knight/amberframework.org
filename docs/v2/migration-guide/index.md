---
title: "Migration Guide"
section: ""
order: 80
is_section: true
description: "Update an Amber V2 app or migrate an existing 1.x application to the web-framework core"
written_for: {amber: 2.0.0-beta.26, amber_cli: 2.0.34, grant: 0.32.5, asset_pipeline: 0.44.3}
written_on: 2026-12-29
cites: [amber_cli:2.0.35, amber:2.0.0-beta.26, amber_cli:2.0.33, grant:0.32.5, asset_pipeline:0.44.3, amber_cli:2.0.19, amber_cli:2.0.30, amber_cli:2.0.31, amber:2.0.0-beta.22, amber:2.0.0-beta.23, amber_cli:2.0.29, amber:2.0.0-beta.24, amber:2.0.0-beta.25, grant:0.32.2, grant:0.32.4, grant:0.27.0, 0.10.6, 0.2.10, 0.22.0, 0.15.0]
---

# Migration Guide

The newest releases are [Amber `{{release:amber}}`]({{release:amber.url}}) and
[Amber CLI `{{release:amber_cli}}`]({{release:amber_cli.url}}). Updating the CLI
leaves your app and its lockfile unchanged. For a 1.x app, start with
[the direct upgrade](#try-the-direct-upgrade-first).

## From beta.24 or beta.25 to beta.26

[Amber beta.26](https://github.com/amberframework/amber/releases/tag/v2.0.0-beta.26)
fixed a security issue in cookie sessions, and
[beta.25](https://github.com/amberframework/amber/releases/tag/v2.0.0-beta.25)
fixed three more: error pages, schemas that inherit from another schema, and
`link_back`. Both kept the compiler and configuration of beta.24.

1. **Protect SQLite data first.** This step is for an app whose
   `config/database.cr` requires `grant/adapter/sqlite/grant_engine`, and for
   any file that engine wrote and you still use. That includes a file that
   `amber database` of CLI `2.0.19` through `2.0.30` opened, also in an app on
   C SQLite. Stop every program that uses the file, with its workers and
   scheduled jobs, and keep them stopped until step 6.
   Grant `0.27.0` through `0.32.2` can damage the file and lose saved rows when
   two programs, processes or threads use it at the same moment. Copy and check
   each database as in step 2 of the
   [CLI 2.0.31 notes](https://github.com/amberframework/amber_cli/blob/v2.0.31/docs/releases/2.0.31.md#upgrade-an-app-generated-with-amber-cli-2030).
   If you repair a copy, put it in place as in step 5 of those notes before you
   start anything.
2. **Upgrade the CLI** on every machine that runs `amber database`, also in
   deploy scripts and images:
   [update the tools](/docs/v2/getting-started/installation#update-the-tools).
   The `amber database` commands of CLI `2.0.19` through `2.0.30` can damage a
   SQLite file beside a running app, also when the app uses C SQLite.
3. **Read what can change for your code:**
   - the [beta.25 upgrade notes](https://github.com/amberframework/amber/blob/v2.0.0-beta.25/RELEASE_NOTES_V2_BETA25.md#upgrade-notes),
     unless your app is on beta.25 already: inherited schemas, request body
     parsers of your own, error pages and `link_back`
   - the [beta.26 upgrade notes](https://github.com/amberframework/amber/blob/v2.0.0-beta.26/RELEASE_NOTES_V2_BETA26.md#upgrade-notes):
     `halt!` and `redirect_to` inside `respond_with`, sessions, and queue
     adapters of your own
   - "Before you upgrade" in
     [Grant's 0.32.4 notes](https://github.com/crimson-knight/grant/releases/tag/v0.32.4),
     and the [0.32.5 notes](https://github.com/crimson-knight/grant/releases/tag/v0.32.5),
     if your app uses Grant
4. **Set the commits** for Amber, Grant and asset_pipeline in `shard.yml`, in
   every program that uses the same database. Take them from the
   [pinned versions of CLI 2.0.33](https://github.com/amberframework/amber_cli/blob/v2.0.33/docs/releases/2.0.33.md#pinned-versions).
   Run `minecart update amber grant asset_pipeline`, without the shards your app
   does not use. Compare the changed entries in `shard.lock` with the same table
   and stop if one differs. Windows has other checksums.
5. **Run the specs** in a shell where `env | grep DATABASE_URL` prints nothing.
   A set URL comes first, and the specs would write to that database.
   Run `minecart install --frozen`, then `AMBER_ENV=test crystal-alpha spec`.
6. **Deploy with `AMBER_ENV=production`** on every server that others can reach.
   Without it Amber runs in development, where error pages show the exception.
   Start the programs again only when each one that uses Grant is built with
   Grant `0.32.5`.
7. **To end the sessions that were replaced before the update,** change the app's
   `secret_key_base`. That signs everyone out. Without this step a copy of such
   a cookie stays valid until `session.max_age_seconds`, two weeks by default.
   By default Amber keeps the list of ended sessions in memory: use a shared
   `session.adapter` when the app has several processes, or when the list must
   last through a restart.

## From beta.22 or beta.23 to beta.24

[Amber beta.24](https://github.com/amberframework/amber/releases/tag/v2.0.0-beta.24)
fixed three security issues. Read this section and
[the steps for beta.26](#from-beta24-or-beta25-to-beta26) together and make both
changes in one update. Both sections use the
[pins of CLI 2.0.33](https://github.com/amberframework/amber_cli/blob/v2.0.33/docs/releases/2.0.33.md#pinned-versions).

### Protect SQLite files first

If `config/database.cr` requires `grant/adapter/sqlite/grant_engine`, or
that engine ever wrote a file you still use, stop readers and writers,
including workers. Copy each database and its matching `-wal` and `-journal`
files together. Keep the originals untouched. Follow the
[CLI 2.0.29 procedure](https://github.com/amberframework/amber_cli/blob/v2.0.29/docs/releases/2.0.29.md)
and [Grant's file checks](https://github.com/crimson-knight/grant/blob/v0.32.5/docs/migration/check-and-repair-sqlite-files.md)
before migrating or restarting. From the CLI 2.0.29 procedure take only the copying
and checking of the files, its steps 1, 5 and 6. Set the pins as under
[Choose the starting point](#choose-the-starting-point), run the specs as in step 5
of the steps for beta.26, and keep the app stopped until those steps say to start
it. Where the file checks name an older Grant, use `0.32.5`. Grant `0.32.4` and
later contain the repairs to the engine, but they cannot recover lost rows. Read
[Grant's notice about SQLite files that two programs share](https://github.com/crimson-knight/grant/issues/571)
as well; it names the affected versions. Apps on PostgreSQL or MySQL can skip this
file check. So can an app that has only ever used C SQLite, if `amber database`
of CLI `2.0.19` through `2.0.30` never opened its file.

### Choose the starting point

- **From beta.22**, apply the [beta.23 configuration and API changes](https://github.com/amberframework/amber/blob/v2.0.0-beta.24/RELEASE_NOTES_V2_BETA23.md#upgrade-notes).
  Set `crystal: ">= 1.22.0, < 2.0"` in `shard.yml`. Ship
  `config/environments/production.yml` or `config/environments/.production.enc`.
  Check nested routes, typed JSON reads and trusted origins. Use the
  [coordinated pins](https://github.com/amberframework/amber_cli/blob/v2.0.33/scripts/pinned_releases.lock.yml)
  for Amber, Grant `0.32.5` and asset_pipeline `0.44.3`. Align any direct
  Mica `0.10.6`, Beryl `0.2.10`, crystal-db `0.15.0` and crystal-mysql `0.22.0`
  pins in the same update. Run `minecart update amber grant asset_pipeline mica`,
  omitting unused shards and adding any other direct pins you changed.
- **From beta.23**, keep the same compiler and configuration. If Grant is
  older, update it to `0.32.5` first and run `minecart update grant`.
  With matching companion pins, set Amber's commit to
  `0ebea9c8314bcfc6a166840e43715888d6c68099` for beta.26 and run
  `minecart update amber`.

On macOS and Linux, compare the version and checksum only for changed shards
listed in
[the CLI lock](https://github.com/amberframework/amber_cli/blob/v2.0.33/scripts/pinned_releases.lock.yml).
Where your `shard.lock` also records a commit, compare the full commit. Mica
and Beryl usually have none, because Amber brings them in by version.
If you pin crystal-db directly, compare the `db` version (`0.15.0`) and checksum
with [Grant's released lock](https://github.com/crimson-knight/grant/blob/v0.32.5/shard.lock).
Stop if an expected entry is missing or differs. Windows uses a separate lock
with different checksums.

### Check redirects, sign-in and logging

1. Review `redirect_to` and `redirect_back`. By default the destination must
   keep the request host and port, and HTTPS cannot downgrade to HTTP.
   Only opt in with `allow_other_host: true` for a trusted destination the app
   chooses, including a subdomain or another port. For visitor input, keep
   the default and rescue `Amber::Exceptions::Controller::Redirect` with a
   local redirect so sign-in completes. Give `redirect_back` a local
   `fallback_location: "/"`. Forward the public Host and scheme and list the
   TLS proxy in `server.trusted_proxies`.
2. After `regenerate_session!`, reload open forms. Scripted clients must fetch
   a fresh CSRF token with the new session cookie before posting. An old
   token returns HTTP 403. Other session values survive.
3. Check log readers. The Logger pipe escapes control characters in debug
   parameters and session data, so a newline appears as `\n`.

Run the specs as in step 5 of
[the steps for beta.26](#from-beta24-or-beta25-to-beta26). Test local and
external redirects, a refused destination and a form submission after sign-in.
Commit the app changes together with `shard.yml` and `shard.lock`.

## From Amber 1.x to 2.0

Start with the smallest possible upgrade. For many Amber 1.x applications that
already use ECR and do not depend on Amber's old bundled integrations, the
first—and sometimes only—application change is the Amber version in
`shard.yml`. V2 is mostly additive framework work, not an invitation to rewrite
your product.

The standalone Amber CLI is independent from this runtime upgrade. Install or
update it when you want V2 generators; an existing application can change its
framework shard without being regenerated.

## Try the direct upgrade first

**File: `shard.yml` — change the existing `amber` dependency version.**

```yaml
dependencies:
  amber:
    github: amberframework/amber
    commit: 0ebea9c8314bcfc6a166840e43715888d6c68099 # v2.0.0-beta.26
```

Keep the rest of the application's dependencies unchanged for this first pass.

**Run from: the application root, beside `shard.yml`.**

```bash
minecart update amber
minecart install --frozen
crystal-alpha spec
minecart build
```

If those commands pass, launch the application through its normal development
command and smoke-test the routes it actually serves. You do not need to adopt
the Schema API, replace an ORM, remove working front-end tooling, or regenerate
the project merely because V2 offers newer options.

## When the direct upgrade needs a follow-up

The migration remains bounded, but it is not literally one line for every
application. Check the matching row only when the application uses that feature:

| Existing application uses | Follow-up |
|---|---|
| ECR views and public static files | Usually no view-system migration |
| Slang or another Kilt renderer | Convert those templates to ECR |
| Amber's bundled Redis assumptions | Select and verify explicit session and pub/sub adapters |
| Database drivers that arrived through Amber | Declare the application's driver directly |
| Old `YAML.mapping` configuration types | Move those types to `YAML::Serializable` |
| Framework-internal require paths | Replace them with the public Amber entry point or current API |
| A working Webpack or other asset build | Keep it during the framework upgrade; migrate it separately if useful |

This inventory is why the guide contains more than a version edit. It is a map
for the exceptions, not evidence that an ordinary Amber application must be
rebuilt.

## What changes in V2

| Application boundary | Amber 1.x starting point | Amber 2.0 path |
|---|---|---|
| Views | ECR, Slang, or Kilt | ECR for new and generated V2 views |
| JavaScript and CSS | Commonly Webpack-managed | The released manifest fingerprints browser-ready CSS, JS, images, and fonts without a bundler |
| Persistence | Commonly Granite or Jennifer | Existing apps may keep their working ORM; new CLI apps use Grant and a selected driver |
| Sessions | Redis-oriented configuration | Built-in memory adapter or an explicitly registered external adapter |
| WebSocket pub/sub | Redis-oriented configuration | Built-in in-process adapter or an explicitly registered external adapter |
| Request validation | Controller-specific parsing | Optional typed Schema API |
| File attachments | Application-specific integration | Gemma handles attachments in new web apps starting with CLI version `2.0.35` |

## Before changing dependencies in a production application

Create a migration branch and capture a working baseline:

1. Record the Crystal, Amber, ORM, database-driver, Redis, and asset-tool versions.
2. Run the existing specs and build the application binary.
3. Smoke-test the routes, session behavior, background work, WebSockets, and
   static assets the application actually uses.
4. Back up the database and prove the restore procedure before changing an ORM
   or running a schema migration.
5. List every Slang/Kilt template, Webpack entry point, Redis integration, and
   framework-generated file that will need an explicit decision.

Do not begin by deleting the old asset, persistence, or session configuration.
Keep the last working path available until its replacement has passed the same
checks.

## 1. Restore the framework baseline

After the direct upgrade commands above, resolve any compile errors against the
[V2 routing](../guides/routing/),
[controllers](../guides/controllers/), [views](../guides/views/), and
[configuration](../getting-started/) guides. Keep persistence and asset-tool
changes out of this step whenever possible.

## 2. Move generated and legacy views to ECR

Amber V2 removes Kilt and Slang from the supported framework path. Convert one
view boundary at a time, preserve its rendered HTML contract, and run the
request or feature specs that exercise it. New V2 generators emit ECR.

The [Views guide](../guides/views/) documents layouts, partials, helpers, and
escaping behavior for the V2 path.

## 3. Make sessions and pub/sub explicit

Amber V2 includes in-memory session and pub/sub adapters. They keep a clean
application independent of Redis, but their state is local to one process.

Applications that require shared state across processes or hosts must register
and test an external implementation. Redis is not a built-in adapter guarantee;
it is one backend an application can integrate through the adapter interfaces.

Use the [Redis-to-adapters guide](redis-to-adapters/) to inventory the existing
behavior, then verify expiration, logout, session rotation, broadcasts, and
multi-process delivery before switching production traffic.

## 4. Keep an existing persistence migration separate

The web starter generated with CLI `2.0.34` included Grant and
SQLite. That default does not require an existing Granite or Jennifer
application to change ORM during the framework upgrade. Keep its current
persistence layer for the first pass, then verify compatibility against the
application's Crystal version, shard versions, and real queries.

If you choose to move to Grant, treat that as a second migration with its own
branch, database backup, restore proof, schema diff, representative reads and
writes, and rollback plan. Do not mix two ORMs unless ownership of connections,
transactions, migrations, and models is explicit. Review the
[model-layer boundary](../guides/models/) and
[Granite-to-Grant guide](granite-to-grant/) first.

## 5. Preserve working assets before replacing tooling

The CLI compiles browser-ready files from `app/assets/` into a
fingerprinted `public/assets/` manifest without requiring Node.js or a bundler.
That does not require an existing application to remove a working Webpack
pipeline during the framework upgrade.

If you adopt native ESM and the build-time Asset Pipeline contract, treat it as
its own migration. Compare the complete manifest; rewritten local
CSS and JavaScript dependencies; image, font, and binary bytes and MIME types;
import behavior; cache headers; read-only runtime; and atomic production
deployment before retiring the previous build. The
[Webpack-to-ESM guide](webpack-to-esm/) and [Asset Pipeline guides](../guides/assets/)
describe that independently reviewable migration; existing asset tooling may
remain in place while the framework dependency changes.

## 6. Adopt optional V2 features after the baseline passes

Schema API, jobs, mailers, adapters, and expanded testing helpers can be adopted
independently. Add one application boundary, write or update its specs, and
restore the complete build before moving to the next.

## 7. Migrate request validation action by action

The old `params.validation` API is deprecated, not removed. Existing blocks
continue to compile and run after the V2 framework upgrade:

**File: an existing action under `src/controllers/` — this code may remain
unchanged during the first upgrade pass.**

```crystal
validation = params.validation do
  required(:email) { |value| value.email? }
end
```

Amber plans to retain that API throughout the initial V2 compatibility window
and remove it no earlier than a later minor release such as 2.5. The exact
removal release will be announced separately. A deprecation warning is a prompt
for a gradual migration, not evidence that a V1 application must rewrite all
controllers before adopting V2.

For one action at a time:

1. create its request contract under `src/schemas/`;
2. bind it above the action with `schema :action, SchemaClass`;
3. read typed values with `validated_as(SchemaClass)` or the normalized hash
   with `validated_params`;
4. add `response_schema` when the action returns a machine-readable API
   contract; and
5. prove valid, malformed, unsupported-media, invalid-value, and invalid-response
   behavior before converting the next action.

The declared schema runs automatically before the action. Do not replace the
old validator with a manual `SchemaClass.validate(request)` call; that is not
the V2 controller API. The complete [Schema guide](../guides/schema-api/)
shows the executable request and response path with exact file locations.

## Verification gates

Use observed behavior instead of an estimated migration timeline:

| Gate | Evidence to keep |
|---|---|
| Framework | Dependency resolution, complete specs, and a compiled application binary |
| HTTP | Representative request specs for routes, pipelines, parameters, redirects, and errors |
| Sessions | Login/logout, expiration, rotation, cookie settings, and multi-process behavior where required |
| WebSockets | Subscription, broadcast, reconnect, and cross-process delivery where required |
| Assets | One build manifest; strict CSS, JavaScript, image, font, and binary lookups; rewritten dependency URLs; MIME/cache/compression responses; read-only runtime; and browser smoke tests |
| Persistence | Database backup/restore proof, migrations, transactions, and representative reads and writes |
| Deployment | A staging build produced through the same commands and configuration used in production |

A migration boundary is complete when its previous behavior is reproduced or an
intentional change is documented and tested—not when a predetermined number of
days has elapsed.

## Getting help

When reporting a migration problem, include the smallest failing example plus
the Crystal version, Amber version, previous Amber version, relevant shard
versions, exact command, and complete output.

- Review the [Amber V2 release notes](https://github.com/amberframework/amber/releases).
- Ask in the [Amber Discord](https://discord.gg/vwvP5zakSn).
- Report framework behavior in the [Amber issue tracker](https://github.com/amberframework/amber/issues).
- Report CLI and generator behavior in the [Amber CLI issue tracker](https://github.com/amberframework/amber_cli/issues).
