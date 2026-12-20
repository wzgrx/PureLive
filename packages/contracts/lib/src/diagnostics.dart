part of '../astra_contracts.dart';

enum ReportLevel {
  debug('调试'),info('信息'),warning('警告'),error('错误');
  const ReportLevel(this.label);
  final String label;
  static ReportLevel read(Object? v)=>values.where((l)=>l.name==v).firstOrNull??info;
}

/// Events, HTTP status codes and bounded playback summaries only.
/// No payload, throwable text, room identifier, network address or path.
enum SystemEvent {
  start('启动应用',ReportLevel.info),
  androidAnr('Android · 应用无响应并退出',ReportLevel.error),
  androidCrash('Android · 应用崩溃',ReportLevel.error),
  androidNativeCrash('Android · 原生进程崩溃',ReportLevel.error),
  androidLowMemory('Android · 系统因内存不足回收应用',ReportLevel.warning),
  request('数据请求完成',ReportLevel.debug),
  network('数据请求失败',ReportLevel.warning),
  tls('HTTPS 握手失败',ReportLevel.warning),
  systemDirectory('系统网络组件重试公开目录',ReportLevel.info),
  chat('连接弹幕服务',ReportLevel.info),
  chatError('弹幕服务连接失败',ReportLevel.warning),
  resolving('获取播放地址',ReportLevel.debug),
  buffering('等待输出',ReportLevel.debug),
  playing('开始播放',ReportLevel.info),
  paused('暂停播放',ReportLevel.info),
  decoder('解码器异常',ReportLevel.warning),
  replayClock('回放时钟连续异常，重新定位',ReportLevel.warning),
  connection('播放源不可用',ReportLevel.warning),
  stopped('播放失败',ReportLevel.error),
  update('检查正式版',ReportLevel.info),
  updateError('更新检查失败',ReportLevel.warning),
  verified('安装包校验通过',ReportLevel.info),
  invalid('安装包校验失败',ReportLevel.error),
  proxy('保存代理选项',ReportLevel.info),
  // Fixed phases only. No pointer locations, levels, player or device names.
  gestureDown('gesture-input · 按下',ReportLevel.debug),
  gestureStart('gesture-input · 开始滑动',ReportLevel.debug),
  gestureHorizontal('gesture-input · 横向滑动',ReportLevel.debug),
  gestureEdge('gesture-input · 系统边缘',ReportLevel.debug),
  gesturePanel('gesture-input · 恢复弹幕栏',ReportLevel.debug),
  gestureBrightness('gesture-input · 读取亮度',ReportLevel.debug),
  gestureVolume('gesture-input · 读取音量',ReportLevel.debug),
  gestureBaseline('gesture-input · 收到初值',ReportLevel.debug),
  gestureUpdate('gesture-input · 首次更新',ReportLevel.debug),
  gestureApplied('gesture-input · 首次写入返回',ReportLevel.debug),
  gestureReadFailed('gesture-input · 读取失败',ReportLevel.debug),
  gestureWriteFailed('gesture-input · 写入失败',ReportLevel.debug),
  gestureCancel('gesture-input · 已取消',ReportLevel.debug),
  // Legacy TV input is recorded only at debug level, without event data.
  tvBackDown('tv-back · 遥控器按下',ReportLevel.debug),
  tvBackDelegated('tv-back · 交给系统控件',ReportLevel.debug),
  tvBackIgnored('tv-back · 忽略抬起',ReportLevel.debug),
  tvBackUp('tv-back · 抬起触发返回',ReportLevel.debug),
  tvBackPaired('tv-back · 按下期间收到系统返回',ReportLevel.debug),
  tvBackSystem('tv-back · 独立系统返回',ReportLevel.debug),
  tvBackKeyboard('tv-back · 键盘或手柄返回',ReportLevel.debug),
  tvBackHome('tv-back · 主页返回一层',ReportLevel.debug),
  tvBackPrompt('tv-back · 显示退出确认',ReportLevel.debug),
  tvBackDismissed('tv-back · 关闭退出确认',ReportLevel.debug),
  enabled('启用本地日志',ReportLevel.info),
  // Record phases, never a recording ID, media URI or viewing position.
  replaySeekForward('replay-seek · 向前快进',ReportLevel.debug),
  replaySeekBack('replay-seek · 向后回退',ReportLevel.debug),
  replaySeekDirect('replay-seek · 在当前媒体定位',ReportLevel.debug),
  replaySeekWindow('replay-seek · 重新打开分片窗口',ReportLevel.debug),
  replaySeekConfirmed('replay-seek · 确认实际落点',ReportLevel.debug),
  replaySeekDrift('replay-seek · 仍沿旧时间轴播放',ReportLevel.debug),
  replaySeekPaused('replay-seek · 暂停时落点未改变',ReportLevel.debug),
  replaySeekExpired('replay-seek · 等待实际落点超时',ReportLevel.debug),
  replaySeekRejected('replay-seek · 播放器定位命令失败',ReportLevel.debug);
  const SystemEvent(this.title,this.level);
  final String title;
  final ReportLevel level;
}

