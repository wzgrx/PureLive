import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:xml/xml.dart' show XmlDocument, XmlElement;
import 'local_exchange.dart';

/// Discover media renderers only, and bind every returned control endpoint
/// to the private address that originated the corresponding SSDP response.
class RendererSearch {
  RendererSearch(this.multicast);
  final Future<void> Function(bool active) multicast;
  static final _group = InternetAddress('239.255.255.250');
  static const _types = [
    'urn:schemas-upnp-org:device:MediaRenderer:1',
    'urn:schemas-upnp-org:service:AVTransport:1',
  ];
  final _pending = <Uri>{};
  final _devices = <String>{};
  final _sockets = <RawDatagramSocket>[];
  final _http = HttpClient()..connectionTimeout = const Duration(seconds:3);
  bool _active = false,_closed = false;
  Timer? _second,_timeout;
  late final _output = StreamController<CastTarget>(onListen:_start,onCancel:_close);
  Stream<CastTarget> get events => _output.stream;

  Future<void> _start() async {
    try {
      await multicast(true);
      _active = true;
      if (_closed) { await _unlock(); return; }
      final addresses = await LocalExchange.interfaces();
      for (final address in addresses.take(8)) {
        if (_closed) return;
        try {
          final channel = await RawDatagramSocket.bind(address,0);
          if (_closed) { channel.close(); return; }
          _sockets.add(channel);
          channel.listen((event) {
            if (event != RawSocketEvent.read || _closed) return;
            final packet = channel.receive();
            if (packet == null || packet.data.length > 16384 || !LocalExchange.private(packet.address)) return;
            final message = latin1.decode(packet.data);
            if (!message.startsWith('HTTP/1.1 200')) return;
            final raw = RegExp(r'^location:\s*([^\r\n]+)',caseSensitive:false,multiLine:true).firstMatch(message)?[1];
            final url = raw == null ? null : Uri.tryParse(raw.trim());
            if (url == null || url.host != packet.address.address || !_permitted(url) ||
                _pending.length >= 32 || !_pending.add(url)) return;
            unawaited(_read(url));
          },onError:(Object _) {});
        } on SocketException { continue; }
      }
      if (_closed) return;
      if (_sockets.isEmpty) throw const Failure(Problem.unavailable,'请连接局域网，并允许访问附近设备');
      _request();
      _second = Timer(const Duration(milliseconds:1400),_request);
      _timeout = Timer(const Duration(seconds:6),() => unawaited(_close()));
    } catch (_) {
      if (!_closed) _output.addError(const Failure(Problem.unavailable,'搜索未启动，请检查局域网权限'));
      await _close();
    }
  }

  static bool _permitted(Uri uri) => {'http','https'}.contains(uri.scheme) &&
      uri.userInfo.isEmpty && uri.port >= 1 && uri.port <= 65535 && !uri.hasFragment;

  void _request() {
    for (final socket in _sockets) {
      for (final type in _types) {
        final payload = ascii.encode('M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\n'
          'MAN: "ssdp:discover"\r\nMX: 2\r\nST: ' + type + '\r\n\r\n');
        try { socket.send(payload,_group,1900); } on SocketException { continue; }
      }
    }
  }

