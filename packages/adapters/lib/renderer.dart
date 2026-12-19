import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:xml/xml.dart';
import 'local_exchange.dart';

/// Discover media renderers only, and bind every returned control endpoint
/// to the private address that originated the corresponding SSDP response.
class RendererSearch {
  RendererSearch(this.multicast);
  final Future<void> Function(bool active) multicast;
  static final _group = InternetAddress('239.255.255.250');
  static const _device='urn:schemas-upnp-org:device:MediaRenderer:1';
  static const _service='urn:schemas-upnp-org:service:AVTransport:1';
  final _pending=<Uri,({String id,int serial})>{};
  final _known=<Uri,Set<String>>{};
  final _failedAt=<Uri,int>{};
  final _devices=<String,_Renderer>{};
  final _sockets=<RawDatagramSocket>[];
  bool _active=false,_closed=false;
  int _round=0,_serial=0;
  Timer? _next,_timeout;
  late final _output=StreamController<List<CastTarget>>(onListen:_start,onCancel:_close);
  Stream<List<CastTarget>> get events=>_output.stream;

  Future<void> _start() async {
    try {
      await multicast(true);
      _active=true;
      if (_closed) { await _unlock();return; }
      final addresses=await LocalExchange.interfaces();
      for (final address in addresses.take(8)) {
        if (_closed) return;
        try {
          final channel=await RawDatagramSocket.bind(address,0);
          if (_closed) { channel.close();return; }
          _sockets.add(channel);
          channel.listen((event) {
            if (event!=RawSocketEvent.read || _closed) return;
            final packet=LocalExchange.receivePacket(channel);
            if (packet!=null) _receive(packet);
          },onError:(Object _) {});
        } on SocketException { continue; }
      }
      if (_closed) return;
      if (_sockets.isEmpty || !_request()) {
        throw const Failure(Problem.unavailable,'请连接局域网，并允许访问附近设备');
      }
      _timeout=Timer(const Duration(seconds:20),()=>unawaited(_close()));
      _next=Timer.periodic(const Duration(seconds:2),(_) {
        if (_closed || _request()) return;
        _output.addError(const Failure(Problem.transport,'搜索中断，请检查局域网连接'));
        unawaited(_close());
      });
    } catch (e) {
      if (!_closed) _output.addError(e is Failure?e:
          const Failure(Problem.unavailable,'搜索未启动，请检查局域网权限'));
      await _close();
    }
  }

  static bool _permitted(Uri uri) => {'http','https'}.contains(uri.scheme) &&
      uri.host.isNotEmpty && uri.userInfo.isEmpty && uri.port>=1 && uri.port<=65535 && !uri.hasFragment;

  bool _request() {
    final round=_round++;
    final targets=round==0?const ['ssdp:all',_device,_service]:
        [switch (round%5) {0=>'ssdp:all',1 || 3=>_device,_=>_service}];
    var sent=false;
    for (final type in targets) {
      final payload=ascii.encode('M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\n'
          'MAN: "ssdp:discover"\r\nMX: '+(round==0?'1':'3')+'\r\nST: '+type+'\r\n\r\n');
      for (final socket in _sockets) {
        try {
          if (socket.send(payload,_group,1900)==payload.length) sent=true;
        } on SocketException { continue; } on StateError { continue; }
      }
    }
    return sent;
  }

  void _publish() {
    if (!_closed) _output.add(List<CastTarget>.unmodifiable(_devices.values));
  }

