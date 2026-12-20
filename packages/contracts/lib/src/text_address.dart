part of '../astra_contracts.dart';

enum LinkResource { playlist, schedule, web, retired }
enum LinkOperation { playlist, schedule, browser }

/// A text envelope is handled before looking for URLs or base64 room codes.
/// Decode one level at a time. A sync QR code is not a share envelope.
abstract final class SharedText {
  static const maxLength=16384;
  static final _wrapper=RegExp(r'^(?:purelive-share|purelive|mystyle):',caseSensitive:false);
  static final _scheme=RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:');
  static final _badEscape=RegExp(r'%(?![0-9a-fA-F]{2})');
  static const _retired={
    'huajiao.com','openrec.tv','flextv.co.kr','ttinglive.com','popkontv.com',
    'goodgame.ru','vkvideo.ru','vkplay.live','dailymotion.com','dai.ly',
    'rumble.com','nimo.tv','shopee.co.id','taobao.com','m.tb.cn',
  };

  static bool envelope(String value)=>_wrapper.hasMatch(value);
  static bool explicit(String value)=>_scheme.hasMatch(value) || value.contains('://');

  // A URI parser alone treats titles such as Re:Zero and JD:春日直播
  // as absolute URIs. Only admit a bare title here, never a host, path,
  // argument, app envelope or an opaque system/media scheme. Initial text
  // from another page still uses explicit() and awaits manual submission.
  static final _title=RegExp(
    r'^([A-Za-z][A-Za-z0-9]{0,31}):[ \u3000]*\p{L}[\p{L}\p{M}\p{N}\p{Zs}_-]*$',
    unicode:true,
  );
  static const _reserved={
    ...Station.mediaSchemes,'file','content','blob','data','intent','about','javascript',
    'ftp','ftps','sftp','ssh','ws','wss','mailto','tel','sms','geo','urn','magnet',
    'ipfs','market','otpauth','auth','oauth','token','password','key','sync',
    'direct','replay','iptv','xhsdiscover','sooplive',
  };

  static bool searchAddress(String value) {
    if (value.startsWith('//') || value.contains('://') || envelope(value)) return true;
    if (!_scheme.hasMatch(value)) return false;
    final prefix=_title.firstMatch(value)?[1];
    return prefix==null || _reserved.contains(prefix.toLowerCase());
  }

  static String? unwrap(String raw) {
    if (raw.length>maxLength) return null;
    var text=raw.trim();
    try {
      for (var depth=0;envelope(text);depth++) {
        if (depth==2 || _badEscape.hasMatch(text)) return null;
        final url=Uri.tryParse(text);
        if (url==null || url.userInfo.isNotEmpty || url.hasPort || url.hasFragment ||
            url.path=='/sync') return null;
        final inner=url.queryParametersAll['text']?.singleOrNull;
        if (inner==null || inner.trim().isEmpty || inner.contains('\x00')) return null;
        text=inner.trim();
      }
      return text;
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }

  /// Pure classification. Never fetch, inspect headers or rewrite query fields.
  /// A room and an official short URL always precede a generic web action.
  static LinkResource? resource(Uri? address,{bool room=false}) {
    if (address==null || room || !const {'http','https'}.contains(address.scheme) ||
        address.host.isEmpty || address.userInfo.isNotEmpty ||
        address.toString().length>maxLength || isShortRoomLink(address)) return null;
    final host=address.host.toLowerCase().replaceFirst(RegExp(r'\.$'),'');
    if (_retired.any((v)=>host==v || host.endsWith('.'+v))) return LinkResource.retired;
    final path=address.path.toLowerCase();
    if (const ['.m3u','.m3u8','.txt'].any(path.endsWith)) return LinkResource.playlist;
    if (const ['.xml','.gz','.json'].any(path.endsWith)) return LinkResource.schedule;
    return LinkResource.web;
  }
}
