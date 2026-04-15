# Locker (Swift)

Open-source file storage and knowledge platform — a self-hostable alternative to Dropbox and Google Drive with built-in search, document transcription, and an AI-powered knowledge base.

This is a **Swift port** of [Locker](https://github.com/zmeyer44/Locker), compiled to a single native binary using [Vapor](https://vapor.codes). The original TypeScript/Next.js application was ported to Swift for type safety, simpler deployment, and very limited runtime dependencies.   This does not use React, instead it uses HTMLX and Lit.

## Features

- **File Explorer** — Upload, organize, rename, move, and delete files and folders
- **Tags** — Organize files with color-coded, workspace-scoped tags and filter by them
- **Share Links** — Generate shareable links with optional password protection, expiration, and download limits
- **Upload Links** — Let others upload files to your storage without an account
- **Tracked Links** — Share links with built-in analytics (views, downloads, visitor info, referrers)
- **Knowledge Base** — AI-powered wiki that ingests tagged documents, supports chat, and links between pages
- **Plugins** — Extensible plugin system with built-in plugins for search, transcription, and Google Drive sync
- **Document Transcription** — AI-powered OCR/transcription for images and PDFs
- **Notifications** — In-app notification center
- **Workspaces** — Multi-tenant team collaboration with role-based access (owner, admin, member)
- **Workspace Invites** — Invite users via email with token-based onboarding flow
- **Storage Backends** — Local filesystem, AWS S3, and Cloudflare R2
- **BYOB (Bring Your Own Bucket)** — Workspace-level custom S3/R2 storage with encrypted credentials
- **S3-Compatible API** — Access files via rclone, Cyberduck, or any S3 client with SigV4 authentication
- **Storage Quotas** — Per-workspace storage limits with usage tracking
- **Virtual Bash Shell** — Read-only terminal over workspace files powered by [VirtualBash](https://github.com/nicktmro/VirtualBash) (ls, cat, grep, find, awk, jq, and 30+ more commands)
- **Google OAuth** — Sign in with Google alongside email/password authentication
- **SQLite Support** — Use SQLite for local development and testing without PostgreSQL

## Tech Stack

| Layer | Technology |
|---|---|
| Language | Swift 6 |
| Web Framework | [Vapor 4](https://vapor.codes) |
| ORM | [Fluent](https://docs.vapor.codes/fluent/overview/) (PostgreSQL + SQLite) |
| Templates | [Leaf](https://docs.vapor.codes/leaf/overview/) + [htmx](https://htmx.org) |
| Storage | [Soto](https://github.com/soto-project/soto) (AWS S3 / Cloudflare R2) |
| Cryptography | [Swift Crypto](https://github.com/apple/swift-crypto) (AES-256-GCM, HMAC-SHA256, bcrypt) |
| Shell | [VirtualBash](https://github.com/nicktmro/VirtualBash) (sandboxed bash interpreter) |
| Email | [Resend](https://resend.com) API |

## Getting Started

### Prerequisites

- [Swift 6.0+](https://swift.org/download/) (Xcode 16+ on macOS)
- PostgreSQL 16+ **or** SQLite (for local development)

### 1. Clone and build

```bash
git clone <repo-url> && cd LockerSwift
swift build
```

### 2. Start with SQLite (no database setup required)

```bash
DB_DRIVER=sqlite swift run App
```

### 3. Start with PostgreSQL

```bash
# Start PostgreSQL (e.g. via Docker)
docker run -d --name locker-db -e POSTGRES_PASSWORD=postgres -p 5432:5432 postgres:16

# Run the app (migrations run automatically)
DATABASE_URL=postgresql://postgres:postgres@localhost:5432/postgres swift run App
```

Open [http://localhost:8080](http://localhost:8080), create an account, and start uploading files.

## Configuration

All configuration is via environment variables. Defaults work for local development.

### Database

| Variable | Default | Description |
|---|---|---|
| `DB_DRIVER` | `postgres` | Database driver: `postgres` or `sqlite` |
| `DATABASE_URL` | `postgresql://postgres:postgres@localhost:5432/locker` | PostgreSQL connection string |
| `SQLITE_PATH` | `locker.sqlite` | SQLite file path (use `:memory:` for ephemeral) |

### Storage

| Variable | Default | Description |
|---|---|---|
| `STORAGE_PROVIDER` | `local` | Storage backend: `local`, `s3`, or `r2` |
| `LOCAL_BLOB_DIR` | `./local-blobs` | Local storage directory |
| `AWS_ACCESS_KEY_ID` | — | AWS S3 access key |
| `AWS_SECRET_ACCESS_KEY` | — | AWS S3 secret key |
| `AWS_REGION` | `us-east-1` | AWS region |
| `S3_BUCKET` | `locker` | S3 bucket name |
| `R2_ACCOUNT_ID` | — | Cloudflare account ID |
| `R2_ACCESS_KEY_ID` | — | R2 access key |
| `R2_SECRET_ACCESS_KEY` | — | R2 secret key |
| `R2_BUCKET` | `locker` | R2 bucket name |

### Authentication

| Variable | Default | Description |
|---|---|---|
| `GOOGLE_CLIENT_ID` | — | Google OAuth client ID |
| `GOOGLE_CLIENT_SECRET` | — | Google OAuth client secret |
| `APP_URL` | `http://localhost:8080` | Public URL (for OAuth callbacks and email links) |

### Email

| Variable | Default | Description |
|---|---|---|
| `RESEND_API_KEY` | — | Resend API key (email sending disabled if unset) |
| `EMAIL_FROM` | `Locker <noreply@locker.app>` | Sender address |

### AI / Knowledge Base

| Variable | Default | Description |
|---|---|---|
| `AI_GATEWAY_URL` | — | AI gateway endpoint for KB chat (OpenAI-compatible) |
| `AI_GATEWAY_API_KEY` | — | API key for the AI gateway |

### Security

| Variable | Default | Description |
|---|---|---|
| `S3_API_KEY_ENCRYPTION_SECRET` | `locker-dev-encryption-secret` | AES-256-GCM key for encrypting S3 API keys and BYOB credentials |

## Project Structure

```
LockerSwift/
├── Package.swift
├── Sources/
│   ├── App/                        Vapor application
│   │   ├── Controllers/            Route controllers (15)
│   │   ├── Middleware/              Auth + workspace middleware
│   │   ├── VFS/                    Virtual filesystem + shell sessions
│   │   └── Resources/Views/        Leaf templates (29)
│   ├── LockerCore/                 Types, constants, encryption, helpers
│   ├── LockerDatabase/             Fluent models (30) + migrations
│   ├── LockerStorage/              StorageProvider protocol + adapters
│   ├── LockerEmail/                Resend client + email templates
│   ├── LockerS3API/                SigV4 verification + XML builders
│   └── LockerPlugins/              Plugin handler protocol + built-in plugins
├── Tests/
└── Resources/Public/               Static assets (htmx.min.js)
```

## Virtual Bash Shell

The built-in terminal provides a read-only shell over workspace files. The directory tree is built from the database and file contents are fetched lazily from storage.

Supported commands include: `ls`, `cat`, `grep`, `rg`, `find`, `head`, `tail`, `wc`, `sort`, `uniq`, `sed`, `awk`, `jq`, `tree`, `du`, `diff`, `cut`, `paste`, `tr`, `base64`, `sha256sum`, and more.

```
/ $ ls
Documents/  Images/  report.pdf

/ $ cat Documents/notes.md
# Meeting Notes
...

/ $ grep -r "TODO" Documents/
Documents/notes.md:3:- TODO: follow up
```

## Differences from the TypeScript Version

This Swift port maintains feature parity with the original, with these intentional differences:

- **Server-rendered UI** — Leaf templates + htmx instead of React. Zero JavaScript required for core functionality.
- **Single binary** — No Node.js, no npm, no build step. One `swift build` produces a self-contained executable.
- **SQLite support** — Use SQLite for development and testing without running PostgreSQL.
- **No Vercel Blob** — Dropped as a storage backend (Vercel-specific). Use S3 or R2 instead.
- **Simplified file viewers** — Files are downloaded rather than previewed in-browser (PDF.js, DOCX viewer dropped with the JS-free approach).

## License

MIT — see [LICENSE](LICENSE) for details.

Based on [Locker](https://github.com/zmeyer44/Locker) by Zach Meyer.
