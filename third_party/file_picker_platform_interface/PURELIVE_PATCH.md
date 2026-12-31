# PureLive cross_file0.4 compatibility

Upstream published source: https://pub.dev/packages/file_picker_platform_interface/versions/4.5.0
Archive SHA256: 9d94eb4c82bb1cc49a986fe8c463f320c65b429c0b47caa1d3e857645babb8d4
License: retained in LICENSE. Published runtime/native sources and public13.x/2.x APIs are preserved.

File picker Dart migration is adapted from https://github.com/vicajilau/flutter_file_picker/pull/2300 at64fcc8a55cc60dca1b962ad45cfe1fb0cf0547d7. Only cross_file-related runtime hunks are replayed onto the stable published versions; unrelated14.0 removals and native behavior changes are excluded. The name/path/bytes/URI APIs consumed by PureLive stay compatible.

Share packages are adapted to asynchronous XFile metadata and FileSystemXFile/scoped storage. Scoped resources are streamed to an isolated temporary folder before invoking the existing native share channel. Native Android/Apple/Windows implementations are unchanged. Web file names and MIME lookup follow cross_file0.4 metadata.

Dependency bounds now allow cross_file0.4 and its supported SDK floor. No patch changes the upstream cross_file implementation or invents a newer upstream package version. Root overrides select these reproducible local consumers. Regression and platform acceptance are verified by `apps/pure_live/test/plugins_test.dart` and `scripts/gate.sh`.

This runtime copy omits upstream example/test directories; their original contents are retained in the local upgrade audit, and project migration regression tests cover real file bytes, scoped URI types and streams, share arguments, cancellation and failed-copy cleanup. No pre-existing project tests were removed. PURELIVE_PATCH.diff contains the exact runtime/pubspec delta against the published archive.
