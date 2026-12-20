part of 'recordings.dart';

/// Inspect only text carried by the saved FLV. No player clock, ASR session
/// or extra connection is involved. Unknown metadata stays out of the log.
final class _FlvCaptionTrack {
  final _rows = <({int stamp, String text, int? duration})>[];
  int _bytes = 0;
  bool _discard = false;
  String _language = 'auto';

  void accept(Uint8List data, int stamp) {
    if (_discard || data.isEmpty || data.first != 2) return;
    final input = _CaptionFields(data);
    var recognized = false;
    try {
      var event = input.stringValue();
      if (event == '@setDataFrame') event = input.stringValue();
      if (event != 'onTextData') return;
      recognized = true;
      _bytes += data.length;
      if (_rows.length >= 16000 || _bytes > 2 * 1024 * 1024) {
        throw const FormatException();
      }
      final fields = input.object();
      final text = fields['text'];
      final duration = fields['duration'];
      final lang = fields['language'] ?? fields['lang'];
      if (text is! String || text.length > 4096 ||
          (duration != null && (duration is! double || !duration.isFinite ||
              duration < 0 || duration > 3600))) {
        throw const FormatException();
      }
      if (lang is String && lang.trim().isNotEmpty) {
        final tag = lang.trim().toLowerCase();
        if (!RegExp(r'^[a-z]{2,3}(-[a-z0-9]{2,8})*$').hasMatch(tag) ||
            (_language != 'auto' && tag != _language)) {
          throw const FormatException();
        }
        _language = tag;
      }
      _rows.add((
        stamp: stamp, text: text.trim(),
        duration: duration is double && duration > 0 ? (duration * 1000).round() : null,
      ));
    } on FormatException {
      if (recognized) {
        _rows.clear();
        _discard = true;
      }
    }
  }

  _MappedCaptions? map(int origin, int start, int length) {
    if (_discard || _rows.isEmpty || length <= 0 || length >= 0x80000000) return null;
    int relative(int i) => (_rows[i].stamp - origin).toSigned(32) - start;
    final cues = <({int start, int end, String text})>[];
    for (var i = 0; i < _rows.length; i++) {
      final row = _rows[i];
      final at = relative(i);
      final next = i + 1 < _rows.length ? relative(i + 1) : null;
      if (next != null && next < at) return null;
      if (row.text.isEmpty || at >= length || next == at) continue;
      // A following cue or explicit clear can close an open interval.
      // Never stretch an unterminated last line to the end of a long film.
      final duration = row.duration;
      if (duration == null && next == null) return null;
      var end = duration == null ? next! : at + duration;
      if (next != null && next < end) end = next;
      if (end > length) end = length;
      if (end <= 0) continue;
      if (end <= at) return null;
      cues.add((start: at < 0 ? 0 : at, end: end, text: row.text));
    }
    return cues.isEmpty ? null : _MappedCaptions(length, _language, cues);
  }
}

/// Bounded AMF0 subset. Reject nested/ambiguous text tracks as a whole.
final class _CaptionFields {
  _CaptionFields(this.bytes) : view = ByteData.sublistView(bytes);
  final Uint8List bytes;
  final ByteData view;
  int _pos = 0;

  int _take(int n) {
    final at = _pos;
    if (n < 0 || n > bytes.length - at) throw const FormatException();
    _pos += n;
    return at;
  }

  int _byte() => bytes[_take(1)];
  String _string([bool long = false]) {
    final n = long ? view.getUint32(_take(4)) : view.getUint16(_take(2));
    if (n > 16384) throw const FormatException();
    final start = _take(n);
    return utf8.decode(Uint8List.sublistView(bytes, start, start + n));
  }

  String stringValue() {
    if (_byte() != 2) throw const FormatException();
    return _string();
  }

  Map<String, Object?> object() {
    final type = _byte();
    if (type == 8) {
      _take(4);
    } else if (type != 3) {
      throw const FormatException();
    }
    final fields = <String, Object?>{};
    while (true) {
      final key = _string();
      final kind = _byte();
      if (key.isEmpty && kind == 9 && _pos == bytes.length) return fields;
      if (fields.length >= 32 || fields.containsKey(key)) throw const FormatException();
      fields[key] = switch (kind) {
        0 => view.getFloat64(_take(8)),
        1 => _byte() != 0,
        2 => _string(),
        5 || 6 => null,
        12 => _string(true),
        _ => throw const FormatException(),
      };
    }
  }
}

const _captionFormat = 'astra-flv-text-1';

