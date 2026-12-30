part of 'framework.dart';

/// Utility samples use the task they belong to as context. The OS chrome is
/// illustrative only. No sample reaches device services or a network endpoint.
extension _UtilitySpec64 on SurfaceSpec64 {
  bool get utility =>
      (id.startsWith('ui.') &&
          const {
            'system',
            'iptv',
            'settings',
            'record',
            'data',
            'remote',
            'account',
          }.contains(group)) ||
      const {
        'detail.journal',
        'detail.journalRange',
        'detail.scale',
        'detail.contrast',
        'detail.reduce',
        'detail.recWait',
        'detail.recFinish',
        'detail.recFail',
        'detail.recLimit',
        'detail.iptvEmpty',
        'detail.iptvSync',
        'detail.iptvRtp',
        'detail.qrExpired',
        'detail.qrWait',
        'detail.cookieBad',
        'detail.restoreAsk',
        'detail.remoteRefuse',
        'detail.webdavConflict',
        'detail.loginCloud',
        'detail.updateError',
        'detail.updateComplete',
        'detail.desktopHide',
        'detail.winKey',
        'detail.iosBars',
        'detail.iosRemote',
        'detail.androidPermission',
        'detail.dragFile',
        'detail.macControls',
        'detail.shortcuts',
        'detail.restoreWindow',
        'detail.wallpaperPane',
        'detail.transient',
      }.contains(id);
  String get leaf => id.split('.').last;
  bool get movableUtility =>
      (group != 'system' ||
          const {
            'progress',
            'releases',
            'share',
            'find',
            'shortcuts',
            'player',
          }.contains(kind)) &&
      const {
        'remote',
        'mirror',
        'menu',
        'settings',
        'channels',
        'guide',
        'files',
        'tasks',
        'recording',
        'player',
        'cast',
        'help',
        'find',
        'journal',
        'receiver',
        'cards',
        'wall',
        'type',
        'hud',
        'pip',
        'proxy',
        'editor',
        'templates',
        'loaders',
        'fonts',
        'motion',
        'contrast',
        'capture',
        'share',
        'releases',
        'audience',
        'accounts',
      }.contains(kind) &&
      !const {
        'ui.data.files',
        'ui.remote.sender',
        'ui.remote.push',
        'ui.settings.config',
        'ui.system.licenses',
      }.contains(id);
  String get utilityHost => switch (group) {
    'record' => switch (leaf) {
      'panel' || 'speed' => 'Video',
      'directory' ||
      'max-size' ||
      'quality' ||
      'timeout' ||
      'buffer' => 'Settings',
      _ => 'Recorder',
    },
    'iptv' => 'Iptv',
    'remote' => kind == 'cast' ? 'Video' : 'PlaybackRemote',
    'account' => 'SettingsAccount',
    'settings' => 'Settings',
    'data' => switch (leaf) {
      'clear-session' || 'clear-journal' => 'History',
      'logs-clear' || 'log-level' => 'Logs',
      _ =>
        leaf.startsWith('webdav') || leaf.startsWith('auto')
            ? 'WebDavPage'
            : 'Backup',
    },
    _ => switch (kind) {
      'releases' || 'upgrade' || 'source' || 'package' || 'progress' => 'About',
      'lock' || 'notification' => 'Video',
      _ => 'Favorite',
    },
  };
  List<String> get utilityZones => switch (kind) {
    'remote' when id == 'ui.remote.dpad' => ['遥控页头', '方向与节目', '播放与音量', '返回'],
    'receiver' => ['接收页头', '接收状态', '配对与设备', '返回'],
    'tasks' => ['录制任务', '状态筛选', '任务与进度', '返回'],
    'guide' || 'channels' => ['频道与日期', '筛选与同步', '节目与频道', '返回'],
    'remote' || 'mirror' || 'cast' => ['接收设备', '遥控与投屏', '媒体与连接', '返回'],
    'recording' || 'player' => ['画面上栏', '播放下栏', '画面与进度', '返回'],
    'find' || 'sites' || 'audience' => ['搜索与范围', '结果操作', '匹配项', '返回'],
    'menu' => [artwork, '常用操作', '任务选项', '返回'],
    'journal' => ['记录范围', '数据操作', '观看明细', '返回'],
    'type' ||
    'cards' ||
    'wall' ||
    'loaders' ||
    'fonts' ||
    'hud' ||
    'pip' ||
    'templates' ||
    'contrast' ||
    'motion' => ['样式标题', '预览工具', '外观与参数', '返回'],
    _ => [artwork, '任务操作', '内容与说明', '返回'],
  };
}