  Future<void> _read(Uri url) async {
    try {
      final result = await _getXml(_http,url).timeout(const Duration(seconds:4));
      if (result.$1 != 200 || _closed) return;
      final document = result.$2;
      final base = Uri.tryParse(_child(document.rootElement,'URLBase'));
      final origin = base != null && _permitted(base) && base.host == url.host ? base : url;
      for (final device in _elements(document.rootElement,'device')) {
        final name = _child(device,'friendlyName');
        if (name.isEmpty || name.length > 150) continue;
        for (final service in device.childElements.where((e) => e.name.local == 'serviceList')
            .expand((v) => v.childElements)) {
          final type = _child(service,'serviceType');
          if (!RegExp(r'^urn:schemas-upnp-org:service:AVTransport:\d{1,2}$').hasMatch(type)) continue;
          final relative = _child(service,'controlURL');
          if (relative.isEmpty) continue;
          final action = origin.resolve(relative);
          if (action.host != url.host || !_permitted(action) || !_devices.add(action.toString())) continue;
          _output.add(_Renderer(name,action,type));
        }
      }
    } catch (_) {
      // Another receiver's malformed or late description cannot end the search.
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
    _second?.cancel();
    _timeout?.cancel();
    for (final socket in _sockets) { socket.close(); }
    _http.close(force:true);
    await _unlock();
    if (!_output.isClosed) unawaited(_output.close());
  }
}

String _child(XmlElement e,String name) =>
    e.childElements.where((v) => v.name.local == name).firstOrNull?.innerText.trim() ?? '';
Iterable<XmlElement> _elements(XmlElement e,String name) =>
    e.descendants.whereType<XmlElement>().where((c) => c.name.local == name);
String _escape(String value) => value.replaceAll('&','&amp;').replaceAll('<','&lt;')
    .replaceAll('>','&gt;').replaceAll('"','&quot;').replaceAll("'",'&apos;');

Future<(int,XmlDocument)> _getXml(HttpClient client,Uri uri,{String? soap,String? body}) async {
  final request = await client.openUrl(soap == null ? 'GET' : 'POST',uri);
  request.followRedirects = false;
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
  final text = utf8.decode(bytes.takeBytes(),allowMalformed:true);
  if (RegExp(r'<!DOCTYPE|<!ENTITY',caseSensitive:false).hasMatch(text)) throw const FormatException();
  return (response.statusCode,XmlDocument.parse(text));
}

final class _DeviceError implements Exception {
  _DeviceError(this.code);
  final String code;
}

class _Renderer implements CastTarget {
  _Renderer(this.title,this._endpoint,this._type);
  @override
  final String title;
  final Uri _endpoint;
  final String _type;
  @override
  String get address => _endpoint.host;

  Future<String> _send(String command,[Map<String,String> data = const {}]) async {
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
      final result = await _getXml(client,_endpoint,soap:_type + '#' + command,body:body.toString())
          .timeout(const Duration(seconds:6));
      final root = result.$2.rootElement;
      if (result.$1 != 200 || _elements(root,'Fault').isNotEmpty) {
        throw _DeviceError(_elements(root,'errorCode').firstOrNull?.innerText.trim() ?? '');
      }
      if (_elements(root,command + 'Response').isEmpty) throw const FormatException();
      return _elements(root,'CurrentTransportState').firstOrNull?.innerText.trim() ?? '';
    } on _DeviceError {
      rethrow;
    } catch (_) {
      throw const Failure(Problem.transport,'投屏设备未正确应答，请检查连接');
    } finally { client.close(force:true); }
  }

  @override
  Future<void> load(Uri source,String name,{bool replace = false}) async {
    if (!CastTarget.accepts(source)) throw const Failure(Problem.unsupported,'当前线路不适合直连投屏');
    final path = source.path.toLowerCase();
    final mime = path.endsWith('.m3u8') ? 'application/vnd.apple.mpegurl' :
        path.endsWith('.mp4') ? 'video/mp4' : path.endsWith('.flv') ? 'video/x-flv' : 'video/mpeg';
    final metadata = '<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" '
      'xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">'
      '<item id="1" parentID="0" restricted="1"><dc:title>' + _escape(name) + '</dc:title>'
      '<upnp:class>object.item.videoItem</upnp:class><res protocolInfo="http-get:*:' + mime +
      ':*">' + _escape(source.toString()) + '</res></item></DIDL-Lite>';
    final settings = {'CurrentURI':source.toString(),'CurrentURIMetaData':metadata};
    if (replace) await command(CastCommand.stop);
    try {
      await _send('SetAVTransportURI',settings);
    } on _DeviceError catch (e) {
      if (!replace && const {'701','705','715'}.contains(e.code)) throw const ReceiverOccupied();
      throw const Failure(Problem.unsupported,'设备拒绝此线路，请切换格式后重试');
    }
    await command(CastCommand.play);
  }

  @override
  Future<String> command(CastCommand action) async {
    Future<String> once() => switch (action) {
      CastCommand.play => _send('Play',{'Speed':'1'}),
      CastCommand.pause => _send('Pause'),
      CastCommand.stop => _send('Stop'),
      CastCommand.state => _send('GetTransportInfo'),
    };
    try {
      return await once();
    } on _DeviceError catch (e) {
      if (action == CastCommand.play && e.code == '701') {
        await Future<void>.delayed(const Duration(milliseconds:600));
        try { return await once(); } on _DeviceError { /* Report below. */ }
      }
      throw const Failure(Problem.unsupported,'接收器暂时不支持该操作');
    }
  }
}
