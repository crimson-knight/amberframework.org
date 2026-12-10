---
title: "File Attachments"
section: "guides/uploads"
order: 10
description: "Attaching single and multiple files to Grant models"
written_for: {amber: 2.0.0-beta.10}
written_on: 2026-12-08
cites: [gemma:0.7.0]
---

# File Attachments

> **Preview ecosystem guide:** Gemma was not part of the Amber 2.0.0-beta.10
> core web-app release gate, the release this guide was written for. Its package version, API, and platform support may
> change independently. Confirm a compatible official release before adding it
> to an application.
>
> These examples were compiled on December 8, 2026 with Gemma 0.7.0, the version
> [File Uploads](./) pins.

## Where the examples go

Attachment declarations, lifecycle callbacks, and uploader selection belong in
the matching Grant model under `src/models/`. Upload
assignment belongs in the receiving controller under `src/controllers/`.
Form and display markup belongs in the matching ECR files under `src/views/`.
Reusable uploader classes belong under `src/uploaders/`; direct storage work
belongs in a job or service with focused specs.

Gemma's `Attachable` module adds single- and multiple-file attachment declarations
to Grant models.

## Switch to the private store

**If you followed the Quick Start in [File Uploads](./), your store is public: anyone
with a file's address can open it.** The examples below attach resumes and other private
files, so switch the app first. The store holds every attachment in the app.

First, stop the app.

**File: `config/uploads.cr` — replace the `store` line and its comment.**

```crystal
# Saved files are private: Amber does not serve this folder.
config.storages["store"] = Gemma::Storage::FileSystem.new("uploads", prefix: "store")
```

**File: `src/views/user/show.ecr` — remove the `avatar_url` block, from its `if` line
to its `end` line.** A file in the private store has no address a browser can open.

If the app has already saved files, move them. Their database rows stay valid.

**Run from: the application root, on every server that holds uploads.**

```bash
mkdir -p uploads/store
mv public/uploads/* uploads/store/
```

Start the app. An old address such as `/uploads/abc123.png` now returns 404. If a CDN
serves the site, clear its copies of `/uploads/`.

To let a visitor see a private file, send it from an action that checks access first.

An app that only publishes images can keep the public store. Then every attachment needs
the size and type validations from [File Uploads](./), and the resume and document
examples on this page are not for that app.

## Setup

The `User` model from [File Uploads](./) already has the two modules an attachment needs:

```crystal
require "gemma/grant"

class User < Grant::Base
  include Gemma::Grant::Attachable            # has_one_attached, has_many_attached
  include Gemma::Grant::AttachmentValidators  # size and type checks
end
```

## Single File Attachments

### Declaration

Use `has_one_attached` to attach a single file. This adds a resume, which needs the
private store.

**File: `src/models/user.cr` — add these lines to the class, below the avatar's.**

```crystal
has_one_attached :resume

validates_attachment_size_of :resume, maximum: 10_000_000
validates_attachment_type_of :resume, accept: "application/pdf"
```

Each attachment declares its own `{attachment_name}_data` column, so the model does
not. The table needs it as a nullable `TEXT` column.

**File: `db/migrations/20261208000001000_add_resume_to_users.sql`**

```sql
-- +micrate Up
ALTER TABLE users ADD COLUMN resume_data TEXT;

-- +micrate Down
ALTER TABLE users DROP COLUMN resume_data;
```

**Run from: the application root.**

```bash
amber database migrate
```

### Attaching Files

```crystal
# From IO object
user.avatar = File.open("avatar.jpg")

# From an uploaded file in a controller; keeps the visitor's file name
user.avatar = params.files["avatar"]

# Clear attachment
user.avatar = nil
```

### Accessing Attachments

```crystal
# Get the UploadedFile object
file = user.avatar

# Check if attached
if user.avatar
  puts "Avatar attached!"
end

# Get a URL, with S3 or the public store. With the private store,
# the path it returns answers 404.
url = user.avatar_url

# With a host, for public files behind a CDN
url = user.avatar_url(host: "https://cdn.example.com")

# Check if changed (before save)
user.avatar_changed?  # => true/false
```

### File Metadata

```crystal
file = user.avatar.not_nil!  # nil when nothing is attached

file.id                # Unique identifier
file.original_filename # Original upload name
file.extension         # File extension
file.size              # Size in bytes
file.mime_type         # MIME type
file.metadata          # All metadata (Gemma::Metadata)
```

### Working with File Content

```crystal
if avatar = user.avatar
  # Open for reading
  avatar.open do |io|
    content = io.gets_to_end
  end

  # Download to tempfile
  avatar.download do |tempfile|
    # tempfile is a File object
    Process.run("magick", [tempfile.path, "-thumbnail", "100x100", "thumbnail.jpg"])
  end

  # Stream to destination
  io = IO::Memory.new
  avatar.stream(io)
end
```

## Multiple File Attachments

### Declaration

Use `has_many_attached` for multiple files. `attachments` takes any kind of file, so it
needs the private store:

```crystal
class Post < Grant::Base
  include Gemma::Grant::Attachable

  column id : Int64, primary: true
  column title : String

  has_many_attached :images
  has_many_attached :attachments
end
```

### Attaching Multiple Files

```crystal
# Replace all files
post.images = [
  File.open("photo1.jpg"),
  File.open("photo2.jpg"),
  File.open("photo3.jpg")
]

# From a controller: give each file input its own name, because Amber keeps
# one file per name
post.images = ["image_1", "image_2"].compact_map do |field|
  upload = params.files[field]?
  upload if upload && upload.size != 0
end
```

### Managing Collections

