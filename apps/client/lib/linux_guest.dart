import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter/services.dart';

/// A single, short-lived WebKitGTK helper per public page. No user profile,
/// account window, general JS interface, or local network listener is shared.
final class LinuxPublicPage {
  LinuxPublicPage._(this._worker)
      : _lines=StreamIterator(_worker.stdout.transform(utf8.decoder).transform(const LineSplitter())) {
    _worker.stderr.drain<void>().ignore();
    _worker.stdin.done.ignore();
    _worker.exitCode.whenComplete(() { _live--; }).ignore();
  }

  static int _live=0;
  final Process _worker;
  final StreamIterator<String> _lines;
  bool _closed=false;

  static Future<LinuxPublicPage> open(Uri target,Json task) async {
    final helper=File(File(Platform.resolvedExecutable).parent.path+'/astra-guest');
    if (!Platform.isLinux || !await helper.exists()) {
      throw const Failure(Problem.unsupported,'当前 Linux 包未附带独立访客窗口，请使用带 WebKitGTK 的版本');
    }
    if (_live>=6) throw const Failure(Problem.throttled,'访客页面正在加载，请稍后重试');
    final start=target.toString()+'\t'+jsonEncode(task);
    if (utf8.encode(start).length>12288 || start.contains('\n') || start.contains('\r')) {
      throw const Failure(Problem.malformed,'访客页面参数无效');
    }
    _live++;
    final Process child;
    try {
      child=await Process.start(helper.path,const <String>[],runInShell:false);
    } catch (_) {
      _live--;
      throw const Failure(Problem.unsupported,'未能启动独立访客窗口，请检查 WebKitGTK 运行环境');
    }
    final page=LinuxPublicPage._(child);
    try {
      child.stdin.writeln(start);
      await child.stdin.flush().timeout(const Duration(seconds:3));
      return page;
    } catch (_) {
      await page.close();
      rethrow;
    }
  }

  Future<String> read() async {
    if (_closed) return '';
    _worker.stdin.writeln('read');
    await _worker.stdin.flush();
    if (!await _lines.moveNext()) {
      throw const Failure(Problem.transport,'访客窗口已退出');
    }
    final frame=_lines.current;
    if (frame=='empty') return '';
    if (frame.startsWith('status ')) {
      throw PlatformException(code:'pageStatus',details:int.tryParse(frame.substring(7)));
    }
    if (frame=='unsupported') {
      throw const Failure(Problem.unsupported,'请检查桌面显示环境和访客页面资源');
    }
    if (frame=='oversize') throw const Failure(Problem.malformed,'访客页面数据量过大');
    if (!frame.startsWith('data ') || frame.length>2796210) {
      throw const Failure(Problem.transport,'访客页面连接已中断');
    }
    final bytes=base64Decode(frame.substring(5));
    if (bytes.length>2097152) throw const Failure(Problem.malformed,'访客页面数据量过大');
    return utf8.decode(bytes);
  }

  Future<void> close() async {
    if (_closed) return;
    _closed=true;
    _worker.stdin.close().ignore();
    _lines.cancel().ignore();
    try {
      await _worker.exitCode.timeout(const Duration(seconds:2));
    } on TimeoutException {
      _worker.kill(ProcessSignal.sigkill);
    }
  }
}
