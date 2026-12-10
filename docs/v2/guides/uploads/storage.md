---
title: "Storage Backends"
section: "guides/uploads"
order: 20
description: "Configure FileSystem, S3, and Memory storage for file uploads"
written_for: {amber: 2.0.0-beta.10}
written_on: 2026-12-08
cites: [gemma:0.7.0]
---

# Storage Backends

> **Preview ecosystem guide:** Gemma was not part of the Amber 2.0.0-beta.10
> core web-app release gate, the release this guide was written for. Its package version, API, and platform support may
> change independently. Confirm a compatible official release before adding it
> to an application.
>
> These examples were compiled on December 8, 2026 with Gemma 0.7.0, the version
> [File Uploads](./) pins. The S3 examples were not run against a service.

Gemma supports multiple storage backends for flexibility across different environments. All storages implement the same interface, allowing you to switch backends without changing application code.

These are runtime uploads, not application assets. Logos, stylesheets,
JavaScript, fonts, and other release-owned files belong in [Asset
Pipeline](../assets/) and its build manifest. Never run user-controlled uploads
through an asset build or cache them under an immutable authored-asset URL.

## Where the examples go

Storage construction and Gemma-wide configuration belong in
`config/uploads.cr`. The generated application entry point loads top-level
`config/*` files before application source. Direct upload, URL, and metadata
operations belong in the controller, job, service, or spec that owns the file
operation. Test-only memory storage belongs in `spec/spec_helper.cr`. Directory
trees on this page describe runtime output, not source files to create by hand.

## Configuration