final class _MappedCaptions {
  const _MappedCaptions(this.lengthMs, this.language, this.cues);
  final int lengthMs;
  final String language;
  final List<({int start, int end, String text})> cues;

  ({Uint8List bytes, String digest}) encode(String id, String attempt) {
    final out = BytesBuilder(copy: false);
    for (final cue in cues) {
      out.add(utf8.encode(jsonEncode({
        'recordingId': id, 'attemptId': attempt, 'committed': true,
        'startUs': cue.start * 1000, 'endUs': cue.end * 1000, 'sourceText': cue.text,
      }) + '\n'));
    }
    final bytes = out.takeBytes();
    return (bytes: bytes, digest: sha256.convert(bytes).toString());
  }
}

/// Final manifest is the commit point. A partial, replaced or truncated
/// source track must never look like a complete set of original subtitles.
Future<bool> matchesRecordedText(File media, File log, Map<String, dynamic> row) async {
  if (row['format'] != _captionFormat || row['file'] != media.uri.pathSegments.last ||
      row['recordingId'] != row['file']) return false;
  final stat = await media.stat();
  if (stat.type != FileSystemEntityType.file || row['size'] != stat.size ||
      stat.modified.microsecondsSinceEpoch != row['modifiedUs'] ||
      await FileSystemEntity.type(media.path, followLinks: false) != FileSystemEntityType.file ||
      await FileSystemEntity.type(log.path, followLinks: false) != FileSystemEntityType.file ||
      await log.length() != row['logSize'] || await log.length() > 16 * 1024 * 1024) return false;
  final sample = await _ExportTickets._movieIdentity(
    media, media.uri.pathSegments.last, stat.size, bindPath: false,
  );
  if (sample == null || sample != row['sample']) return false;
  final hash = await sha256.bind(log.openRead()).single;
  return hash.toString() == row['logHash'];
}

/// Written beside the local muxer's private MP4 before its pair receipt.
/// Only that receipt can authorize completing an interrupted publication.
/// The recording directory supplies neither arbitrary paths nor timecodes.
final class _TextStage {
  const _TextStage(this.file, this.attempt, this.language, this.duration,
      this.size, this.digest, this.modifiedUs);

  final File file;
  final String attempt, language, digest;
  final int duration, size, modifiedUs;

  Map<String, Object> get receipt => {
    'duration': duration, 'language': language, 'size': size,
    'hash': digest, 'modifiedUs': modifiedUs,
  };

  static _TextStage? restore(File media, String key, Map<String,dynamic>? pair) {
    final leaf = pair?['staged'], row = pair?['text'];
    if (row is! Map || leaf is! String || !leaf.startsWith(key + '.repack-') ||
        !const {'.flv', '.flv.part'}.any((ext) => pair?['source'] == key + ext)) return null;
    final match = RegExp(r'^[0-9]+\.repack-([0-9]{1,20})-local\.mp4$').firstMatch(leaf);
    final lang = row['language'], hash = row['hash'], size = row['size'];
    final duration = row['duration'], modified = row['modifiedUs'];
    if (match == null || lang is! String || lang.length > 35 ||
        !RegExp(r'^[a-z]{2,3}(-[a-z0-9]{2,8})*$|^auto$').hasMatch(lang) ||
        hash is! String || !RegExp(r'^[0-9a-f]{64}$').hasMatch(hash) ||
        size is! int || size < 1 || size > 16 * 1024 * 1024 ||
        duration is! int || duration < 1000 || duration >= 0x80000000 * 1000 ||
        modified is! int) return null;
    return _TextStage(File(_under(media.parent, leaf + '.captions')),
        'flv-' + match[1]!, lang, duration, size, hash, modified);
  }

  Future<bool> matches(File path) async {
    if (await FileSystemEntity.type(path.path, followLinks: false) != FileSystemEntityType.file ||
        await path.length() != size) return false;
    return (await sha256.bind(path.openRead(0, size)).single).toString() == digest &&
        await path.length() == size;
  }

  Future<void> discard() async {
    try {
      if (await matches(file)) await file.delete();
    } on FileSystemException {}
  }
}

