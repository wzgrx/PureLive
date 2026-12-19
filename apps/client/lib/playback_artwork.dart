part of 'device_playback.dart';

/// Never hand native notification or lock-screen services a remote address.
/// One cache subscription supplies a bounded still for the current owner.
final class _PlaybackArtwork {
  int _revision=0,_owner=0;
  Uri? _uri;
  CoverRequest? _request;
  typed.Uint8List? _image;

  int bind(Covers? covers,int id,Uri? uri) {
    if (_owner==id && _uri==uri) return _revision;
    _owner=id;
    final previous=_uri;
    _uri=uri;
    final revision=++_revision;
    _request?.release();
    _request=null;
    // A segmented video can change decoder without changing its cover.
    if (previous!=uri || id==0 || uri==null) _image=null;
    if (covers==null || id<=0 || uri==null) return revision;
    scheduleMicrotask(()=>_publish(covers,id,uri,revision));
    return revision;
  }

  Future<void> _publish(Covers covers,int id,Uri uri,int revision) async {
    bool current()=>id==_owner && revision==_revision && uri==_uri;
    if (!current()) return;
    try {
      var bytes=_image;
      if (bytes==null) {
        final request=covers.watch(uri);
        _request=request;
        final raw=await request.image.timeout(const Duration(seconds:12));
        if (!current() || raw==null || raw.isEmpty || raw.length>12582912) return;
        bytes=await _thumbnail(raw);
        if (!current() || bytes==null || bytes.isEmpty || bytes.length>524288) return;
        _image=bytes;
      }
      if (current()) {
        await DevicePlayback._channel.invokeMethod<bool>('artwork',{
          'id':id,'revision':revision,'image':bytes,
        });
      }
    } catch (_) {
      // Metadata and transport controls remain usable without a cover.
    } finally {
      if (current()) {
        _request?.release();
        _request=null;
      }
    }
  }

  Future<typed.Uint8List?> _thumbnail(typed.Uint8List bytes) async {
    final buffer=await ui.ImmutableBuffer.fromUint8List(bytes);
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? image;
    try {
      descriptor=await ui.ImageDescriptor.encoded(buffer);
      final w=descriptor.width,h=descriptor.height;
      if (w<1 || h<1 || w>8192 || h>8192 || w*h>16777216) return null;
      final scale=(256/(w>h?w:h)).clamp(0.0,1.0);
      codec=await descriptor.instantiateCodec(
          targetWidth:(w*scale).round().clamp(1,256).toInt(),
          targetHeight:(h*scale).round().clamp(1,256).toInt());
      image=(await codec.getNextFrame()).image;
      final png=await image.toByteData(format:ui.ImageByteFormat.png);
      return png==null?null:png.buffer.asUint8List(png.offsetInBytes,png.lengthInBytes);
    } finally {
      image?.dispose();
      codec?.dispose();
      descriptor?.dispose();
      buffer.dispose();
    }
  }
}
