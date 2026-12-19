part of '../astra_contracts.dart';

enum ReportLevel {
  debug('调试'),info('信息'),warning('警告'),error('错误');
  const ReportLevel(this.label);
  final String label;
  static ReportLevel read(Object? v)=>values.where((l)=>l.name==v).firstOrNull??info;
}

/// Only enumerated events and status codes cross the diagnostic boundary.
/// No payload, throwable text, room identifier, network address or path.
enum SystemEvent {
  start('启动应用',ReportLevel.info),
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
  enabled('启用本地日志',ReportLevel.info);
  const SystemEvent(this.title,this.level);
  final String title;
  final ReportLevel level;
}

typedef SystemRow=({DateTime at,SystemEvent event,int? status});
abstract interface class LocalDiagnostics {
  void report(SystemEvent event,{int? status});
  List<SystemRow> entries({required bool session});
  void erase();
  void setEndpoint(RouteScope scope,ProxyEndpoint? value,{required bool enabled});
  Json preview();
}

extension RecordSystemEvent on Library {
  void recordEvent(SystemEvent event,{int? status}) {
    final target=this;
    if (target is LocalDiagnostics) {
      (target as LocalDiagnostics).report(event,status:status);
    }
  }
}