**File: `config/uploads.cr` — the complete private setup. Keep one `Gemma.configure`
block and extend it as storage needs grow.** An app that still has the Quick Start's
public store changes over with
[Switch to the private store](attachments.md#switch-to-the-private-store), which also moves
its saved files.

```crystal
require "gemma"

Gemma.configure do |config|
  # Temporary files
  config.storages["cache"] = Gemma::Storage::FileSystem.new("uploads", prefix: "cache")

  # Saved files
  config.storages["store"] = Gemma::Storage::FileSystem.new("uploads", prefix: "store")
end
```

With this setup both folders are private: Amber's generated static route serves only
`public/`. Send a saved file from an action that checks access first. To publish images, see
[Public images](#public-images).

**File: the application entry point, for example `src/my_app.cr` — retain
`require "../config/*"` before controllers and models.** If a migrated app does
not use that generated wildcard, explicitly require `../config/uploads`.

## FileSystem Storage

Store files on the local filesystem for development or a deliberately
single-host deployment with a persistent mounted disk, backups, and an explicit
delivery route. A container's writable layer and a release directory replaced
during deployment are not durable upload storage.

### Basic Configuration

```crystal
Gemma::Storage::FileSystem.new(
  "uploads"  # Base directory
)
```

This storage has no prefix, so `url` returns the file's full path on the server's
disk. Read such files in your code, and never put that URL in a page.

### Full Configuration

```crystal
Gemma::Storage::FileSystem.new(
  "uploads",                    # Base directory
  prefix: "attachments",        # Subdirectory prefix
  permissions: 0o644,           # File permissions (default)
  directory_permissions: 0o755, # Directory permissions (default)
  clean: true                   # Auto-clean empty directories (default)
)
```

### Options

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `directory` | String | Required | Base directory for file storage |
| `prefix` | String? | `nil` | Subdirectory within base directory, and the start of the path `url` returns |
| `permissions` | Int | `0o644` | UNIX permissions for files |
| `directory_permissions` | Int | `0o755` | UNIX permissions for directories |
| `clean` | Bool | `true` | Remove empty parent directories on delete |

### URL Generation

`url` starts at the prefix and leaves the directory out. For the private store above it
returns `/store/abc123.jpg`, which Amber answers with 404.

### Public images

This is the Quick Start's public store. Use it only when every attachment in the app is an
image you mean to publish: anyone with the address can open the files, including any you
move here from `uploads/store/`.

```crystal
storage = Gemma::Storage::FileSystem.new("public", prefix: "uploads")

# The file is public/uploads/abc123.jpg
storage.url("abc123.jpg")
# => "/uploads/abc123.jpg"

# With host
storage.url("abc123.jpg", host: "https://cdn.example.com")
# => "https://cdn.example.com/uploads/abc123.jpg"
```

Give every attachment a size and a type validation. Without the type validation a
visitor can upload an SVG or HTML file that runs scripts on your site:

```crystal
include Gemma::Grant::AttachmentValidators

validates_attachment_size_of :avatar, maximum: 5_000_000
validates_attachment_type_of :avatar, accept: ["image/jpeg", "image/png"]
```

Request the returned URL in a deployment smoke test. If it does not correspond
to the configured Amber route, use an authenticated download action or the
storage backend's own URL instead of guessing a prefix.

### Directory Structure

```
uploads/                  # the private setup above, on persistent storage
├── cache/                # temporary files (prefix: "cache")
│   └── abc123.jpg
└── store/                # saved files (prefix: "store")
    └── def456.pdf
```

Do not place the temporary cache under `public/`. If permanent uploads are
public, use an unpredictable immutable key or an authorization layer; never
trust the original filename as a safe path.

## S3 Storage

Store files in Amazon S3 or S3-compatible services (DigitalOcean Spaces, MinIO, etc.).

### Basic Configuration

```crystal
require "gemma"

client = Gemma::Storage::S3::Client.new(
  region: "us-east-1",
  aws_access_key: ENV["AWS_ACCESS_KEY_ID"],
  aws_secret_key: ENV["AWS_SECRET_ACCESS_KEY"]
)

Gemma::Storage::S3.new(
  bucket: "my-app-uploads",
  client: client
)
```

### Full Configuration

```crystal
storage = Gemma::Storage::S3.new(
  bucket: "my-app-uploads",
  client: client,
  prefix: "attachments",        # Key prefix in bucket
  public: false,                # Set public ACL on upload
  upload_options: {             # Default upload options
    "x-amz-acl" => "private",
    "Cache-Control" => "private, no-store"
  }
)
```

For a genuinely public object whose key changes with its contents, a long
`public, max-age=31536000, immutable` policy can be appropriate. Mutable object
keys need short revalidation. Private and presigned objects need a policy
appropriate to their access controls; do not copy the authored-asset cache
policy blindly.

### Options

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `bucket` | String | Required | S3 bucket name |
| `client` | Gemma::Storage::S3::Client | Required | S3 client instance |
| `prefix` | String? | `nil` | Key prefix for all objects |
| `public` | Bool | `false` | Make uploads publicly readable |
| `upload_options` | Hash | `{}` | Default headers for uploads |

### S3-Compatible Services

#### DigitalOcean Spaces

```crystal
client = Gemma::Storage::S3::Client.new(
  region: "nyc3",
  aws_access_key: ENV["SPACES_ACCESS_KEY"],
  aws_secret_key: ENV["SPACES_SECRET_KEY"],
  endpoint: "https://nyc3.digitaloceanspaces.com"
)

storage = Gemma::Storage::S3.new(
  bucket: "my-space",
  client: client,
  public: true  # Spaces URLs are typically public
)
```

#### MinIO

```crystal
client = Gemma::Storage::S3::Client.new(
  region: "us-east-1",
  aws_access_key: ENV["MINIO_ACCESS_KEY"],
  aws_secret_key: ENV["MINIO_SECRET_KEY"],
  endpoint: "http://localhost:9000"
)

storage = Gemma::Storage::S3.new(
  bucket: "uploads",
  client: client
)
```

### URL Generation

S3 storage generates presigned URLs:

```crystal
# Presigned URL: anyone who has it can open the file for one day
storage.url("abc123.jpg")
# => "https://bucket.s3.amazonaws.com/abc123.jpg?X-Amz-..."

# Shorter
storage.url("abc123.jpg", expires_in: 15.minutes)
```

### Public Access

```crystal
# Let anyone open every upload
storage = Gemma::Storage::S3.new(
  bucket: "public-assets",
  client: client,
  public: true  # Sets x-amz-acl: public-read
)
```

## Memory Storage

In-memory storage for testing. Files are not persisted.

```crystal
Gemma::Storage::Memory.new
```

### Testing Configuration

```crystal
# spec/spec_helper.cr
Gemma.configure do |config|
  config.storages["cache"] = Gemma::Storage::Memory.new
  config.storages["store"] = Gemma::Storage::Memory.new
end
```

## Environment-Based Configuration

Configure different storages per environment:

**File: `config/uploads.cr` — replace the earlier `Gemma.configure` block
with this environment-aware version; do not define both.** Development keeps the private
store. Before production changes to S3, copy its files from `uploads/store/` to `uploads/`
in the bucket.

```crystal
require "gemma"

Gemma.configure do |config|
  # Cache storage (same for all environments)
  config.storages["cache"] = Gemma::Storage::FileSystem.new(
    "uploads",
    prefix: "cache"
  )

  # Store storage (varies by environment)
  case ENV["AMBER_ENV"]?
  when "production"
    client = Gemma::Storage::S3::Client.new(
      region: ENV["AWS_REGION"],
      aws_access_key: ENV["AWS_ACCESS_KEY_ID"],
      aws_secret_key: ENV["AWS_SECRET_ACCESS_KEY"]
    )

    config.storages["store"] = Gemma::Storage::S3.new(
      bucket: ENV["S3_BUCKET"],
      client: client,
      prefix: "uploads"
    )

  when "test"
    config.storages["store"] = Gemma::Storage::Memory.new

  else # development
    config.storages["store"] = Gemma::Storage::FileSystem.new(
      "uploads",
      prefix: "store"
    )
  end
end
```

## Storage Interface

All storages implement these methods:

```crystal
# Upload a file
storage.upload(io, "path/to/file.jpg")

# Check if file exists
storage.exists?("path/to/file.jpg")  # => true/false

# Get file URL: presigned with S3; see URL Generation for FileSystem
storage.url("path/to/file.jpg")

# Open file for reading
storage.open("path/to/file.jpg")  # => IO

# Delete file
storage.delete("path/to/file.jpg")

# Get the full path on disk (FileSystem only)
storage.as(Gemma::Storage::FileSystem).path("path/to/file.jpg")
```

## Direct Usage

You can use storages directly without models:

```crystal
# Upload file
storage = Gemma.find_storage("store")
storage.upload(File.open("document.pdf"), "documents/report.pdf")

# Or via Gemma class
uploaded_file = Gemma.upload(File.open("photo.jpg"), "store")

# Access the file
uploaded_file.url       # URL to file, with S3 or the public store
uploaded_file.exists?   # Check existence
uploaded_file.delete    # Remove file
```

## Custom Metadata

Pass a file name and your own fields during upload. Gemma reads the size and type from
the file itself:

```crystal
uploaded_file = Gemma.upload(
  file,
  "store",
  filename: "report.pdf",
  metadata: {"department" => "sales"}
)

uploaded_file.metadata.extra["department"] # => "sales"
```

S3 sends the file name back in Content-Disposition, as `inline; filename="report.pdf"`.
It sends SVG and other files that can run scripts as downloads.

## Best Practices

### 1. Separate Cache and Store

Always configure both storages:

```crystal
config.storages["cache"] = ...  # Temporary uploads
config.storages["store"] = ...  # Permanent storage
```

### 2. Use Environment Variables

Never hardcode credentials:

```crystal
client = Gemma::Storage::S3::Client.new(
  region: ENV["AWS_REGION"],
  aws_access_key: ENV["AWS_ACCESS_KEY_ID"],
  aws_secret_key: ENV["AWS_SECRET_ACCESS_KEY"]
)
```

### 3. Set Appropriate Permissions

For the private store, let only the app's own system user read the files:

```crystal
config.storages["store"] = Gemma::Storage::FileSystem.new(
  "uploads",
  prefix: "store",
  permissions: 0o600,           # Owner read/write only
  directory_permissions: 0o700  # Owner full access only
)
```

### 4. Configure delivery for production

Prefer a URL produced by the configured storage backend. It can preserve
signatures, expiry, host, and key encoding. Do not form a CDN URL by concatenating
an arbitrary hostname with a path returned for a different origin.

```crystal
# With S3 or the public store, the backend owns URL generation.
avatar_url = user.avatar.try(&.url)
```

For public objects behind a CDN, configure the storage/CDN origin and public
host together, then test one upload, one fetch, one replacement, and one delete.
For private objects, use authenticated application delivery or time-limited
presigned URLs.

### 5. Clean Up Cache Periodically

Rejected uploads and unsaved forms leave their files in the cache. Delete files older
than a day on a schedule, for example from a daily cron job.

**Run from: the application root.**

```bash
find uploads/cache -type f -mmin +1440 -delete
```