/// Fixed categories only. Native messages, exception strings, arbitrary
/// response codes and room data never become part of the diagnostic record.
enum PlaybackCode {
  unknown('unknown'),
  noSource('no_source'),
  openTimeout('source_open_timeout'),
  liveEnded('live_source_completed'),
  liveWindow('behind_live_window'),
  bufferingStall('buffering_stall_timeout'),
  videoStall('video_frame_stall_timeout'),
  playbackStall('playback_stall_timeout'),
  transport('transport'),
  decoderInit('decoder_init'),
  decoderRuntime('decoder_runtime'),
  videoOutput('video_output'),
  audioOutput('audio_output'),
  native('native_diagnostic');

  const PlaybackCode(this.tag);
  final String tag;
}

enum ReportedOutput { unknown, media3Texture, media3Surface, media3Overlay, mpvWindow, mpvEmbedded }
enum DecoderRequest { unknown, hardware, software }

/// Last known state of this instance only. Reading it must never open a
/// player, wait for a platform message or copy a frame.
typedef DecoderSummary=({ReportedOutput output,bool audioOnly,int? width,int? height});
abstract interface class PlaybackDiagnosticSource {
  DecoderSummary get decoderSummary;
}

final class PlaybackReport {
  const PlaybackReport._(this.type,this.code,this.request,this.output,this.audioOnly,this.width,this.height);
  final Problem type;
  final PlaybackCode code;
  final DecoderRequest request;
  final ReportedOutput output;
  final bool audioOnly;
  final int width,height;

  static bool _valid(int size)=>size>1 && size<=32768;
  static PlaybackReport capture(Problem type,PlaybackCode code,Decoder? owner,{required bool audioOnly}) {
    DecoderSummary? sample;
    var request=DecoderRequest.unknown;
    try {
      if (owner is ConfiguredDecoder) {
        request=(owner as ConfiguredDecoder).requestedHardware?DecoderRequest.hardware:DecoderRequest.software;
      }
      if (owner is PlaybackDiagnosticSource) sample=(owner as PlaybackDiagnosticSource).decoderSummary;
    } catch (_) {
      // A disposed device can no longer supply its last dimensions.
    }
    final audio=audioOnly || sample?.audioOnly==true;
    final w=sample?.width??0,h=sample?.height??0;
    final known=!audio && _valid(w) && _valid(h);
    return PlaybackReport._(type,code,request,sample?.output??ReportedOutput.unknown,
        audio,known?w:0,known?h:0);
  }

  // Use stable enum names, not ordinals. Keep the existing journal schema
  // and retention limits. Older rows contain only the event name.
  String get encoded=>[type.name,code.tag,request.name,output.name,
      audioOnly?'1':'0',width.toString(),height.toString()].join('|');

  static PlaybackReport? decode(String value) {
    if (value.length>160) return null;
    final parts=value.split('|');
    if (parts.length!=7 || (parts[4]!='0' && parts[4]!='1')) return null;
    final type=Problem.values.where((x)=>x.name==parts[0]).firstOrNull;
    final code=PlaybackCode.values.where((x)=>x.tag==parts[1]).firstOrNull;
    final request=DecoderRequest.values.where((x)=>x.name==parts[2]).firstOrNull;
    final output=ReportedOutput.values.where((x)=>x.name==parts[3]).firstOrNull;
    final w=int.tryParse(parts[5]),h=int.tryParse(parts[6]);
    if (type==null || code==null || request==null || output==null || w==null || h==null) return null;
    if ((w!=0 || h!=0) && (parts[4]=='1' || !_valid(w) || !_valid(h))) return null;
    return PlaybackReport._(type,code,request,output,parts[4]=='1',w,h);
  }

  String get summary=>'type='+type.name+' code='+code.tag+' requested='+request.name+
      ' output='+output.name+' audioOnly='+audioOnly.toString()+
      ' video='+(width==0?'none':width.toString()+'x'+height.toString());
}

typedef SystemRow=({DateTime at,SystemEvent event,int? status,PlaybackReport? playback});
abstract interface class LocalDiagnostics {
  void report(SystemEvent event,{int? status,PlaybackReport? playback});
  List<SystemRow> entries({required bool session});
  void erase();
  void setEndpoint(RouteScope scope,ProxyEndpoint? value,{required bool enabled});
  Json preview();
}

extension RecordSystemEvent on Library {
  void recordEvent(SystemEvent event,{int? status,PlaybackReport? playback}) {
    final target=this;
    if (target is LocalDiagnostics) {
      (target as LocalDiagnostics).report(event,status:status,playback:playback);
    }
  }
}
