---
title: "File Attachments"
section: "guides/uploads"
order: 10
description: "Attaching single and multiple files to Grant models"
written_for: {amber: 2.0.0-beta.10}
written_on: 2026-12-08
cites: [gemma:0.6.5, gemma:0.7.0]
---

# File Attachments

> **Preview ecosystem guide:** Gemma was not part of the Amber 2.0.0-beta.10
> core web-app release gate, the release this guide was written for. Its package version, API, and platform support may
> change independently. Confirm a compatible official release before adding it
> to an application.
>
> These examples were written for Gemma 0.6.5 and have not all been run on 0.7.0, the
> version [File Uploads](../) pins. Since 0.7.0, custom uploaders inherit from
> `Gemma::Uploader`, and plugins are modules you include; `load_plugin` is gone.
> Where they differ, follow
> [Gemma's README at this commit](https://github.com/crimson-knight/gemma/blob/fc63bfa2528f16176c9af01a566121771595f7f2/README.md).

## Where the examples go

Attachment declarations, lifecycle callbacks, and uploader selection belong in
the matching Grant model under `src/models/`. Upload assignment and direct
upload handling belong in the receiving controller under `src/controllers/`.
Form and display markup belongs in the matching ECR files under `src/views/`.
Reusable uploader classes belong under `src/uploaders/`; direct storage work
belongs in a job or service with focused specs.

Gemma's `Attachable` module adds single- and multiple-file attachment declarations
to Grant models.

The examples keep saved files in the private store from
[Storage Backends](../storage/), so no visitor can open them by address. To publish
images, use the public store and the validations from [File Uploads](../).

## Setup

Include the `Attachable` module in your Grant model:

```crystal
require "gemma/grant"

class User < Grant::Base
  include Gemma::Grant::Attachable

  column id : Int64, primary: true
  column name : String

  # Declare the attachment; this also declares its avatar_data column
  has_one_attached :avatar
end
```

## Single File Attachments

### Declaration

Use `has_one_attached` to attach a single file:

```crystal
class User < Grant::Base
  include Gemma::Grant::Attachable

  column id : Int64, primary: true

  has_one_attached :profile_picture
  has_one_attached :resume
end
```

Each attachment declares its own `{attachment_name}_data` column, so the model does
not. The table needs it as a nullable `TEXT` column.

### Attaching Files

```crystal
# From IO object
user.avatar = File.open("avatar.jpg")

# From uploaded file in controller
user.avatar = params.files["avatar"].file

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

# Get a URL: with S3, or with the public store for validated images.
# A file in the private store has no address a browser can open.
url = user.avatar_url

# With a host, for public files behind a CDN
url = user.avatar_url(host: "https://cdn.example.com")

# Check if changed (before save)
user.avatar_changed?  # => true/false
```

### File Metadata

```crystal
file = user.avatar

file.id                # Unique identifier
file.original_filename # Original upload name
file.extension         # File extension
file.size              # Size in bytes
file.mime_type         # MIME type
file.metadata          # All metadata hash
```

### Working with File Content

```crystal
# Open for reading
user.avatar.open do |io|
  content = io.gets_to_end
end

# Download to tempfile
user.avatar.download do |tempfile|
  # tempfile is a File object
  system("convert", tempfile.path, "thumbnail.jpg")
end

# Stream to destination
io = IO::Memory.new
user.avatar.stream(io)
```

## Multiple File Attachments

### Declaration

Use `has_many_attached` for multiple files:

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

# From controller with multiple file upload
post.images = params.files.select { |f| f.field == "images" }.map(&.file)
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
  # before_save  - promotes cached files to store
  # after_save   - persists attachment data
  # after_destroy - cleans up attached files
end
```

### Custom Processing

Add your own callbacks for additional processing:

```crystal
class Photo < Grant::Base
  include Gemma::Grant::Attachable

  has_one_attached :image
  has_one_attached :thumbnail

  after_save :generate_thumbnail

  private def generate_thumbnail
    return unless image && image_changed?

    image.download do |tempfile|
      # Generate thumbnail using ImageMagick
      thumb_path = "/tmp/thumb_#{id}.jpg"
      system("convert", tempfile.path, "-thumbnail", "100x100^", thumb_path)

      self.thumbnail = File.open(thumb_path)
      save! if thumbnail_changed?

      File.delete(thumb_path)
    end
  end
end
```

## Custom Uploaders

Create custom uploaders for specialized behavior:

```crystal
class AvatarUploader < Gemma
  # Custom file location
  def generate_location(io, metadata, context, **options)
    user = context[:model]
    filename = metadata["filename"]? || "avatar"
    extension = File.extname(filename)

    "users/#{user.id}/avatar#{extension}"
  end
end

class User < Grant::Base
  include Gemma::Grant::Attachable

  # Use custom uploader
  has_one_attached :avatar, uploader: AvatarUploader
end
```

### Uploader with Plugins

```crystal
require "gemma/plugins/determine_mime_type"
require "gemma/plugins/store_dimensions"

class ImageUploader < Gemma
  load_plugin(
    Gemma::Plugins::DetermineMimeType,
    analyzer: Gemma::Plugins::DetermineMimeType::Tools::File
  )

  load_plugin(
    Gemma::Plugins::StoreDimensions,
    analyzer: Gemma::Plugins::StoreDimensions::Tools::FastImage
  )

  finalize_plugins!
end

# Now metadata includes width/height
image.metadata["width"]   # => 1920
image.metadata["height"]  # => 1080
image.metadata["mime_type"]  # => "image/jpeg"
```

## Form Integration

This edit form names the current file and can replace or remove it. The file stays
private.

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

  <% if avatar = @user.avatar %>
    <p>Current file: <%= HTML.escape(avatar.original_filename || "avatar") %></p>
    <label><input type="checkbox" name="remove_avatar" value="1"> Remove avatar</label>
  <% end %>

  <button type="submit">Save</button>
</form>
```

### Controller Handling

**File: `src/controllers/user_controller.cr` — add these actions to the controller from
[File Uploads](../). Check that the visitor may edit this user first.**

```crystal
def edit
  @user = User.find!(params[:id])
  render("edit.ecr")
end

def update
  user = User.find!(params[:id])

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

For large files, upload directly to storage:

```crystal
# Controller
def presign
  # Generate presigned URL for direct S3 upload
  storage = Gemma.find_storage("cache").as(Gemma::Storage::S3)

  # Return presigned URL to client
  json({
    url:    storage.presigned_url(key),
    fields: storage.presigned_fields(key)
  })
end

def create
  user = User.new(user_params)

  # Accept cached file data from client
  if cached_data = params["avatar_data"]?
    user.avatar = JSON.parse(cached_data).as_h
  end

  user.save
end
```

## Best Practices

### 1. Let the Attachment Declare Its Column

Add the column in a migration, and leave it out of the model:

```sql
ALTER TABLE users ADD COLUMN avatar_data TEXT;
```

A `column avatar_data` line in the model stops the build.

### 2. Check for Attachment Before Accessing URL

```crystal
# With S3 or the public store
url = user.avatar_url if user.avatar

# Or use the helper that returns nil
url = user.avatar_url  # => nil if no attachment
```

### 3. Clean Up Orphaned Files

```crystal
# Files are automatically deleted on destroy
user.destroy  # Avatar file is deleted

# To remove only the file, assign nil and save
user.avatar = nil
user.save  # The file is deleted after the save commits
```

Setting `avatar_data` directly is refused at save.

### 4. Use Appropriate Storage per Environment

```crystal
Gemma.configure do |config|
  if ENV["AMBER_ENV"] == "production"
    config.storages["store"] = Gemma::Storage::S3.new(...)
  else
    # Private: Amber does not serve this folder
    config.storages["store"] = Gemma::Storage::FileSystem.new("uploads", prefix: "store")
  end
end
```
