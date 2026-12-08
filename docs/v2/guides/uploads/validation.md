---
title: "File Validation"
section: "guides/uploads"
order: 30
description: "Validating file uploads for size, type, and dimensions"
written_for: {amber: 2.0.0-beta.10}
written_on: 2026-12-08
cites: [gemma:0.7.0]
---

# File Validation

> **Preview ecosystem guide:** Gemma was not part of the Amber 2.0.0-beta.10
> core web-app release gate, the release this guide was written for. Its package version, API, and platform support may
> change independently. Confirm a compatible official release before adding it
> to an application.
>
> These examples were compiled on December 8, 2026 with Gemma 0.7.0, the version
> [File Uploads](./) pins.

## Where the examples go

Attachment validation declarations, conditions, and custom validator methods
belong in the matching Grant model under `src/models/`. Analyzer and plugin
choices belong in uploader classes under `src/uploaders/`. Error rendering belongs in
the matching ECR file under `src/views/`. Virus scanning and expensive file
inspection belong in a dedicated job or service after inexpensive limits have
run.

Gemma provides validation helpers for Grant models to ensure uploaded files meet your requirements.

## Setup

Include the `AttachmentValidators` module alongside `Attachable`. The `User` model from
[File Uploads](./) already has these lines:

```crystal
require "gemma/grant"

class User < Grant::Base
  include Gemma::Grant::Attachable
  include Gemma::Grant::AttachmentValidators

  has_one_attached :avatar

  validates_attachment_size_of :avatar, maximum: 5_000_000
  validates_attachment_type_of :avatar, accept: ["image/jpeg", "image/png"]
end
```

## File Size Validation

Limit the size of uploaded files. Sizes are in bytes:

```crystal
# Maximum size only
validates_attachment_size_of :avatar, maximum: 5_000_000

# Minimum size only
validates_attachment_size_of :document, minimum: 1_000

# Both minimum and maximum
validates_attachment_size_of :video, minimum: 100_000, maximum: 100_000_000

# Custom error message
validates_attachment_size_of :avatar,
  maximum: 2_000_000,
  message: "must be smaller than 2MB"
```

## Content Type Validation

Restrict allowed file types.

**With the public store, accept only `["image/jpeg", "image/png"]`.** `image/*` also
accepts SVG, which can run scripts in a visitor's browser, and a reject list lets through
every type it does not name. Use those two only with the private store.

### Accept List

```crystal
# Single type
validates_attachment_type_of :avatar, accept: "image/jpeg"

# Multiple types
validates_attachment_type_of :avatar, accept: ["image/jpeg", "image/png"]

# Wildcard matching, with the private store: image/* includes SVG
validates_attachment_type_of :document, accept: ["application/pdf", "image/*"]
```

### Reject List

```crystal
# Block specific types, with the private store
validates_attachment_type_of :upload, reject: ["application/zip", "image/svg+xml"]

# Block category with wildcard, with the private store
validates_attachment_type_of :document, reject: "video/*"
```

### Custom Message

```crystal
validates_attachment_type_of :avatar,
  accept: ["image/jpeg", "image/png"],
  message: "must be a JPEG or PNG image"
```

### Common Content Types

| Category | Types |
|----------|-------|
| Images | `image/jpeg`, `image/png`, `image/gif`, `image/webp`, `image/svg+xml` (private store only) |
| Documents | `application/pdf`, `text/plain` |
| Video | `video/mp4`, `video/webm`, `video/quicktime` |
| Audio | `audio/mpeg`, `audio/wav`, `audio/ogg` |
| Archives | `application/zip` |

