part of 'astra_providers.dart';

/// Only interpret time fields whose meaning is known for this source. The
/// same parameter can be an absolute date on one platform and a duration on
/// another. Ignore ambiguous, implausible or malformed metadata.
abstract final class _MediaDeadlines {
  static final _decimal = RegExp(r'^[0-9]{1,12}$');
  static final _hex = RegExp(r'^[0-9a-fA-F]{1,12}$');
  static final _cc = RegExp(r'(?:^|&)auth_key=([0-9]{9,12})-');
  static final _chzzk = RegExp(r'hdntl=exp=([0-9]{9,12})(?:~|/|$)');
  static final _master = RegExp(r'(?:^|~)exp=([0-9]{9,12})(?:~|$)');

  static MediaValidity? of(String site, Uri uri, {String? format,
      MediaValidity? parent, DateTime? issued, bool periodic = false}) {
    final now = (issued ?? DateTime.now()).toUtc();
    final path = uri.path.toLowerCase();
    final hls = format == 'hls' || path.endsWith('.m3u8');
    final flv = format == 'flv' || path.endsWith('.flv');
    String? single(String key) {
      final fields = uri.queryParametersAll[key];
      return fields?.length == 1 ? fields!.single : null;
    }
    int? number(String? text, {bool hex = false}) {
      if (text == null || !(hex ? _hex : _decimal).hasMatch(text)) return null;
      return int.tryParse(text, radix: hex ? 16 : 10);
    }
    DateTime? fromSeconds(int? seconds) {
      if (seconds == null || seconds < 946684800 || seconds >= 4102444800) return null;
      return DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
    }
    MediaValidity? absolute(DateTime? end, {int lead = 600, bool cuts = false}) {
      if (end == null) return null;
      final life = end.difference(now);
      final quarter = life.isNegative ? Duration.zero : life ~/ 4;
      final cap = Duration(seconds: lead);
      return MediaValidity(end.subtract(quarter < cap ? quarter : cap),
          invalidAt: end, mayDisconnect: cuts);
    }

    try {
      switch (site) {
        case 'cc':
        case 'acfun':
        case 'kilakila':
          final date = fromSeconds(number(_cc.firstMatch(uri.query)?.group(1)));
          return absolute(date, lead: site == 'cc' ? 60 : 600, cuts: site == 'kilakila' && hls);
        case 'bilibili':
        case 'missevan':
          return absolute(fromSeconds(number(single('expires'))),
              lead: 60, cuts: site == 'missevan' && hls);
        case 'yy':
          return flv ? absolute(fromSeconds(number(single('t'))), lead: 60) : null;
        case 'inke':
        case 'kugoulive':
          final value = number(single(site == 'inke' ? 'wsABStime' : 'txTime'), hex: true);
          return absolute(fromSeconds(value), lead: site == 'inke' ? 600 : 300);
        case 'douyu':
          final ttl = number(single('expire'));
          // A declared lifetime takes precedence. The optional five-minute
          // fallback applies only to FLV streams without a stated lifetime.
          if (ttl != null && ttl > 0 && ttl <= 86400 * 31) {
            return absolute(now.add(Duration(seconds: ttl)), lead: 45, cuts: true);
          }
          return periodic && flv
              ? absolute(now.add(const Duration(minutes: 5)), lead: 45, cuts: true)
              : null;
        case 'huya':
          // The web transport has a short reconnect window. Anchor relative
          // time to receipt and respect an earlier explicit deadline.
          final end = fromSeconds(number(single('wsTime'), hex: true))?.add(const Duration(minutes: 5));
          if ((!flv && !hls) || !(uri.host == 'huya.com' || uri.host.endsWith('.huya.com'))) {
            return absolute(end, lead: 30);
          }
          final transport = now.add(const Duration(seconds: 125));
          if (end != null && end.isBefore(transport)) return absolute(end, lead: 30, cuts: true);
          return MediaValidity(now.add(const Duration(seconds: 100)),
              invalidAt: transport, mayDisconnect: true);
        case 'chzzk':
          final seconds = number(_chzzk.firstMatch(uri.path)?.group(1)) ??
              number(_master.firstMatch(single('hdnts') ?? '')?.group(1));
          return absolute(fromSeconds(seconds), cuts: true) ?? parent;
        case 'pandalive':
          // This is a refresh recommendation, not an assertion of expiry.
          return MediaValidity(now.add(const Duration(minutes: 30)), mayDisconnect: true);
        case 'kuaishou':
          for (final key in const ['txTime', 'wsTime', 'hwTime', 'ty_Time']) {
            final value = single(key);
            if (value == null || value.length != 10 && value.length != 8) continue;
            final end = fromSeconds(number(value, hex: value.length == 8));
            if (end != null) return absolute(end);
          }
          return absolute(fromSeconds(number(_cc.firstMatch(uri.query)?.group(1))));
        case 'douyin':
          DateTime? plausible(int? seconds) {
            final date = fromSeconds(seconds);
            if (date == null || date.isBefore(now.subtract(const Duration(days: 1))) ||
                date.isAfter(now.add(const Duration(days: 31)))) return null;
            return date;
          }
          DateTime? timestamp(String? raw) =>
              plausible(number(raw)) ?? plausible(number(raw, hex: true));
          final direct = timestamp(single('expire')) ?? timestamp(single('volcTime'));
          if (direct != null) return absolute(direct);
          final start = number(single('wsTime'), hex: true);
          final life = number(single('keeptime'), hex: true);
          final end = start != null && life != null ? plausible(start + life) : null;
          return absolute(end ?? (uri.queryParameters.containsKey('k') ? timestamp(single('t')) : null));
        case 'tiktok':
          return absolute(fromSeconds(number(single('expire'))), lead: 3600);
        case 'youtube':
          final segments = uri.pathSegments;
          final i = segments.indexOf('expire');
          return absolute(fromSeconds(number(single('expire'))) ??
              (i >= 0 && i + 1 < segments.length ? fromSeconds(number(segments[i+1])) : null));
        default:
          return null;
      }
    } on FormatException {
      return parent;
    }
  }
}
