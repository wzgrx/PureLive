# PureLive cross_file0.4 compatibility

Upstream published source: https://pub.dev/packages/android_file_picker/versions/2.4.1
Archive SHA256: f7f2815a7da15596137b59ab398475d03d3f85f498b505432dce09fce0a942da
License: retained in LICENSE. Published runtime/native sources and public13.x/2.x APIs are preserved.

File picker Dart migration is adapted from https://github.com/vicajilau/flutter_file_picker/pull/2300 at64fcc8a55cc60dca1b962ad45cfe1fb0cf0547d7. Only cross_file-related runtime hunks are replayed onto the stable published versions; unrelated14.0 removals and native behavior changes are excluded. The name/path/bytes/URI APIs consumed by PureLive stay compatible.

Share packages are adapted to asynchronous XFile metadata and FileSystemXFile/scoped storage. Scoped resources are streamed to an isolated temporary folder before invoking the existing native share channel. Native Android/Apple/Windows implementations are unchanged. Web file names and MIME lookup follow cross_file0.4 metadata.

Dependency bounds now allow cross_file0.4 and its supported SDK floor. No patch changes the upstream cross_file implementation or invents a newer upstream package version. Root overrides select these reproducible local consumers. Regression and platform acceptance are verified by `apps/pure_live/test/plugins_test.dart` and `scripts/gate.sh`.

This runtime copy omits upstream example/test directories; their original contents are retained in the local upgrade audit, and project migration regression tests cover real file bytes, scoped URI types and streams, share arguments, cancellation and failed-copy cleanup. No pre-existing project tests were removed. PURELIVE_PATCH.diff contains the exact runtime/pubspec delta against the published archive.

## 2026-11-30 upstream refresh

Rebased the existing local compatibility and lifecycle changes onto the verified 2.2.2 pub archive (SHA-256 a4231d430c2d4f21a5024b69e7830309db79eac8ad20ddad03e7e721db42acb4). Upstream runtime changes are retained; no native SDK downgrade or local patch removal.

## 2026-12-03 explicit document export

The successful Android `ACTION_CREATE_DOCUMENT` result now returns the complete encoded `Uri.toString()` instead of the decoded path component. The 13.x Dart API returns `Uri`, so a content-provider result must retain its scheme, authority and escaped document identity. File writes, rename handling, cancellation and error handling are unchanged. This is a local native bridge fix, not a newer upstream version; normal Android builds and an owned-emulator save/readback remain required. Application-level fake-picker tests alone do not verify the native bridge.