const _pipSettings64 = {
  '小窗显示弹幕+',
  '跟随小窗自适应+',
  '小窗显示实时字幕+',
  '小窗弹幕实时翻译-',
  '不透明度',
  '速度',
  '字号',
  '行距',
  'setting.pip_danmaku',
  'setting.pip_captions',
  'setting.pip_danmaku_translate',
  'setting.pip_auto_scale',
  'setting.pip_area',
  'setting.pip_opacity',
  'setting.pip_speed',
  'setting.pip_size',
  'setting.pip_weight',
  'setting.pip_no_emoji',
  'setting.pip_interval',
  'setting.pip_auto_fps',
  'setting.pip_fps',
  'setting.pip_max_visible',
  'setting.pip_original_color',
  'setting.pip_color',
};

String _pipStorageKey64(String raw) => switch (raw) {
  '小窗显示弹幕+' => 'setting.pip_danmaku',
  '跟随小窗自适应+' => 'setting.pip_auto_scale',
  '小窗显示实时字幕+' => 'setting.pip_captions',
  '小窗弹幕实时翻译-' => 'setting.pip_danmaku_translate',
  '不透明度' => 'setting.pip_opacity',
  '速度' => 'setting.pip_speed',
  '字号' => 'setting.pip_size',
  _ => raw,
};

extension _UtilityTasks64 on _Frame {
  String get unit => b.leaf;
  String get advice {
    final note = (b.meta['note'] ?? '').toString();
    final index = selectedRecording;
    if (index != null && b.id == 'ui.record.reason')
      return _channelData[index].$3 + ' · ' + note;
    return note;
  }

  void setU(String key, dynamic value) => update(() {
    if (b.kind == 'pip' && _pipSettings64.contains(key)) {
      writeSetting64(key, value);
    } else {
      values[key] = value;
    }
    if (key != 'problem') values.remove('problem');
  });
  String get utilityTitle {
    final index = selectedRecording;
    if (index != null && b.id == 'ui.record.task') {
      return _channelData[index].$3 + ' · 录制任务';
    }
    return b.artwork.replaceAll('{count}', '2');
  }

  int? get selectedRecording {
    final id = widget.recordingSelection;
    return id != null && id >= 0 && id < _channelData.length ? id : null;
  }

  Widget utilityScene(BuildContext ctx) {
    if (b.id == 'ui.remote.dpad') return _padPage(ctx);
    if (b.id == 'ui.remote.receiver') return _receivePage(ctx);
    if (b.kind == 'guide' || b.kind == 'channels') return stationScene(ctx);
    if (b.kind == 'tasks') return recordingTasks(ctx);
    if (const {
      'player',
      'mirror',
      'remote',
      'desktop',
      'float',
      'lock',
      'notification',
      'sharing',
    }.contains(b.kind))
      return mediaExample(ctx);
    if (const {
          'find',
          'audience',
          'fonts',
          'journal',
          'accounts',
          'type',
          'motion',
          'contrast',
          'loaders',
          'cards',
          'wall',
          'pip',
          'hud',
          'templates',
          'help',
          'settings',
          'editor',
          'proxy',
          'manual',
          'scan',
          'login',
          'success',
          'read',
          'browser',
          'install',
          'system',
          'failure',
        }.contains(b.kind) ||
        unit == 'platform-search' ||
        unit == 'webdavConflict')
      return utilityPage(ctx);
    return taskBody(ctx);
  }