  void _receive(Datagram packet) {
    if (packet.data.length>16384 || !LocalExchange.private(packet.address)) return;
    final lines=latin1.decode(packet.data).split('\n');
    final start=lines.first.trim().toUpperCase();
    final notice=start=='NOTIFY * HTTP/1.1';
    if (!notice && !RegExp(r'^HTTP/1\.[01] 200(?: |$)').hasMatch(start)) return;
    final fields=<String,String>{};
    for (final raw in lines.skip(1).take(64)) {
      if (raw.trim().isEmpty) break;
      final split=raw.indexOf(':');
      if (split<=0) continue;
      final name=raw.substring(0,split).trim().toLowerCase();
      if (name=='location' || name=='usn' || name=='nts') {
        final value=raw.substring(split+1).trim();
        if (value.length>2048 || fields.containsKey(name) && fields[name]!=value) return;
        fields[name]=value;
      }
    }
    final host=packet.address.address;
    final usn=(fields['usn']??'').split('::').first.trim().toLowerCase();
    final id=usn.isEmpty?'':host+'|'+usn;
    if (notice) {
      final type=fields['nts']?.toLowerCase();
      if (type=='ssdp:byebye') {
        if (id.isEmpty) return;
        _pending.removeWhere((url,hit)=>hit.id==id);
        _known.removeWhere((url,keys)=>keys.contains(id));
        if (_devices.remove(id)!=null) _publish();
        return;
      }
      if (type!='ssdp:alive' && type!='ssdp:update') return;
    }
    final url=Uri.tryParse(fields['location']??'');
    if (url==null || url.host!=host || !_permitted(url) ||
        _known.containsKey(url) || _pending.containsKey(url) || _failedAt[url]==_round ||
        _pending.length>=12 || _known.length+_pending.length>=96) return;
    final serial=++_serial;
    _pending[url]=(id:id,serial:serial);
    unawaited(_read(url,id,serial));
  }

  Future<void> _read(Uri url,String advertised,int serial) async {
    // A timeout or network change must release this request independently
    // of other descriptions. A late response cannot revive a departed TV.
    final client=HttpClient()..connectionTimeout=const Duration(seconds:3);
    _clients.add(client);
    bool current()=>!_closed && _pending[url]?.serial==serial;
    try {
      final result=await _getXml(client,url).timeout(const Duration(seconds:4));
      if (!current()) return;
      final root=result.$2?.rootElement;
      if (result.$1!=200 || root==null || root.name.local!='root') throw const FormatException();
      final device=root.childElements.where((n)=>n.name.local=='device').firstOrNull;
      if (device==null) throw const FormatException();
      final base=Uri.tryParse(_child(root,'URLBase'));
      final origin=base!=null && _permitted(base) && base.host==url.host?base:url;
      final found=<String>{};
      var changed=false;
      for (final node in [device,..._elements(device,'device').take(31)]) {
        final names=[
          _child(node,'friendlyName'),_child(device,'friendlyName'),
          _child(node,'modelName'),_child(device,'modelName'),
        ];
        final name=names.where((s)=>s.isNotEmpty && s.length<=150).firstOrNull??'DLNA';
        final udn=_child(node,'UDN').toLowerCase();
        for (final service in node.childElements.where((e)=>e.name.local=='serviceList')
            .expand((v)=>v.childElements).where((e)=>e.name.local=='service')) {
          final type=_child(service,'serviceType');
          if (!RegExp(r'^urn:schemas-upnp-org:service:AVTransport:[1-9]\d?$',caseSensitive:false).hasMatch(type)) continue;
          final action=_controlUrl(origin,_child(service,'controlURL'));
          if (action==null) continue;
          final id=udn.isNotEmpty && udn.length<=256?url.host+'|'+udn:
              identical(node,device) && advertised.isNotEmpty?advertised:action.toString();
          found.add(id);
          if (!_devices.containsKey(id) && _devices.length<64) {
            _devices[id]=_Renderer(id,name,action,type);
            changed=true;
          }
          break;
        }
      }
      _known[url]=found;
      _failedAt.remove(url);
      if (changed) _publish();
    } catch (_) {
      // Retry only when a later discovery round hears the receiver again.
      if (current()) {
        if (_failedAt.length>=96) _failedAt.remove(_failedAt.keys.first);
        _failedAt[url]=_round;
      }
    } finally {
      if (current()) _pending.remove(url);
      _clients.remove(client);
      client.close(force:true);
    }
  }

