---
title: "Getting Started"
section: ""
order: 20
is_section: true
description: "Install the tools, run your first Amber V2 web app, then test and build it."
written_for: {amber: 2.0.0-beta.26, amber_cli: 2.0.34, grant: 0.32.5, asset_pipeline: 0.44.3}
written_on: 2026-12-29
cites: [amber_cli:2.0.35]
---

# Build Your First Amber V2 Web App

Start with Homebrew 7 or newer and Git on Apple Silicon macOS or Linux.
The app uses SQLite, so you can start without a database server.

## 1. Install the tools

**Run from: any folder where you can create `my_app`.**

Trust the three formulas Amber needs.
Homebrew checks each download against the SHA-256 hash in its formula.

```bash
brew tap crimson-knight/agent-crystal
brew tap amberframework/amber_cli
brew trust --formula crimson-knight/agent-crystal/agent-crystal amberframework/amber_cli/minecart amberframework/amber_cli/amber_cli
brew install amberframework/amber_cli/amber_cli
```

## 2. Run your first app

The `-y` flag accepts the defaults without asking questions.
`amber new` writes a complete `shard.lock` with SHA-256 checksums and installs the dependencies for you.

```bash
amber new my_app --type web -y
cd my_app
amber assets check
amber watch
```

Leave this terminal running.
When the server starts, open <http://127.0.0.1:3000> in your browser.
You should see “Your new idea starts here.”
View the page source and open the stylesheet link to check that the browser can load the CSS.

Open a second terminal in the same `my_app` folder, beside `shard.yml`.
Run the tests and build the app there.

```bash
crystal-alpha spec
crystal-alpha build src/my_app.cr -o bin/my_app
```

To stop the watcher, press **Ctrl-C** in the first terminal.

## 3. Make your first commit

Starting with Amber CLI version `2.0.35`, `amber new` starts a Git repository when Git is available.
It uses a parent repository if it tracks `my_app/shard.yml` or lets you add that file.
Pass `--skip-git` to skip starting a repository.

Once Git has your name and email, review the files and make the first commit from `my_app`.
Include `shard.lock`, `.minecart-policy.yml`, `.amber/`, `.claude/` and `.codex/`.

```bash
git add -- .
git status
git commit -m "New Amber app" -- .
```

### Install dependencies in a clone or after `--no-deps`

A clone includes `shard.lock`.
On macOS and Linux, `amber new` also writes this file when you use `--no-deps`.
In either case, run `minecart install` with `--frozen` in the app folder to use the locked versions.

```bash
minecart install --frozen
```

If you used `--no-deps`, follow it with `minecart assistant init` to set up the assistant files.

## 4. Add the pet pages

Back in `my_app`, generate the Pet scaffold.
Run the migrations for both the development and test databases.
Then run the tests and restart the watcher.

```bash
amber generate scaffold Pet name:string:required species:string:required adopted:bool
amber database migrate
AMBER_ENV=test amber database migrate
crystal-alpha spec
amber watch
```

Open <http://127.0.0.1:3000/pets/new> and add a pet.
Press **Ctrl-C** when you finish.
[Build a Pet Tracker](../guides/pet-tracker/) walks through the generated files and forms.

## Understand the generated files

```text
my_app/
├── .amber.yml
├── shard.yml
├── shard.lock
├── config/
│   ├── application.cr
│   ├── database.cr
│   ├── routes.cr
│   ├── environments/
│   └── initializers/
├── app/assets/
│   ├── stylesheets/app.css
│   ├── javascript/app.js
│   ├── images/amber-crystal.svg
│   ├── images/favicon.svg
│   ├── fonts/.gitkeep
│   └── files/.gitkeep
├── public/assets/                    # generated; ignored by Git
│   ├── manifest.json
│   └── ...fingerprinted files...
├── spec/controllers/home_controller_spec.cr
└── src/
    ├── my_app.cr
    ├── controllers/
    └── views/
        ├── home/index.ecr
        └── layouts/application.ecr
```

See the [V2 web template guide](../guides/web-template/) for the full file list.
See [Installation](installation/) for tool versions, updates and production settings.

The CLI stores project details in `.amber.yml`.
The files in `config/environments/` set the server, database, session and logging options.
See [amber watch](../cli/watch.md) to change the port with an environment variable.

## Understand the asset boundary

Edit files in `app/assets/`.
The watcher builds fingerprinted copies and a manifest in `public/assets/`.
Git ignores that output.
The [Asset Pipeline guide](../guides/assets/) shows how to link to images, fonts, stylesheets and scripts.

## Add a page

Use the [controller generator](../cli/generate.md) to create a controller and ECR views.
Add its routes to `config/routes.cr`, then enable the pending request tests.

## Add a typed request schema

The [schema generator](../cli/generate.md) creates a type for the fields in a request.
See [Schema API](../guides/schema-api/) for validation and controller examples.

## Know the beta boundary

The web beta supports model, scaffold and migration generators.
API resources and authentication are in preview.
See [Beta support](../beta-support/) for native platforms and generator support.