```crystal
# Get all files (Array of UploadedFile)
files = post.images

# Iterate
post.images.each do |image|
  puts image.original_filename
end

# Count
post.images.size

# Add single file (singular form of attachment name)
post.add_image(File.open("new_photo.jpg"))

# Remove specific file
post.remove_image(post.images.first)

# Clear all files
post.clear_images

# Check if changed
post.images_changed?
```

## Lifecycle Callbacks

Gemma automatically hooks into Grant's lifecycle:

```crystal
class Document < Grant::Base
  include Gemma::Grant::Attachable

  has_one_attached :file

  # Gemma registers these automatically:
  # before_save          - promotes cached files to store, sets file_data
  # after_save_commit    - deletes replaced and cached files
  # after_destroy_commit - deletes the attached files
end
```

### Custom Processing

Add your own callbacks for additional processing. This one makes a thumbnail with
ImageMagick. It is declared before the attachments, so it runs before Gemma stores them:

```crystal
class Photo < Grant::Base
  include Gemma::Grant::Attachable
  include Gemma::Grant::AttachmentValidators

  connection primary
  table photos

  column id : Int64, primary: true

  before_save :generate_thumbnail

  has_one_attached :image
  has_one_attached :thumbnail

  validates_attachment_size_of :image, maximum: 5_000_000
  validates_attachment_type_of :image, accept: ["image/jpeg", "image/png"]

  private def generate_thumbnail
    return unless image_changed?

    if original = image
      original.download do |tempfile|
        thumbnail_file = File.tempfile("thumbnail", ".jpg")
        status = Process.run("magick", [tempfile.path, "-thumbnail", "100x100", thumbnail_file.path])
        File.open(thumbnail_file.path) { |file| self.thumbnail = file } if status.success?
        thumbnail_file.delete
      end
    else
      self.thumbnail = nil
    end
  end
end
```

## Custom Uploaders

Create custom uploaders for specialized behavior:

**File: `src/uploaders/avatar_uploader.cr`**

```crystal
class AvatarUploader < Gemma::Uploader
  # Keep the random name, inside an avatars/ folder
  def generate_location(metadata : Gemma::Metadata) : String
    File.join("avatars", super)
  end
end
```

**File: `src/models/user.cr` — require the uploader above the class, and change the
avatar's line.**

```crystal
require "../uploaders/avatar_uploader"

# in the class
has_one_attached :avatar, uploader: AvatarUploader
```

### Uploader with Plugins

Plugins are modules an uploader includes. This one records each image's width and
height:

```crystal
class ImageUploader < Gemma::Uploader
  include Gemma::Plugins::StoreDimensions
end

image = ImageUploader.upload(File.open("photo.jpg"), "store")

image.width      # => 1920
image.height     # => 1080
image.mime_type  # => "image/jpeg", with or without the plugin
```

## Form Integration

This edit form names the saved file and can replace or remove it. It never shows the
file's address. With the private store, no visitor can open the file; with the public
store, anyone who has its address can.

**File: `config/routes.cr` — add the two actions to the resource in `routes :web`.**

```crystal
resources "/users", UserController, only: [:new, :create, :edit, :update, :show]
```

### ECR Template

**File: `src/views/user/edit.ecr`**

```ecr
<% @user.errors.full_messages.each do |message| %>
  <p role="alert"><%= HTML.escape(message) %></p>
<% end %>

<form action="/users/<%= @user.id %>" method="POST" enctype="multipart/form-data">
  <%= csrf_tag %>
  <%= hidden_field("_method", "PATCH") %>
  <label>Avatar <input type="file" name="avatar" accept="image/jpeg,image/png"></label>

  <% if avatar = @user.avatar_data %>
    <p>Current file: <%= HTML.escape(avatar.original_filename || "avatar") %></p>
    <label><input type="checkbox" name="remove_avatar" value="1"> Remove avatar</label>
  <% end %>

  <button type="submit">Save</button>
</form>
```

The form reads `avatar_data`, the saved file. After a rejected upload, `avatar` is the
rejected one.

### Controller Handling

**File: `src/controllers/user_controller.cr` — add these actions to the controller from
[File Uploads](./). Check that the visitor may edit this user first.**

```crystal
def edit
  if user = User.find(params[:id])
    @user = user
    render("edit.ecr")
  else
    redirect_to "/users/new"
  end
end

def update
  user = User.find(params[:id])
  return redirect_to("/users/new") unless user

  # A form sent without a file still carries an empty part.
  upload = params.files["avatar"]?
  if upload && upload.size != 0
    user.avatar = upload
  elsif params[:remove_avatar]? == "1"
    user.avatar = nil
  end

  if user.save
    redirect_to "/users/#{user.id}/edit"
  else
    @user = user
    response.status_code = 422
    render("edit.ecr")
  end
end
```

## Direct Uploads

Gemma 0.7.0 has no ready-made direct upload from the browser to S3. Send files through
the controller above, which checks each file before it is stored.

## Best Practices

### 1. Let the Attachment Declare Its Column

Add the column in a migration, as for `resume_data` above. Leave it out of the model:
`has_one_attached` already declares it. A second declaration below `has_one_attached`
stops the build, and so does a `JSON::Any?` declaration above it.

### 2. Check for Attachment Before Accessing URL

```crystal
# With S3 or the public store
url = user.avatar_url if user.avatar

# Or use the helper that returns nil
url = user.avatar_url  # => nil if no attachment
```

### 3. Clean Up Orphaned Files

```crystal
# To remove only the file, assign nil and save
user.avatar = nil
user.save  # The file is deleted after the save commits

# Files are automatically deleted on destroy
user.destroy
```

Setting `avatar_data` directly is refused at save.

### 4. Use Appropriate Storage per Environment

See [Environment-Based Configuration](storage.md#environment-based-configuration), which
uses S3 in production and the private store in development.