  final _clients=<HttpClient>{};
  static Uri? _controlUrl(Uri origin,String relative) {
    if (relative.isEmpty || relative.length>2048 || relative.contains('\\') ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(relative)) return null;
    // A libupnp path such as _urn:..._control is a relative path, even
    // though its first segment contains colons. Keep real schemes intact.
    final value=relative.startsWith('_urn:')?'./'+relative:relative;
    try {
      final action=origin.resolve(value);
      return action.host==origin.host && _permitted(action)?action:null;
    } on FormatException {
      return null;
    }
  }

  Future<void> _unlock() async {
    if (!_active) return;
    _active = false;
    try { await multicast(false); } catch (_) {}
  }
  Future<void> _close() async {
    if (_closed) return;
    _closed = true;
    _next?.cancel();
    _timeout?.cancel();
    for (final socket in _sockets) { socket.close(); }
    _pending.clear();
    for (final client in _clients.toList()) { client.close(force:true); }
    _clients.clear();
    await _unlock();
    if (!_output.isClosed) unawaited(_output.close());
  }
}

String _child(XmlElement e,String name) =>
    e.childElements.where((v) => v.name.local == name).firstOrNull?.innerText.trim() ?? '';
Iterable<XmlElement> _elements(XmlElement e,String name) =>
    e.descendants.whereType<XmlElement>().where((c) => c.name.local == name);
String _escape(String value) => String.fromCharCodes(value.runes.where((unit)=>
    unit==9 || unit==10 || unit==13 || unit>=32 && unit<=0xd7ff ||
    unit>=0xe000 && unit<=0xfffd || unit>=0x10000 && unit<=0x10ffff))
    .replaceAll('&','&amp;').replaceAll('<','&lt;')
    .replaceAll('>','&gt;').replaceAll('"','&quot;').replaceAll("'",'&apos;');

Future<(int,XmlDocument?)> _getXml(HttpClient client,Uri uri,
    {String? soap,String? body,void Function()? check}) async {
  check?.call();
  final request=await client.openUrl(soap==null?'GET':'POST',uri);
  try {
    check?.call();
  } catch (_) {
    request.abort();
    rethrow;
  }
  request.followRedirects=false;
  if (soap != null && body != null) {
    request.headers.set('SOAPAction','"' + soap + '"');
    request.headers.set('Content-Type','text/xml; charset="utf-8"');
    final payload = utf8.encode(body);
    request.contentLength = payload.length;
    request.add(payload);
  }
  final response = await request.close();
  final bytes = BytesBuilder(copy:false);
  await for (final chunk in response) {
    if (bytes.length + chunk.length > 524288) throw const FormatException();
    bytes.add(chunk);
  }
  final text=utf8.decode(bytes.takeBytes(),allowMalformed:true).trim();
  // Several receivers acknowledge a command with no SOAP arguments.
  // These are acknowledgements only, never evidence of playback.
  if (soap!=null && (text.isEmpty || text.toUpperCase()=='OK')) {
    return (response.statusCode,null);
  }
  if (RegExp(r'<!DOCTYPE|<!ENTITY',caseSensitive:false).hasMatch(text)) throw const FormatException();
  return (response.statusCode,XmlDocument.parse(text));
}

final class _DeviceError implements Exception {
  _DeviceError(this.code);
  final String code;
}

class _Renderer implements CastTarget {
  _Renderer(this.receiverId,this.title,this._endpoint,this._type);
  @override
  final String receiverId;
  @override
  final String title;
  final Uri _endpoint;
  final String _type;
  @override
  String get address => _endpoint.authority;