  double utilityHeight(int n) => switch (b.kind) {
    'pair' => 320,
    'restore' when unit == 'restoreAsk' => 410,
    'parts' || 'restore' => 755,
    'form' || 'server' => 222 + n * 72.0 + (unit == 'text' ? 112 : 0),
    'number' when unit == 'spacing' => 564,
    'number' || 'presets' => 379,
    'colors' => 505,
    'window' => 475,
    'chips' => 572,
    'diagram' => 474,
    'progress' => unit == 'updateError' ? 433 : 364,
    'files' => 406,
    'sites' => 687,
    'pick' => unit == 'choose-screen' ? 558 : 323,
    'recording' => 330,
    _ => 195.0 + n * 61,
  };
  void utilityRun(String label) {
    if ({'关闭', '收起', '返回', '稍后', '知道了', '取消', '取消并返回登录方式'}.contains(label)) {
      fire('back');
      return;
    }
    if (label == '恢复默认' && b.kind == 'pip') {
      previewAction(
        viewport.currentContext!,
        '恢复小窗弹幕默认设置？',
        '将小窗弹幕的开关、字号、透明度与实时翻译设置恢复为默认值。',
        '恢复默认',
        () {
          for (final key in _pipSettings64) {
            removeSetting64(key);
          }
          taskHint('已恢复小窗弹幕默认设置');
        },
        destructive: true,
      );
      return;
    }
    final routes = <String, String>{
      '内置代理订阅与分流': 'proxy.hub',
      '代理订阅与节点 (sing-box)': 'proxy.hub',
      '本地导入': 'ui.iptv.path',
      '网络导入': 'ui.iptv.url',
      '粘贴文本': 'ui.iptv.text',
      '管理频道': 'ui.iptv.channels',
      '自动同步': 'ui.iptv.interval',
      '移除': 'ui.iptv.delete',
      '在热门页显示': 'ui.iptv.popular',
      '预览并恢复': 'ui.data.preview',
      '仅恢复关注列表': 'detail.restoreAsk',
      '删除备份': unit.startsWith('webdav')
          ? 'ui.data.webdav-delete'
          : 'ui.data.backup-delete',
      '自动备份': 'ui.data.auto',
      '备份内容': 'ui.data.auto-content',
      '备份间隔': 'ui.data.auto-interval',
      '保留份数': 'ui.data.auto-count',
      '使用帮助': 'ui.data.webdav-help',
      '查看示意图': 'ui.data.webdav-illustration',
      '从对方接收': 'ui.remote.receive-preview',
      '发送给对方': 'ui.remote.send-parts',
      '共享提示': 'ui.remote.capture-hint',
      '共享本机屏幕': 'ui.remote.choose-screen',
      '在浏览器查看': 'ui.remote.web-mirror',
      '镜像到接收端': 'ui.remote.capture',
      '扫码连接': 'route.QrScan',
      '扫一扫': 'route.QrScan',
      '返回设备列表': 'route.RemoteSync',
      '进入房间': 'route.LivePlay',
      '打开应用': 'route.LivePlay',
      '进入直播间': 'route.LivePlay',
      '录制中心': 'route.Recorder',
      '观看记录': 'route.History',
      '删除任务': 'ui.record.delete',
      '选择存储卷或上级文件夹': 'ui.system.directory',
      '重新选择': 'ui.system.files',
      '恢复默认': unit == 'hud'
          ? 'ui.settings.hud-reset'
          : b.kind == 'type'
          ? 'ui.settings.font-reset'
          : b.kind == 'loaders'
          ? 'ui.settings.loader-reset'
          : 'ui.settings.playback-reset',
      '重置当前布局': 'ui.settings.card-reset',
      '选择图片': 'ui.system.files',
      '背景颜色': 'ui.settings.background-color',
      '清除背景': 'ui.settings.background-clear',
      '适配方式': 'ui.settings.background-fit',
      '字重与样式': 'ui.settings.font-style',
      '删除本机副本': 'ui.settings.font-delete',
      '查看许可协议': 'ui.system.licenses',
      '打开所在文件夹': 'ui.system.directory',
      '显示模式': 'ui.settings.hud-choice',
      '文字颜色': 'ui.settings.value-color',
      '选择其他目录': 'ui.system.directory',
      '下载文件': 'ui.system.download-source',
      '下载': 'ui.system.progress',
      '其他下载方式': 'ui.system.download-source',
      '在应用内下载并校验': 'ui.system.progress',
      '打开链接…': 'route.Toolbox',
      '多画面': 'route.Multiview',
      '搜索直播间': 'route.Search',
      '搜索直播': 'route.Search',
      '关注': 'route.Favorite',
      '热门': 'route.Popular',
      '分区': 'route.Areas',
      '设置': 'route.Settings',
      '设置…': 'route.Settings',
      '版本历史': 'route.VersionHistory',
      '检查更新': 'route.VersionPage',
      '关于纯粹直播': 'route.About',
      '弹幕设置': 'route.DanmakuSettings',
      '播放设置': 'category.playback',
      '添加账号': 'route.BiliBiliQRLogin',
      '高级续期设置': 'ui.account.douyu-renew',
      '重新登录': 'route.DouyinCookie',
      '清空记录': 'ui.data.clear-session',
      '返回输入': 'ui.remote.phone-form',
      '发送到电视': 'ui.remote.phone-result',
      '预览操作菜单': 'ui.home.actions',
      '去设置': switch (unit) {
        'battery' || 'background-guide' => 'ui.system.native-battery',
        'all-files' => 'ui.system.native-storage',
        'androidPermission' => 'ui.system.lan-permission',
        _ => 'ui.system.notification-system',
      },
      '去开启': 'ui.system.native-notice',
    };
    final destination = routes[label];
    if (destination != null) {
      fire(destination);
      return;
    }
    if (label == '暂停下载' || label == '继续下载') {
      setU('pause', values['pause'] != true);
      return;
    }
    if (label == '重试' && unit == 'updateError') {
      fire('ui.system.progress');
      return;
    }
    if (label == '测试连接' || label == '使用说明' || label == '复制全文') {
      taskHint(switch (label) {
        '使用说明' => '仅演示表单，不使用真实账号信息',
        '测试连接' => '连接演示，未访问远端服务',
        _ => '演示模式不调用系统剪贴板',
      });
      return;
    }
    if (label == '清空') {
      update(() {
        values.removeWhere((key, _) => key.startsWith('draft:'));
        values['clear'] = (values['clear'] ?? 0) + 1;
      });
      return;
    }
    if (label == '停止录制' || label == '停止全部录制' || label == '退出应用') {
      previewAction(
        viewport.currentContext!,
        label + '？',
        '只在此预览里变更状态。',
        label,
        () => finishTask('已确认 · ' + label),
        destructive: true,
      );
      return;
    }
    if (b.kind == 'choice' || b.kind == 'sites' || b.kind == 'pick')
      setU('chosen', label);
    else
      taskHint(label + ' · 演示');
  }

