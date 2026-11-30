/// Opens the original protocol and lets FFmpeg select its demuxer.
///
/// FFmpeg 9.1's MPEG-TS demuxer cannot consume RTP packet headers. The
/// bundled Android kernel therefore includes RTP/SDP too. Clear the old
/// forced MPEG-TS override on every open, including reused engines.
Future<void> openMpvMediaInput(
  Uri source, {
  required Future<void> Function(String name, String value) configure,
  required Future<void> Function(String input) open,
}) async {
  await configure('demuxer-lavf-format', '');
  await open(source.toString());
}

/// RTP may join before the next decodable video frame. Allow a bounded
/// initial wait for recoverable decoder logs; other inputs keep the normal
/// diagnostic window. This does not delay terminal or later runtime faults.
Duration? mpvDecoderStartupWindow(Uri source) => source.isScheme('rtp') ? const Duration(seconds: 5) : null;
