import 'dart:async';

enum NumberSection64 { pre, integer, decimal, fraction, post }

enum NumberPartKind64 { digit, group, decimal, literal }

final class NumberPart64 {
  const NumberPart64({
    required this.key,
    required this.section,
    required this.kind,
    required this.text,
    required this.pos,
    this.digit,
  });

  final String key;
  final NumberSection64 section;
  final NumberPartKind64 kind;
  final String text;
  final int pos;
  final int? digit;

  @override
  bool operator ==(Object other) =>
      other is NumberPart64 &&
      key == other.key &&
      section == other.section &&
      kind == other.kind &&
      text == other.text &&
      pos == other.pos &&
      digit == other.digit;

  @override
  int get hashCode => Object.hash(key, section, kind, text, pos, digit);
}

final class NumberParts64 {
  const NumberParts64._({
    required this.raw,
    required this.pre,
    required this.integer,
    required this.decimal,
    required this.fraction,
    required this.post,
    required this.numericValue,
  });

  final String raw;
  final String pre;
  final List<NumberPart64> integer;
  final String decimal;
  final List<NumberPart64> fraction;
  final String post;
  final double? numericValue;

  bool get hasNumber =>
      integer.any((p) => p.digit != null) ||
      fraction.any((p) => p.digit != null);

  static final _core = RegExp(
    r'\d+(?:[,_\u2009\u202f\u00a0]\d+)*(?:\.\d*)?|\.\d+',
  );
  static final _nonDigit = RegExp(r'\D');
  static final _sign = RegExp(r'^[+-]+');

  factory NumberParts64.parse(String text, {double? numericValue}) {
    final match = _core.firstMatch(text);
    final pre = text.substring(0, match?.start ?? text.length);
    final fields = (match?[0] ?? '').split('.');
    final whole = fields.first;
    final decimals = fields.length == 2 ? fields.last : '';

    // Count only digits to the right, so a group never shifts a place.
    final digits = whole.replaceAll(_nonDigit, '');
    final integer = <NumberPart64>[];
    var pos = digits.length;
    for (var i = 0; i < whole.length; i++) {
      final digit = int.tryParse(whole[i]);
      if (digit != null) pos--;
      integer.add(
        NumberPart64(
          key: digit == null ? 'grp:$pos' : 'int:$pos',
          section: NumberSection64.integer,
          kind: digit == null ? NumberPartKind64.group : NumberPartKind64.digit,
          text: whole[i],
          pos: pos,
          digit: digit,
        ),
      );
    }
    final fraction = List<NumberPart64>.unmodifiable([
      for (var i = 0; i < decimals.length; i++)
        NumberPart64(
          key: 'frac:$i',
          section: NumberSection64.fraction,
          kind: NumberPartKind64.digit,
          text: decimals[i],
          pos: i,
          digit: int.parse(decimals[i]),
        ),
    ]);
    final decimal = fields.length == 2 ? '.' : '';
    if (numericValue == null && match != null) {
      final sign = pre.trimLeft().startsWith('-') ? '-' : '';
      numericValue = double.parse('$sign$digits$decimal$decimals');
    }
    return NumberParts64._(
      raw: text,
      pre: pre,
      integer: List.unmodifiable(integer),
      decimal: decimal,
      fraction: fraction,
      post: text.substring(match?.end ?? text.length),
      numericValue: numericValue,
    );
  }

  // All other fields are derived from the original text.
  @override
  bool operator ==(Object other) =>
      other is NumberParts64 &&
      raw == other.raw &&
      numericValue == other.numericValue;

  @override
  int get hashCode => Object.hash(raw, numericValue);

  static int digitDelta(int fromDigit, int toDigit, int trend) {
    final delta = toDigit - fromDigit;
    if (trend > 0) return delta % 10;
    if (trend < 0) return -((-delta) % 10);
    if (delta > 5) return delta - 10;
    if (delta < -5) return delta + 10;
    return delta;
  }

  String get _prefixUnit => pre.trim().replaceFirst(_sign, '').trimLeft();

  Map<String, int?> get _places => {
    for (final part in integer.followedBy(fraction)) part.key: part.digit,
  };

  static NumberTransition64 diff(
    NumberParts64 previous,
    NumberParts64 next, {
    int? trendOverride,
  }) {
    final before = previous.numericValue;
    final after = next.numericValue;
    final trend = trendOverride?.clamp(-1, 1) ??
        (before == null || after == null || !before.isFinite || !after.isFinite
            ? 0
            : after.compareTo(before));
    final unitChanged = previous.post.trim() != next.post.trim() ||
        previous._prefixUnit != next._prefixUnit;
    final instant = !previous.hasNumber || !next.hasNumber || unitChanged;
    final oldPlaces = previous._places;
    final newPlaces = next._places;
    final deltas = <String, int>{};
    if (!instant) {
      for (final entry in newPlaces.entries) {
        final from = oldPlaces[entry.key];
        final to = entry.value;
        if (from != null && to != null) {
          deltas[entry.key] = digitDelta(from, to, trend);
        }
      }
    }
    return NumberTransition64._(
      previous: previous,
      next: next,
      trend: trend,
      unitChanged: unitChanged,
      shouldInstantReplace: instant,
      digitDeltas: Map.unmodifiable(deltas),
      enteredKeys: Set.unmodifiable(
        newPlaces.keys.where((key) => !oldPlaces.containsKey(key)),
      ),
      exitedKeys: Set.unmodifiable(
        oldPlaces.keys.where((key) => !newPlaces.containsKey(key)),
      ),
    );
  }
}

final class NumberTransition64 {
  const NumberTransition64._({
    required this.previous,
    required this.next,
    required this.trend,
    required this.unitChanged,
    required this.shouldInstantReplace,
    required this.digitDeltas,
    required this.enteredKeys,
    required this.exitedKeys,
  });

  final NumberParts64 previous;
  final NumberParts64 next;
  final int trend;
  final bool unitChanged;
  final bool shouldInstantReplace;
  final Map<String, int> digitDeltas;
  final Set<String> enteredKeys;
  final Set<String> exitedKeys;
}

final class NumberThrottle64<T> {
  NumberThrottle64({
    required void Function(T value) onEmit,
    this.minInterval = const Duration(milliseconds: 300),
    DateTime Function()? now,
    Timer Function(Duration, void Function())? createTimer,
  }) : _onEmit = onEmit,
       _now = now ?? DateTime.now,
       _createTimer = createTimer ?? Timer.new;

  final Duration minInterval;
  final void Function(T) _onEmit;
  final DateTime Function() _now;
  final Timer Function(Duration, void Function()) _createTimer;
  DateTime? _lastEmit;
  Timer? _timer;
  T? _pending;
  bool _disposed = false;

  bool get hasPending => _timer != null;
  bool get isDisposed => _disposed;

  void add(T value) {
    if (_disposed) return;
    final now = _now();
    final last = _lastEmit;
    if (last == null || now.difference(last) >= minInterval) {
      cancel();
      _lastEmit = now;
      _onEmit(value);
      return;
    }
    _pending = value;
    _timer ??= _createTimer(minInterval - now.difference(last), flush);
  }

  void flush() {
    if (_disposed || !hasPending) return;
    final value = _pending as T;
    cancel();
    _lastEmit = _now();
    _onEmit(value);
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
    _pending = null;
  }

  void dispose() {
    _disposed = true;
    cancel();
  }
}
