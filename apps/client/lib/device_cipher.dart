import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:cryptography/cryptography.dart';
import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';

/// One versioned record per purpose. Reading never creates a replacement key.
final class DeviceCipher implements SecretBoxStore {
  DeviceCipher(this.root);
  final Directory root;
  static const _channel = MethodChannel('astra/vault');
  static const _failure = Failure(Problem.unavailable,'本机密钥不可用，请重新连接账号或重新填写密码');
  static const maxSize = 1024 * 1024;
  int get _format => Platform.isAndroid ? 1 : Platform.isIOS || Platform.isMacOS ? 2 :
      Platform.isWindows ? 3 : Platform.isLinux ? 4 : 0;

  @override
  Future<Uint8List> seal(String purpose,String value) async {
    final plain = Uint8List.fromList(utf8.encode(value));
    if (plain.length > maxSize) throw _failure;
    try {
      final sealed = await _transform(purpose,plain,true);
      return Uint8List.fromList([0x41,0x53,1,_format,...sealed]);
    } catch (_) {
      throw _failure;
    } finally {
      plain.fillRange(0,plain.length,0);
    }
  }

  @override
  Future<String> open(String purpose,Uint8List bytes) async {
    if (bytes.length < 5 || bytes.length > maxSize+65536 || bytes[0] != 0x41 ||
        bytes[1] != 0x53 || bytes[2] != 1 || bytes[3] != _format) throw _failure;
    try {
      final data = await _transform(purpose,Uint8List.sublistView(bytes,4),false);
      try {
        return utf8.decode(data);
      } finally {
        data.fillRange(0,data.length,0);
      }
    } catch (_) {
      throw _failure;
    }
  }

  Future<Uint8List> _transform(String purpose,Uint8List input,bool seal) async {
    if (purpose.isEmpty || purpose.length > 512 || _format == 0) throw _failure;
    final binding = Uint8List.fromList(utf8.encode('PureLive/Astra/1/' + purpose));
    if (Platform.isWindows) return _dpapi(seal,input,binding);
    if (Platform.isLinux) {
      final key = await _linuxKey(create:seal);
      final cipher = AesGcm.with256bits();
      if (seal) {
        final box = await cipher.encrypt(input,secretKey:key,aad:binding);
        return Uint8List.fromList(box.concatenation());
      }
      final box = SecretBox.fromConcatenation(input,nonceLength:12,macLength:16);
      return Uint8List.fromList(await cipher.decrypt(box,secretKey:key,aad:binding));
    }
    final result = await _channel.invokeMethod<Uint8List>(seal ? 'seal' : 'open',
      {'binding':binding,'data':input});
    if (result == null) throw _failure;
    // Flutter may expose the platform reply as a read-only view. Wipe only
    // owned plaintext in open(), never mutate the engine's message buffer.
    return seal ? result : Uint8List.fromList(result);
  }

  Future<SecretKey> _linuxKey({required bool create}) async {
    final path = File(root.path + '/.device-key-v1');
    if (!await path.exists() && create) {
      final temp = await root.createTemp('.vault-');
      final key = File(temp.path + '/key');
      try {
        final rng = Random.secure();
        await key.writeAsBytes(List<int>.generate(32,(_) => rng.nextInt(256)),flush:true);
        final chmod = await Process.run('/bin/chmod',['600',key.path]);
        if (chmod.exitCode != 0) throw _failure;
        // link fails on an existing name, including a concurrently created key.
        final link = await Process.run('/bin/ln',['--',key.path,path.path]);
        if (link.exitCode != 0 && !await path.exists()) throw _failure;
      } finally {
        if (await key.exists()) await key.delete();
        await temp.delete();
      }
    }
    if (await FileSystemEntity.type(path.path,followLinks:false) != FileSystemEntityType.file) throw _failure;
    final stat = await path.stat();
    if ((stat.mode & 63) != 0 || stat.size != 32) throw _failure;
    final bytes = await path.readAsBytes();
    if (bytes.length != 32) throw _failure;
    return SecretKey(bytes);
  }
}

final class _Bytes extends Struct {
  @Uint32()
  external int length;
  external Pointer<Uint8> address;
}

typedef _Crypt = Int32 Function(Pointer<_Bytes>,Pointer<Void>,Pointer<_Bytes>,Pointer<Void>,Pointer<Void>,Uint32,Pointer<_Bytes>);
typedef _Wrap = int Function(Pointer<_Bytes>,Pointer<Void>,Pointer<_Bytes>,Pointer<Void>,Pointer<Void>,int,Pointer<_Bytes>);

Uint8List _dpapi(bool seal,Uint8List data,Uint8List binding) {
  final dll = DynamicLibrary.open('crypt32.dll');
  final operation = dll.lookupFunction<_Crypt,_Wrap>(seal ? 'CryptProtectData' : 'CryptUnprotectData');
  final release = DynamicLibrary.open('kernel32.dll')
      .lookupFunction<Pointer<Void> Function(Pointer<Void>),Pointer<Void> Function(Pointer<Void>)>('LocalFree');
  return using((arena) {
    Pointer<_Bytes> blob(Uint8List b) {
      final handle = arena<_Bytes>();
      final buf = arena<Uint8>(max(1,b.length));
      buf.asTypedList(b.length).setAll(0,b);
      handle.ref.length = b.length;
      handle.ref.address = buf;
      return handle;
    }
    final source = blob(data),extra = blob(binding),result = arena<_Bytes>();
    result.ref.address = nullptr;
    result.ref.length = 0;
    try {
      if (operation(source,nullptr,extra,nullptr,nullptr,1,result) == 0 ||
          result.ref.length > DeviceCipher.maxSize + 65536) throw DeviceCipher._failure;
      if (result.ref.length == 0) return Uint8List(0);
      return Uint8List.fromList(result.ref.address.asTypedList(result.ref.length));
    } finally {
      source.ref.address.asTypedList(data.length).fillRange(0,data.length,0);
      if (result.ref.address != nullptr) {
        if (!seal) result.ref.address.asTypedList(result.ref.length).fillRange(0,result.ref.length,0);
        release(result.ref.address.cast());
      }
    }
  });
}
