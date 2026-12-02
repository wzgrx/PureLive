import 'package:live_core/src/sites/xiaohongshu/xiaohongshu_identity.dart';
import 'package:live_net/live_net.dart';

/// The verified isolated website compatibility path. Shared browser users
/// are maintained independently of the optional direct HTTP live API.
abstract interface class XiaohongshuGuest implements XiaohongshuPushApi {
  /// The current public categories as JSON text.
  Future<String> categories({CancelToken? cancel});

  /// A caller-owned category and opaque cursor request.
  Future<String> directory({required String category, required String cursor, CancelToken? cancel});

  @override
  Future<XiaohongshuPushIdentity> pushIdentity(String roomId, {bool refresh = false, CancelToken? cancel});
}