  Future<String> _send(String command,void Function()? check,[Map<String,String> data=const {}]) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds:3);
    try {
      final body = StringBuffer('<?xml version="1.0" encoding="utf-8"?>'
        '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
        's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body><u:')
        ..write(command)..write(' xmlns:u="')..write(_type)..write('"><InstanceID>0</InstanceID>');
      for (final field in data.entries) {
        body..write('<')..write(field.key)..write('>')..write(_escape(field.value))
            ..write('</')..write(field.key)..write('>');
      }
      body..write('</u:')..write(command)..write('></s:Body></s:Envelope>');
      final result=await _getXml(client,_endpoint,soap:_type+'#'+command,body:body.toString(),check:check)
          .timeout(const Duration(seconds:6));
      check?.call();
      final code=result.$1,root=result.$2?.rootElement;
      final success=code>=200 && code<300;
      if (root==null) {
        if (!success) throw _DeviceError('');
        return '';
      }
      final fault=root.name.local=='Fault'?root:_elements(root,'Fault').firstOrNull;
      if (fault!=null || !success) {
        throw _DeviceError(_elements(fault??root,'errorCode').firstOrNull?.innerText.trim()??'');
      }
      if (code==204) return '';
      final expected=command+'Response';
      final reply=root.name.local==expected?root:_elements(root,expected).firstOrNull;
      if (reply==null) throw const FormatException();
      return _child(reply,'CurrentTransportState');
    } on Failure {
      rethrow;
    } on _DeviceError {
      rethrow;
    } catch (_) {
      throw const Failure(Problem.transport,'投屏设备未正确应答，请检查连接');
    } finally { client.close(force:true); }
  }

  @override
  Future<void> load(Uri source,String name,{bool replace=false,void Function()? check,
      void Function()? stopped,void Function()? assigned}) async {
    check?.call();
    if (!CastTarget.accepts(source)) throw const Failure(Problem.unsupported,'当前线路不适合直连投屏');
    final path = source.path.toLowerCase();
    final mime = path.endsWith('.m3u8') ? 'application/vnd.apple.mpegurl' :
        path.endsWith('.mp4') ? 'video/mp4' : path.endsWith('.flv') ? 'video/x-flv' :
        path.endsWith('.ts')?'video/mp2t':'*';
    final title=name.trim().isNotEmpty?name.trim():source.host;
    final metadata = '<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" '
      'xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">'
      '<item id="1" parentID="0" restricted="1"><dc:title>' + _escape(title) + '</dc:title>'
      '<upnp:class>object.item.videoItem</upnp:class><res protocolInfo="http-get:*:' + mime +
      ':*">' + _escape(source.toString()) + '</res></item></DIDL-Lite>';
    final settings = {'CurrentURI':source.toString(),'CurrentURIMetaData':metadata};
    if (replace) {
      await command(CastCommand.stop,check:check);
      check?.call();
      stopped?.call();
    }
    try {
      await _send('SetAVTransportURI',check,settings);
    } on _DeviceError catch (e) {
      if (!replace && const {'701','705','715'}.contains(e.code)) throw const ReceiverOccupied();
      throw const Failure(Problem.unsupported,'设备拒绝此线路，请切换格式后重试');
    }
    check?.call();
    assigned?.call();
    await command(CastCommand.play,check:check);
  }

  @override
  Future<String> command(CastCommand action,{void Function()? check}) async {
    Future<String> once() => switch (action) {
      CastCommand.play => _send('Play',check,{'Speed':'1'}),
      CastCommand.pause => _send('Pause',check),
      CastCommand.stop => _send('Stop',check),
      CastCommand.state => _send('GetTransportInfo',check),
    };
    try {
      return await once();
    } on _DeviceError catch (e) {
      if (action == CastCommand.play && e.code == '701') {
        await Future<void>.delayed(const Duration(milliseconds:800));
        try { return await once(); } on _DeviceError { /* Report below. */ }
      }
      throw const Failure(Problem.unsupported,'接收器暂时不支持该操作');
    }
  }
}