extension _RecordedText on DiskArchive {
  Future<_TextStage?> _prepareText(String key, File candidate, _MappedCaptions track,
      String stamp, FileStat stat) async {
    final temp = File(candidate.path + '.captions');
    var created = false;
    try {
      if (track.language.length > 35 ||
          await FileSystemEntity.type(_side(key, 'timeline.json').path, followLinks: false) != FileSystemEntityType.notFound ||
          await FileSystemEntity.type(_side(key, 'captions.jsonl').path, followLinks: false) != FileSystemEntityType.notFound) return null;
      final attempt = 'flv-' + stamp;
      final id = key + '.mp4';
      final content = await Isolate.run(() => track.encode(id, attempt));
      if (content.bytes.length > 16 * 1024 * 1024) return null;
      await temp.create(exclusive: true);
      created = true;
      await temp.writeAsBytes(content.bytes, flush: true);
      return _TextStage(temp, attempt, track.language, track.lengthMs * 1000,
          content.bytes.length, content.digest, stat.modified.microsecondsSinceEpoch);
    } catch (_) {
      if (created) {
        try { await temp.delete(); } on FileSystemException {}
      }
      return null;
    }
  }

  // The manifest is published last. A kill between either rename and the
  // receipt write leaves enough information to finish without re-encoding.
  Future<void> _finishText(String key, {_TextStage? prepared}) async {
    final id = key + '.mp4';
    final media = _path(id);
    final log = _side(key, 'captions.jsonl');
    final manifest = _side(key, 'timeline.json');
    try {
      if (await FileSystemEntity.type(manifest.path, followLinks: false) != FileSystemEntityType.notFound) return;
      var stage = prepared;
      if (stage == null) {
        final pair = await this._receipt(this._pair(id), 'astra-pair-1', id);
        stage = _TextStage.restore(media, key, pair);
        if (stage == null || !await this._matchesBytes(pair, media, id, await media.length())) return;
      }
      final stat = await media.stat();
      if (stat.type != FileSystemEntityType.file ||
          stat.modified.microsecondsSinceEpoch != stage.modifiedUs ||
          await recordingMovieDurationUs(media) != stage.duration) return;
      final sample = await _ExportTickets._movieIdentity(media, id, stat.size, bindPath: false);
      if (sample == null) return;
      final kind = await FileSystemEntity.type(log.path, followLinks: false);
      if (kind == FileSystemEntityType.notFound) {
        if (!await stage.matches(stage.file) ||
            await FileSystemEntity.type(log.path, followLinks: false) != FileSystemEntityType.notFound) return;
        await stage.file.rename(log.path);
      } else if (kind != FileSystemEntityType.file ||
          await FileSystemEntity.type(stage.file.path, followLinks: false) != FileSystemEntityType.notFound ||
          !await stage.matches(log)) {
        // Never adopt a namesake while our own staged file still exists.
        return;
      }
      final after = await media.stat();
      if (after.size != stat.size || after.modified != stat.modified) return;
      await this._commitReceipt(manifest, {
        'format': _captionFormat, 'file': id, 'size': stat.size,
        'modifiedUs': stage.modifiedUs, 'sample': sample,
        'logSize': stage.size, 'logHash': stage.digest,
        'version': 1, 'recordingId': id, 'attemptId': stage.attempt,
        'sourceLanguage': stage.language, 'targetLanguage': '',
        'finalized': true, 'hasValidRemuxMapping': true, 'finalDurationUs': stage.duration,
        'segments': [
          {'segmentIndex': 0, 'startUs': 0, 'durationUs': stage.duration, 'included': true},
        ],
      });
    } catch (_) {
      // A disconnected disk must not invalidate the movie. A subsequent
      // scan can retry the private receipt while both identities match.
    }
  }

  Future<Map<String, dynamic>?> _ownedText(String key, File media) async {
    try {
      final row = await this._receipt(_side(key, 'timeline.json'), _captionFormat, key + '.mp4');
      if (row != null && await matchesRecordedText(media, _side(key, 'captions.jsonl'), row)) {
        return row;
      }
    } on FileSystemException {}
    return null;
  }

  Future<void> _retireText(String key, Map<String, dynamic> row) async {
    try {
      final id = key + '.mp4';
      final log = _side(key, 'captions.jsonl');
      final manifest = _side(key, 'timeline.json');
      final current = await this._receipt(manifest, _captionFormat, id);
      if (current == null || current['attemptId'] != row['attemptId'] ||
          current['logHash'] != row['logHash'] ||
          await FileSystemEntity.type(log.path, followLinks: false) != FileSystemEntityType.file ||
          await log.length() != row['logSize'] ||
          (await sha256.bind(log.openRead()).single).toString() != row['logHash']) return;
      await log.delete();
      await this._retireReceipt(manifest, _captionFormat, id);
    } on FileSystemException {}
  }
}
