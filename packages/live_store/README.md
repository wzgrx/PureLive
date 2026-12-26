# `packages/live_store`

Pure-Dart persistence layer: SQLite repositories, strongly-typed `Settings`, encrypted `SecretStore`, WebDAV/local backups, and 3.x migration.

## Responsibility

- Persist followed rooms, watch history/journal, tags, block lists, room schedules, playback preferences, and account metadata.
- Define every typed preference key and default in `Settings` (`lib/src/settings/settings.dart` + domain part files).
- Handle encrypted secrets (`SecretStore`), backup export/import (`BackupService`), WebDAV sync (`webdav.dart`), and legacy 3.x migration (`legacy/`).

## Dependency Rules

- **Allowed `live_*` deps**: `live_core` only.
- **Forbidden**: ANY Flutter SDK dependency or import; never depend on `live_net`, `live_ui`, `live_player`, or `apps/pure_live`.

## Core Entrypoints

- `lib/live_store.dart` — public barrel export.
- `lib/src/live_store.dart` & `lib/src/database.dart` — store facade and SQLite schema/migrations.
- `lib/src/settings/settings.dart` & `lib/src/settings/settings_*.dart` — typed setting keys, defaults, and `SettingsStore`.
- `lib/src/secrets.dart` & `lib/src/accounts.dart` — encrypted secret vault and account records.
- `lib/src/rooms.dart`, `lib/src/tags.dart`, `lib/src/block_lists.dart` — follows, history, tags, and filters.
- `lib/src/backup/backup_service.dart` & `lib/src/webdav.dart` — portable backup serialization and WebDAV client.

## Key Invariants

- Never export platform cookies, API keys, local caches, or device-only runtime flags in WebDAV or plain backups.
- Keep defaults upgrade-safe and preserve compatibility with prior backup formats.

## Test & Verification

```bash
(cd packages/live_store && dart test)
```
