part of 'astra_providers.dart';

/// The daily VOD descriptor carries only numeric arrays and word operations.
/// Do not run page code or read account state to build the guest request.
Map<String, String> _vodForm(String body, String point, String video) {
  const mask = 0xffffffff, step = 0x9e3779b9;
  Never mismatch() => throw const Failure(Problem.malformed, '斗鱼回放参数已经变化');
  final scriptAt = body.indexOf('function ub98484234');
  if (scriptAt < 0) mismatch();
  final start = body.lastIndexOf('<script', scriptAt),
      end = body.indexOf('</script>', scriptAt);
  if (start < 0 || end < 0 || end - start > 131072) mismatch();
  final text = body.substring(start, end).replaceAll(RegExp(r'\s'), '');
  Map<String, List<int>> tables(String s) {
    final out = <String, List<int>>{};
    for (final m in RegExp(r'var(\w+)=\[([x0-9a-f,]+)\]').allMatches(s)) {
      final values = m[2]!.split(',');
      if (values.length > 4096 ||
          values.any(
            (t) => !RegExp(r'^(?:0x[\da-f]{1,8}|\d{1,10})$').hasMatch(t),
          ))
        mismatch();
      out[m[1]!] = values.map(int.parse).toList();
    }
    return out;
  }

  void transform(
    String ops,
    Uint32List words,
    List<int> constants,
    String target,
    String key,
  ) {
    if (ops.length > 122880) mismatch();
    for (final expr in ops.split(';')) {
      if (expr.isEmpty) continue;
      final dst = RegExp(r'^(\w+)\[(\d+)\]').firstMatch(expr);
      final param = RegExp(r'(\w+)\[(\d+)\]%16|(?:[+\-^])=(\w+)\[(\d+)\]')
          .firstMatch(expr);
      if (dst == null ||
          param == null ||
          dst[1] != target ||
          (param[1] ?? param[3]) != key)
        mismatch();
      final i = int.parse(dst[2]!), j = int.parse((param[2] ?? param[4])!);
      if (i >= words.length || j >= constants.length) mismatch();
      final x = words[i], c = constants[j];
      final op = expr.substring(dst.end);
      if (op.startsWith('+=')) {
        words[i] = x + c;
      } else if (op.startsWith('-=')) {
        words[i] = x - c;
      } else if (op.startsWith('^=')) {
        words[i] = x ^ c;
      } else if (op.startsWith('=(') && op.contains('|')) {
        final n = op.indexOf('<<') < op.indexOf('>>>') ? c & 15 : 32 - (c & 15);
        words[i] = (x << n) | (x >>> (32 - n));
      } else {
        mismatch();
      }
    }
  }

  final t = tables(text);
  final data = t.values.where((v) => v.length >= 16).firstOrNull ?? mismatch();
  final rounds = t['rk'] ?? mismatch(),
      key = t['k'] ?? mismatch(),
      salt = t['k2'] ?? mismatch();
  if (rounds.length * 2 != data.length ||
      key.length != 4 ||
      salt.length != 2 ||
      rounds.any((v) => v < 1 || v > 128))
    mismatch();
  final span = RegExp(r'v\[O\]\^=(0x[\da-f]+);\}').firstMatch(text);
  final last = RegExp(r'v\[0\]\^=(0x[\da-f]+);varstrc=').firstMatch(text);
  if (span == null || last == null) mismatch();
  final cutoff = text.indexOf('for(varI=0;', span.end);
  if (cutoff < span.end) mismatch();
  final seed = int.parse(span[1]!);
  final block = Uint32List.fromList(data.map((v) => v ^ seed).toList());
  transform(
    text.substring(span.end, cutoff),
    block,
    t['lk'] ?? mismatch(),
    'v',
    'lk',
  );
  int mix(int x, int sum, int idx) =>
      ((((x << 4) ^ (x >>> 5)) + x) ^ (sum + key[idx & 3])) & mask;
  int prior = int.parse(last[1]!);
  for (int i = 0; i < block.length; i += 2) {
    int a = block[i] ^ salt.first, b = block[i + 1] ^ salt.last;
    int sum = rounds[i ~/ 2] * step & mask;
    for (int r = rounds[i ~/ 2]; r > 0; r--) {
      b = (b - mix(a, sum, sum >>> 11)) & mask;
      sum = (sum - step) & mask;
      a = (a - mix(b, sum, sum)) & mask;
    }
    a ^= salt.last;
    b ^= salt.first;
    block[i] = a ^ prior;
    block[i + 1] = b ^ a;
    prior = b;
  }
  final values = latin1
      .decode(block.buffer.asUint8List())
      .replaceAll(RegExp(r'[\s\x00]'), '');
  final v = RegExp(r'"v=(\d{10,24})"').firstMatch(values)?[1] ?? mismatch();
  final k = tables(values)['k2'] ?? mismatch();
  const marker = 're[I*2+1]=v1;}';
  final first = values.indexOf(marker), limit = values.indexOf('{varhc=');
  if (k.length != 4 || first < 0 || limit < first + marker.length) mismatch();
  final rnd = Random.secure();
  final device = List.generate(
    32,
    (_) => rnd.nextInt(16).toRadixString(16),
  ).join();
  final ts = (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString();
  final hash = Uint8List.fromList(
    md5.convert(utf8.encode(point + device + ts + v)).bytes,
  );
  final words = hash.buffer.asUint32List();
  for (final i in [0, 2]) {
    for (int iter = 1; iter <= 32; iter++) {
      for (int side = 0; side < 2; side++) {
        final x = words[i + 1 - side];
        words[i + side] +=
            ((x << 4) + k[2 * side]) ^
            (x + (iter * step & mask)) ^
            ((x >>> 5) + k[2 * side + 1]);
      }
    }
  }
  transform(
    values.substring(first + marker.length, limit),
    words,
    k,
    're',
    'k2',
  );
  return {
    'vid': video,
    'did': device,
    'tt': ts,
    'v': v,
    'sign': hash.map((n) => n.toRadixString(16).padLeft(2, '0')).join(),
  };
}
