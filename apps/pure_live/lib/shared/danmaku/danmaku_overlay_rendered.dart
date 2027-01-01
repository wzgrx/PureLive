part of 'danmaku_overlay.dart';

/// A recorded message, shared by the danmaku showing it. Still pictures and
/// the words are drawn into [picture]; the animated ones play their frames in
/// the painter ([animatedSlots]), each on its own period.
///
/// A message may also be baked into a GPU bitmap ([_image]). The recording
/// stays alongside it until [_free] disposes both: a frame still being
/// rasterized may replay it, and a message that cannot be baked keeps drawing
/// it for good.
final class _Rendered {
  new(
    this._picture,
    this.width,
    this.height, {
    this.animatedSlots = const [],
    this.retained = const [],
    this.bakeRatio = 1,
    this.bakePad = _bakePadding,
  }) {
    // The frames stay while this message may still be drawn (its pictures
    // are dropped from the emoticon cache far sooner, 64 pictures to 96
    // messages): a released frame would crash `drawImageRect`.
    for (final frames in retained) {
      frames.retain();
    }
  }

  /// The vector recording survives reclamation of its idle bitmap.
  ui.Picture? _picture;
  final double width;
  final double height;

  /// Device pixels per logical pixel this recording bakes at, frozen when it
  /// was recorded (its cache key carries the same ratio), so a later DPR
  /// change cannot bake a queued recording at another scale.
  final double bakeRatio;

  /// Logical padding on each side of the recording.
  final double bakePad;

  /// The animated emoticons, left to right; empty when the message holds none.
  final List<_AnimatedSlot> animatedSlots;
  final List<_EmoteFrames> retained;

  /// The baked GPU bitmap; null while the vector [picture] draws the message.
  ui.Image? _image;

  /// The bitmap's claim on the shared budget, returned with the image.
  _BakeReservation? _reservation;

  /// Whether the recording may still be baked: false for a message over the
  /// size limits or after a failed bake.
  bool _bakeable = true;

  /// A bake is in flight: the [picture] stays until it is confirmed.
  bool _baking = false;

  /// The message is already waiting in the bake queue.
  bool _queuedForBake = false;

  int _users = 0;
  bool _cached = true;
  bool _freed = false;

  /// Whether the message draws its baked bitmap now.
  bool get baked => _image != null;

  /// The baked bitmap, or null while the vector recording draws it.
  ui.Image? get image => _image;

  /// The vector recording (kept for the message's lifetime).
  ui.Picture? get picture => _picture;

  /// Whether a bake may still be started for this message.
  bool get bakeable => _bakeable;

  /// Whether a bake is in flight.
  bool get baking => _baking;

  /// Whether the message was freed (its pictures must not be used again).
  bool get freed => _freed;

  /// How many danmaku draw this message now.
  int get users => _users;

  /// Keeps the cached recording available to draw and bake again.
  void releaseBitmap() {
    final image = _image;
    if (_users > 0 || _freed || image == null) return;
    image.dispose();
    _image = null;
    _reservation?.release();
    _reservation = null;
  }

  /// Frees the bitmap, the budget claim, the recording and the frames, once.
  /// A later `release` or `evict` must not dispose them again.
  void _free() {
    if (_freed) return;
    releaseBitmap();
    _freed = true;
    _picture?.dispose();
    _picture = null;
    for (final frames in retained) {
      frames.release();
    }
  }

  void release() {
    if (_users > 0) _users--;
    if (_users <= 0 && !_cached) _free();
  }

  void evict() {
    _cached = false;
    if (_users <= 0) _free();
  }
}
