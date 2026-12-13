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