  Widget utilityPanel(BuildContext ctx, VoidCallback close) {
    final t64 = PureLiveTokens64.of(ctx);
    final controls = utilityControls(ctx);
    final action = switch (b.kind) {
      'form' =>
        b.group == 'iptv' && unit != 'ua'
            ? '预览导入'
            : unit == 'remote-input'
            ? '发送'
            : '确定',
      'colors' || 'chips' || 'number' || 'presets' || 'window' => '应用',
      'server' => '保存',
      'pair' => '配对',
      'parts' =>
        unit == 'send-parts'
            ? '发送'
            : unit == 'allow'
            ? '允许'
            : '接收',
      'restore' => '预览恢复',
      'files' => unit == 'save' ? '保存' : '选择',
      'recording' => '收起',
      'progress' => '关闭',
      _ => null,
    };
    return Column(
      children: [
        PanelTitle64(utilityTitle, close: close),
        _ru64Divider(t64),
        Expanded(
          child: ListView(
            primary: false,
            padding: const EdgeInsets.fromLTRB(10, 9, 10, 12),
            children: controls,
          ),
        ),
        if (values['problem'] != null || values['hint'] != null) feedbackLine(),
        if (action != null) ...[
          _ru64Divider(t64),
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 8, 15, 12),
            child: Row(
              children: [
                if (b.kind == 'parts' || b.kind == 'restore')
                  Expanded(
                    child: _ru64TabularTxt(
                      '已选 ${utilityChecks.length} 项',
                      size: 12.5,
                      bold: true,
                      color: t64.inkMuted,
                    ),
                  )
                else
                  const Spacer(),
                if (!{'收起', '关闭'}.contains(action))
                  TextButton(
                    style: TextButton.styleFrom(
                      shape: SurfaceScale64.squircle(SurfaceScale64.control),
                    ),
                    onPressed: close,
                    child: Text(unit == 'allow' ? '拒绝' : '取消'),
                  ),
                const SizedBox(width: 8),
                FilledButton(
                  style: FilledButton.styleFrom(
                    shape: SurfaceScale64.squircle(SurfaceScale64.control),
                  ),
                  onPressed: () => submitUtility(action),
                  child: Text(action),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget feedbackLine() {
    final t64 = _ru64Tokens();
    final isProblem = values['problem'] != null;
    final tone = isProblem ? t64.danger : t64.accent;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
      child: Semantics(
        liveRegion: true,
        child: _ru64Card(
          t64,
          radius: 10,
          color: Color.alphaBlend(
            tone.withValues(alpha: t64.isDark ? 0.14 : 0.08),
            t64.surface,
          ),
          borderColor: tone.withValues(alpha: t64.isDark ? 0.34 : 0.24),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            child: Row(
              children: [
                Icon(
                  isProblem
                      ? Icons.error_outline_rounded
                      : Icons.info_outline_rounded,
                  size: 16,
                  color: tone,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: _ru64TabularTxt(
                    values['problem'] ?? values['hint'] ?? '',
                    color: isProblem ? t64.danger : t64.onAccentSoft,
                    bold: isProblem,
                    lines: 2,
                    size: 12.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