Gemma recognizes these types from a file's bytes. It sees a `.docx` file as
`application/zip`, and a type rule refuses any file it does not recognize. See
[MIME Type Detection](#mime-type-detection) to recognize more.

## Presence Validation

Require an attachment to be present:

```crystal
class Profile < Grant::Base
  include Gemma::Grant::Attachable
  include Gemma::Grant::AttachmentValidators

  has_one_attached :photo

  # Photo is required
  validates_attachment_presence_of :photo

  # Custom message
  validates_attachment_presence_of :photo, message: "Please upload a profile photo"
end
```

## Dimension Validation

Validate image dimensions (requires StoreDimensions plugin):

```crystal
class ImageUploader < Gemma::Uploader
  include Gemma::Plugins::StoreDimensions
end

class Photo < Grant::Base
  include Gemma::Grant::Attachable
  include Gemma::Grant::AttachmentValidators

  has_one_attached :image, uploader: ImageUploader

  # Exact dimensions
  validates_attachment_dimensions_of :image, width: 800, height: 600

  # Range of dimensions
  validates_attachment_dimensions_of :image,
    width: 100..2000,
    height: 100..2000

  # Only width constraint
  validates_attachment_dimensions_of :image, width: 800..1920

  # Only height constraint
  validates_attachment_dimensions_of :image, height: 600..1080
end
```

## Collection Size Validation

For `has_many_attached`, validate the number of files:

```crystal
class Post < Grant::Base
  include Gemma::Grant::Attachable
  include Gemma::Grant::AttachmentValidators

  has_many_attached :images

  # Require at least one image
  validates_attachment_count_of :images, minimum: 1

  # Maximum 10 images
  validates_attachment_count_of :images, maximum: 10

  # Between 1 and 5 images
  validates_attachment_count_of :images, minimum: 1, maximum: 5

  # Custom message
  validates_attachment_count_of :images,
    maximum: 5,
    message: "You can upload at most 5 images"
end
```

## Combining Validations

Apply multiple validations to the same attachment:

```crystal
class Document < Grant::Base
  include Gemma::Grant::Attachable
  include Gemma::Grant::AttachmentValidators

  has_one_attached :file

  # Must be present
  validates_attachment_presence_of :file

  # Size between 1KB and 10MB
  validates_attachment_size_of :file,
    minimum: 1_000,
    maximum: 10_000_000

  # Must be a PDF
  validates_attachment_type_of :file, accept: "application/pdf"
end
```

## Conditional Validation

Use standard Grant validation conditions. These two rules replace the avatar's single size
rule, and `is_premium` is a `Bool` column of the model:

```crystal
# Premium users can upload larger avatars
validates_attachment_size_of :avatar, maximum: 10_000_000, if: :is_premium
validates_attachment_size_of :avatar, maximum: 5_000_000, unless: :is_premium
```

## Custom Validators

Create custom validation logic:

```crystal
class Photo < Grant::Base
  include Gemma::Grant::Attachable

  has_one_attached :image, uploader: ImageUploader

  validate :image_aspect_ratio

  private def image_aspect_ratio
    dimensions = image.try(&.dimensions)
    return unless dimensions

    width, height = dimensions

    # Require 16:9 aspect ratio (with tolerance)
    unless (1.7..1.8).includes?(width / height)
      errors.add(:image, "must have a 16:9 aspect ratio")
    end
  end
end
```

### Virus Scanning

```crystal
class Upload < Grant::Base
  include Gemma::Grant::Attachable

  has_one_attached :file

  validate :scan_for_viruses

  private def scan_for_viruses
    return unless file_changed?

    file.try &.download do |tempfile|
      status = Process.run("clamscan", ["--no-summary", tempfile.path])
      errors.add(:file, "failed virus scan") unless status.success?
    end
  end
end
```

## Error Messages

Access validation errors:

```crystal
user = User.new(name: "Alice")
user.avatar = large_file

unless user.valid?
  user.errors[:avatar].each do |error|
    puts error  # => "is too large (maximum is 5000000 bytes)"
  end
end
```

### Display in Views

The forms on these pages already list every error. To show one field's errors beside its
input instead:

```ecr
<% if @user.errors[:avatar].any? %>
  <div class="alert alert-danger">
    <% @user.errors[:avatar].each do |error| %>
      <p>Avatar <%= HTML.escape(error) %></p>
    <% end %>
  </div>
<% end %>
```

## MIME Type Detection

Gemma reads the type from the file's bytes, not from its name. To recognize more types,
such as Word documents, choose another analyzer with the DetermineMimeType plugin:

```crystal
class DocumentUploader < Gemma::Uploader
  include Gemma::Plugins::DetermineMimeType

  def self.mime_type_tool : Gemma::Plugins::DetermineMimeType::Tools
    Gemma::Plugins::DetermineMimeType::Tools::File
  end
end

class Document < Grant::Base
  include Gemma::Grant::Attachable
  include Gemma::Grant::AttachmentValidators

  has_one_attached :file, uploader: DocumentUploader

  validates_attachment_type_of :file, accept: [
    "application/pdf",
    "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
  ]
end
```

### Analyzer Options

| Analyzer | Description |
|----------|-------------|
| `MagicBytes` | Gemma's own check of the bytes (default) |
| `File` | Uses the system `file` command, which must be installed |
| `Mime` | For bytes Gemma does not recognize, trusts the file name's extension |
| `ContentType` | For bytes Gemma does not recognize, trusts the browser's Content-Type header |

## Best Practices

### 1. Always Validate Content Type

Give every attachment an accept list. With the public store it is the one that keeps
scripts off your site:

```crystal
validates_attachment_type_of :avatar, accept: ["image/jpeg", "image/png"]
```

### 2. Set Reasonable Size Limits

Prevent resource exhaustion:

```crystal
# Avatars: 2-5 MB
validates_attachment_size_of :avatar, maximum: 5_000_000

# Documents: 10-50 MB
validates_attachment_size_of :document, maximum: 50_000_000

# Videos: Set based on your infrastructure
validates_attachment_size_of :video, maximum: 500_000_000
```

### 3. Validate Before Processing

Check files before expensive operations:

```crystal
class Video < Grant::Base
  include Gemma::Grant::Attachable
  include Gemma::Grant::AttachmentValidators

  has_one_attached :file

  validates_attachment_type_of :file, accept: "video/*"
  validates_attachment_size_of :file, maximum: 500_000_000

  after_save :transcode_video

  private def transcode_video
    # Only runs if validations pass
    # Safe to process the file
  end
end
```

### 4. Provide Helpful Error Messages

Guide users to fix issues:

```crystal
validates_attachment_size_of :avatar,
  maximum: 5_000_000,
  message: "must be smaller than 5MB. Try compressing your image."

validates_attachment_type_of :avatar,
  accept: ["image/jpeg", "image/png"],
  message: "must be a JPEG or PNG file. Other formats are not supported."
```
