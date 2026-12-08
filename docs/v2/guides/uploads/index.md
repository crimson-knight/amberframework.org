---
title: "File Uploads (Gemma)"
section: "guides"
order: 50
is_section: true
description: "File attachment toolkit for Crystal applications"
written_for: {amber: 2.0.0-beta.10}
written_on: 2026-12-08
cites: [gemma:0.7.0, amber:2.0.0-beta.17]
---

# File Uploads with Gemma

> **Preview ecosystem guide:** Gemma was not part of the Amber 2.0.0-beta.10
> core web-app release gate, the release this guide was written for. Its package version, API, and platform support may
> change independently. Confirm a compatible official release before adding it
> to an application.

Gemma is a file attachment toolkit for Crystal applications, inspired by [Shrine for Ruby](https://shrinerb.com). It connects model attachments to validation, temporary uploads, permanent storage, and delivery across configurable backends.

## Authored assets and uploads are different lifecycles

Use [Asset Pipeline](../assets/) for files that ship with an application release:
CSS, JavaScript, logos, interface images, fonts, icons, and other reviewed static
files. Those files can be content-addressed, included in a release manifest, and
cached immutably because the deployment owns their bytes.

Use Gemma for files received while the application is running. An upload is
untrusted input and may be private, replaced, or deleted. Do not copy uploads
into the Asset Pipeline source tree, add them to its manifest, or assume its
immutable cache policy applies. Validate the file, store it outside the
application release artifact, and choose an authenticated controller response,
a presigned object-storage URL, or an explicitly configured public-upload route
for delivery.

## Where the examples go

- Add dependencies in `shard.yml` and run commands from the application root.
- Configure Gemma in `config/uploads.cr`. The generated application entry point
  loads top-level `config/*` files before application source.
- Attachment declarations belong in Grant models under `src/models/`.
- Upload handling belongs in the receiving controller under `src/controllers/`;
  form and display markup belongs in the matching ECR file under `src/views/`.

Blocks on this page use those destinations unless a closer label says
otherwise.

## Why Gemma?

- **Storage Agnostic** - Switch between filesystem and S3 without changing application code
- **Grant Integration** - First-class support for Grant ORM with `has_one_attached` and `has_many_attached`
- **Validation Support** - Built-in validators for file size, content type, and dimensions
- **Plugin System** - Add MIME type detection and metadata extraction
- **Two-Stage Uploads** - Cache files temporarily, then promote to permanent storage

## Installation

**File: `shard.yml` — add Gemma under the existing `dependencies:` key.**

```yaml
dependencies:
  gemma:
    github: crimson-knight/gemma
    commit: fc63bfa2528f16176c9af01a566121771595f7f2 # 0.7.0
```

**Run from: the application root.**

```bash
minecart update gemma
grep -A3 '^  gemma:' shard.lock   # checksum: sha256-v2:a6db586db5944cb22a22ee4a283017f89aa92844ae31c426d9516d99409333a3
```

This step and the Quick Start were verified on December 8, 2026 with Gemma 0.7.0 in a
generated Amber 2.0.0-beta.17 app: the form saved a PNG, the user page showed it, and
its URL returned the same bytes. The model and controller examples on the upload pages
were compiled in the same app. The S3 examples were compiled but not run against a
service. For more, see
[Gemma's README at this commit](https://github.com/crimson-knight/gemma/blob/fc63bfa2528f16176c9af01a566121771595f7f2/README.md).

## Quick Start

These steps build a small sign-up form with a public avatar. Use a new resource for
them, or fit the same lines into an existing one.

### 1. Configure Storage

**File: `config/uploads.cr` — create this complete storage configuration.**

```crystal
require "gemma"

Gemma.configure do |config|
  # Temporary files stay private, outside public/.
  config.storages["cache"] = Gemma::Storage::FileSystem.new("uploads", prefix: "cache")

  # Saved files are public: public/uploads/abc123.png is served at /uploads/abc123.png.
  config.storages["store"] = Gemma::Storage::FileSystem.new("public", prefix: "uploads")
end
```

**File: the application entry point, for example `src/my_app.cr` — retain
`require "../config/*"` before controllers and models.** A migrated app with a
narrower require list must explicitly require `../config/uploads`; creating the
file alone does not load it.

`avatar_url` is built from the storage's `prefix`. With the directory `public` and the
prefix `uploads`, it returns `/uploads/abc123.png`, which Amber's static route serves.
**Give every filesystem storage whose URL you render a prefix.** Without one, Gemma
returns the file's full path on the server's disk, and the view would publish it.

Anyone with the URL can open a file in `public/uploads/`, and every attachment in the
app uses this store. Choose it only when all of them are images you mean to publish,
each with the validations in step 2. Otherwise use
`Gemma::Storage::FileSystem.new("uploads", prefix: "store")`, which Amber does not
serve. Send those files from an action that checks access first, and leave
`avatar_url` out of the view.

**File: `.gitignore` — add both upload folders.**

```text
/uploads/
/public/uploads/
```

Keep both folders on persistent storage when you deploy; see
[Deployment](../../deployment/).

### 2. Add the Attachment to a Model

**File: `db/migrations/20261208000000000_create_users.sql` — create the table. For an
existing table, add only a nullable `avatar_data TEXT` column.**

```sql
-- +micrate Up
CREATE TABLE users (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name VARCHAR(255) NOT NULL,
  avatar_data TEXT
);

-- +micrate Down
DROP TABLE users;
```

**File: `src/models/user.cr` — create this model.**

```crystal
require "gemma/grant"

class User < Grant::Base
  include Gemma::Grant::Attachable
  include Gemma::Grant::AttachmentValidators

  connection primary
  table users

  column id : Int64, primary: true
  column name : String

  has_one_attached :avatar

  validates_presence_of :name
  validates_attachment_size_of :avatar, maximum: 5_000_000
  validates_attachment_type_of :avatar, accept: ["image/jpeg", "image/png"]
end
```

`has_one_attached :avatar` declares the `avatar_data` column itself, so the model does
not. The attachment validations read the file's size and type from its bytes. Keep them for public
uploads: they refuse SVG and HTML, which can run scripts in a visitor's browser.

**Run from: the application root.**

```bash
amber database migrate
```

### 3. Receive the Upload

**File: `config/routes.cr` — add this line inside the existing `routes :web` block.
Keep `:new` before `:show`, so `/users/new` reaches the form.**

```crystal
resources "/users", UserController, only: [:new, :create, :show]
```

**File: `src/controllers/user_controller.cr` — create this controller.**

```crystal
class UserController < ApplicationController
  @user = User.new

  def show
    if user = User.find(params[:id])
      @user = user
      render("show.ecr")
    else
      redirect_to "/users/new"
    end
  end

  def new
    render("new.ecr")
  end

  def create
    user = User.new
    user.name = params[:name]?.to_s

    # A form sent without a file still carries an empty part.
    upload = params.files["avatar"]?
    user.avatar = upload if upload && upload.size != 0

    if user.save
      redirect_to "/users/#{user.id}"
    else
      @user = user
      response.status_code = 422
      render("new.ecr")
    end
  end
end
```

**File: `src/views/user/new.ecr` — create the form.**

```ecr
<h1>New user</h1>

<% @user.errors.full_messages.each do |message| %>
  <p role="alert"><%= HTML.escape(message) %></p>
<% end %>

<form action="/users" method="POST" enctype="multipart/form-data">
  <%= csrf_tag %>
  <label>Name <input name="name" required></label>
  <label>Avatar <input type="file" name="avatar" accept="image/jpeg,image/png"></label>
  <button type="submit">Save</button>
</form>
```

### 4. Display It

**File: `src/views/user/show.ecr` — create the user page.**

```ecr
<h1><%= HTML.escape(@user.name) %></h1>

<% if avatar_url = @user.avatar_url %>
  <img src="<%= avatar_url %>" alt="Avatar of <%= HTML.escape(@user.name) %>">
<% end %>
```

Run `amber watch`, open <http://127.0.0.1:3000/users/new> and save a user with a PNG or
JPEG. The page shows the image, and its address starts with `/uploads/`.

This app's store is now public. Before you attach anything private, follow
[Switch to the private store](attachments.md#switch-to-the-private-store).

## How It Works

Gemma uses a two-stage upload process:

1. **Cache Stage** - Files are first uploaded to temporary "cache" storage
2. **Store Stage** - On model save, cached files are promoted to permanent "store" storage

This approach provides several benefits:

- A file that fails validation never reaches the permanent store
- Users can preview uploads before final submission
- Background processing can happen between stages

A rejected file stays in `uploads/cache/`, and so does one whose form is never saved.
Delete files older than a day on a schedule, for example from a daily cron job.

**Run from: the application root.**

```bash
find uploads/cache -type f -mmin +1440 -delete
```

Also limit the request size at your proxy: Gemma checks a file's size after the app has
received it.

```crystal
# Behind the scenes
user.avatar = uploaded_file  # Uploaded to cache
user.save                     # Promoted to store
```

## Core Concepts

### UploadedFile

Represents an uploaded file with metadata:

```crystal
uploaded_file = user.avatar.not_nil!  # nil when nothing is attached

uploaded_file.id              # => "abc123.jpg"
uploaded_file.url             # => "/uploads/abc123.jpg" (the public store above)
uploaded_file.size            # => 12345
uploaded_file.mime_type       # => "image/jpeg"
uploaded_file.original_filename # => "photo.jpg"
uploaded_file.extension       # => "jpg"
uploaded_file.exists?         # => true

# Access raw IO
uploaded_file.open do |io|
  # Process file content
end

# Download to tempfile
uploaded_file.download do |tempfile|
  # Work with local file
end
```

### Storages

Gemma supports multiple storage backends:

| Storage | Use Case |
|---------|----------|
| `FileSystem` | Local development, simple deployments |
| `S3` | Production, cloud deployments |
| `Memory` | Testing |

### Attacher

The internal mechanism that manages a file's lifecycle. Grant models use it for you; use
it yourself to attach files without a model:

```crystal
attacher = Gemma::Attacher.new

attacher.assign(File.open("photo.jpg"))  # Uploaded to cache
attacher.cached?                         # => true
attacher.promote_and_cleanup             # Promoted to store
attacher.stored?                         # => true
attacher.file                            # The UploadedFile
attacher.column_data                     # JSON to keep in a text column
```

## Features

These two examples use the public store above, so each attachment has its validations.

### Single File Attachments

```crystal
class User < Grant::Base
  include Gemma::Grant::Attachable
  include Gemma::Grant::AttachmentValidators

  has_one_attached :avatar

  validates_attachment_size_of :avatar, maximum: 5_000_000
  validates_attachment_type_of :avatar, accept: ["image/jpeg", "image/png"]
end

user.avatar = File.open("photo.jpg")
user.save

user.avatar_url  # => "/uploads/abc123.jpg"
```

### Multiple File Attachments

```crystal
class Post < Grant::Base
  include Gemma::Grant::Attachable
  include Gemma::Grant::AttachmentValidators

  has_many_attached :images

  validates_attachment_size_of :images, maximum: 5_000_000
  validates_attachment_type_of :images, accept: ["image/jpeg", "image/png"]
end

post.images = [File.open("img1.jpg"), File.open("img2.jpg")]
post.save

post.images.each do |image|
  puts image.url
end

# Add single file
post.add_image(File.open("img3.jpg"))

# Remove file
post.remove_image(post.images.first)

# Clear all
post.clear_images
```

### Custom Uploaders

Create custom uploaders for specialized handling:

```crystal
class ImageUploader < Gemma::Uploader
  # Keep the random name, inside an images/ folder
  def generate_location(metadata : Gemma::Metadata) : String
    File.join("images", super)
  end
end

# Use custom uploader, in the model
has_one_attached :avatar, uploader: ImageUploader
```

## Next Steps

- [Attachments](attachments/) - Single and multiple file attachments
- [Storage Backends](storage/) - Configure FileSystem and S3
- [Validation](validation/) - Validate file uploads
