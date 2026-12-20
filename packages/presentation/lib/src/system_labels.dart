part of '../astra_presentation.dart';

/// Only static application vocabulary travels through this binding. Recent
/// rooms, chat, filenames and server errors are deliberately not lookup keys.
Map<String,String> _systemLabels(BuildContext context,{required bool android}) {
  const launcher=['搜索直播','录制中心','最近观看'];
  const androidLabels=[
    '分享截图','分享直播间','确定','取消','去设置',
    '后台播放','正在重新连接','正在播放','已暂停','等待直播恢复',
    '上一首','下一首','上一集','下一集','暂停','继续播放','停止','静音','取消静音',
    'PureLive 小窗','恢复直播间','收至边缘','关闭小窗','展开小窗','小窗大小',
    '录制状态','{count} 路录制中','正在准备录制','正在转封装','正在保存录制','轻触查看录制中心','停止全部录制',
    '录制中断提醒','有录制任务未完成','轻触进入录制中心，查看原因或重试',
    '开播提醒','关注的主播','{name} 开播了',
    '屏幕共享','PureLive 正在共享屏幕','仅发送画面，轻触停止共享','停止共享',
    '本机录屏','PureLive 正在录制屏幕','仅保存画面到本机，轻触停止录屏','停止并保存',
    '目录选择器暂不可用',
    '此系统请使用旧版默认录制目录',
    '可移动存储',
    '设备存储',
    '{device} · 应用专属目录 {index}',
    '卸载应用时会删除',
    '选择共享存储中的文件夹…',
    '没有可写的存储卷，请使用默认目录',
    '选择录制位置',
    '存储卷暂不可用，请使用应用默认目录',
    '此设备缺少目录选择器，请使用应用专属目录',
    '所选位置不可写，请另选存储卷或使用默认目录',
    '访问自定义录制目录',
    '分段录制和转封装需要直接读写文件。“所有文件访问权限”覆盖整个共享存储。PureLive 只在所选位置的录制库里管理录制。',
    '也可取消并使用应用专属目录，无需此权限。',
    '访问设置不可用，请使用应用专属目录',
    '请选择设备或存储卡上的普通子目录，暂不支持云端目录',
    '请选择可读取的本地录制文件夹',
    '没有取得写入权限，已保留原录制目录',
    '所选文件夹暂不可用，请重新选择',
    '系统 WebView 暂不支持独立登录。请返回使用其他登录方式。',
  ];
  return {
    for (final key in launcher) key:ClientWords.of(context,key),
    if (android) for (final key in androidLabels) key:ClientWords.of(context,key),
  };
}
