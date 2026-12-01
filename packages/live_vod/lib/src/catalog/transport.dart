import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';

/// A bounded anonymous public-page read. Account cookies are never attached.
Future<LiveResponse> catalogGet(
  LiveHttp http,
  String site,
  Uri uri, {
  required String referer,
  CancelToken? cancel,
}) async {
  final r = await http.send(
    LiveRequest(
      site: site,
      url: uri,
      cancel: cancel,
      timeout: const Duration(seconds: 15),
      headers: {'referer': referer, 'user-agent': HuyaApi.desktopUserAgent},
    ),
  );
  if ({403, 412, 429}.contains(r.status)) throw RiskControl(site, detail: 'Video catalog refused');
  if (r.status == 401) throw NeedsLogin(site, 'Video catalog requires login');
  if (r.status == 404) throw NotFound(site, 'Video category not found');
  if (!r.isSuccess) throw NetworkFailure(site, 'Video catalog HTTP ${r.status}');
  if (r.bytes.length > 8388608) throw ApiChanged(site, 'Video catalog response bounds');
  return r;
}
