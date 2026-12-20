part of '../astra_presentation.dart';

extension _PlaybackControls on _ClientState {
  List<Widget> _decoderPreferences(BuildContext ctx) {
    final standalone = s.detachedPlayer != null && store.preference('standaloneMpvWindow') == true;
    final out = PlaybackOutput(s.operatingSystem,store,detached:standalone);
    final enabled = store.preference('hardware') != false;
    final mobileSurface = out.android && !s.television;
    final mirror = store.preference('mirror') == true;

    void save(Json entries) {
      if (!mounted) return;
      final db = store;
      try {
        if (db is PreferenceBatch) {
          (db as PreferenceBatch).setPreferences(entries);
        } else {
          entries.forEach(db.setPreference);
        }
        s.discardStandby();
        _updateView(() {});
      } catch (_) {
        notice(ctx,'播放设置保存失败，请检查本地存储');
      }
    }

    String word(String source)=>ClientWords.of(ctx,source);
    String label(String key,String value) => word(switch (value) {
      'auto'=>'自动选择',
      'auto-safe'=>'自动选择稳定方案',
      'auto-copy'=>'自动选择拷贝模式',
      'no'=>'软件解码',
      'null'=>key=='videoOutputDriver'?'停用画面':'停用声音',
      'vaapi'=>'VA-API',
      'vaapi-copy'=>'VA-API · Copy',
      'vdpau'=>'VDPAU',
      'cuda'=>'CUDA',
      'vulkan'=>'Vulkan',
      'videotoolbox-copy'=>'VideoToolbox · 拷贝',
      'videotoolbox'=>'VideoToolbox',
      'mediacodec'=>'MediaCodec',
      'texture'=>'内嵌纹理',
      'mediacodec_embed'=>'SurfaceView',
      'pipewire'=>'PipeWire',
      'pulse'=>'PulseAudio',
      'coreaudio'=>'Core Audio',
      _=>value,
    });

    Widget choose(String key,String title,String value,List<String> options,IconData icon,
        {String? blocked,String? help}) {
      final reason = !out.custom ? '请先开启自定义输出' : blocked;
      return ListTile(
        leading:Icon(icon),title:AstraText(title),
        subtitle:Text(reason==null?label(key,value):word(reason)),trailing:const Icon(Icons.chevron_right),
        enabled:reason == null,
        onTap:reason != null ? null : () async {
          final choice = await _systemChoice(ctx,false,word(title),[
            for (final item in options) label(key,item),
          ],info:help==null?null:word(help),selected:options.indexOf(value));
          if (choice != null && mounted) save({key:options[choice]});
        },
      );
    }

    return [
      SwitchListTile(key:const ValueKey('hardware'),secondary:const Icon(Icons.memory),title:const AstraText('优先硬件解码'),
        subtitle:Text(!enabled ? '下次进入使用软件解码' : !out.hardware ? '自定义解码器已选择软件解码' :
            out.mac ? '优先使用 VideoToolbox 拷贝模式，实际路径见播放信息' :
            '下次进入生效，实际解码器见播放信息'),
        value:enabled,onChanged:(v)=>save({'hardware':v})),
      SwitchListTile(secondary:const Icon(Icons.stop_circle_outlined),
        title:const AstraText('退出直播间时彻底释放播放器'),
        subtitle:const Text('退出时始终停止播放。关闭此项可短暂保留一个已停止的播放器，最多 45 秒。'),
        value:store.preference('useHardStopOnExit')==true,
        onChanged:(v)=>save({'useHardStopOnExit':v})),
      if (mobileSurface)
        SwitchListTile(secondary:const Icon(Icons.layers_outlined),title:const AstraText('兼容模式'),
          subtitle:Text(!out.hardware ? '需要启用硬件解码' : mirror ? '镜像时使用内嵌纹理' :
            '单画面黑屏或绿屏时可试用 SurfaceView，失败后回到内嵌纹理'),
          value:out.compatible,
          onChanged:out.hardware || out.compatible ? (v)=>save({'playerCompatMode':v}) : null),
      if (out.windows)
        SwitchListTile(secondary:const Icon(Icons.auto_awesome_outlined),title:const Text('RTX 视频超分辨率'),
          subtitle:Text(!out.hardware ? '需要启用硬件解码' : '尝试 D3D11 硬解和 NVIDIA 缩放，需显卡与驱动支持'),
          value:out.vsr,onChanged:out.hardware || out.vsr ? (v)=>save({'enableRtxVsr':v}) : null),
      if (s.detachedPlayer != null)
        SwitchListTile(secondary:const Icon(Icons.open_in_new),title:const AstraText('独立 mpv 窗口'),
          subtitle:const Text('下一次单房间播放时把视频放在独立窗口'),
          value:standalone,onChanged:(v)=>save({'standaloneMpvWindow':v})),
      SwitchListTile(secondary:Icon(out.custom?AstraIcons.adjustActive:AstraIcons.adjust),title:const Text('自定义输出与硬件加速'),
        subtitle:Text(out.android ? '使用系统 Media3 播放，声音由 Android 管理' :
            '关闭后保留选项，使用平台默认输出'),
        value:out.custom,onChanged:(v)=>save({'customPlayerOutput':v})),
      if (mobileSurface || out.canDetach)
        choose('videoOutputDriver','视频输出',out.videoDriver,[
          for (final driver in out.videoDrivers)
            if (driver!='null' || out.audioDriver!='null') driver,
        ],Icons.monitor,
          blocked:mobileSurface ? (!out.hardware ? '需要硬件解码' : mirror ? '镜像时使用内嵌纹理' :
              out.compatible ? '兼容模式优先使用 SurfaceView' : null) :
              !standalone && !out.linuxEmbedded ? '内嵌播放使用 libmpv，独立窗口可选驱动' : null,
          help:mobileSurface ? '只在单画面播放时使用所选输出。' :
              out.linuxEmbedded?'内嵌画面使用 libmpv。停用画面后只播放声音。':'仅影响独立窗口。'),
      if (out.audioDrivers.length > 1)
        choose('audioOutputDriver','音频输出驱动',out.audioDriver,[
          for (final driver in out.audioDrivers)
            if (driver!='null' || !out.videoDisabled) driver,
        ],
          Icons.speaker_outlined,help:'无声时请先恢复自动选择。'),
      choose('videoHardwareDecoder','硬件解码器',out.decoder,out.decoders,Icons.developer_board,
        blocked:!enabled ? '请先打开优先硬件解码' :
          out.enhance ? 'RTX 超分优先使用 D3D11VA' : null,
        help:out.linuxEmbedded && out.hwdec.startsWith('vaapi,') ?
        '优先尝试 VA-API。实际解码方式请查看播放信息。' :
            out.mac ? '兼容渲染使用 VideoToolbox 拷贝模式。' :
          '若出现黑屏或卡顿，可切回自动选择。实际结果请在直播间查看播放信息。'),
      if (out.linux && out.custom && enabled && PlaybackOutput.linuxDevices?.contains('vulkan')==false &&
          const {'vulkan','vulkan-copy'}.contains(store.preference('videoHardwareDecoder')))
        const ListTile(leading:Icon(Icons.info_outline),
            title:AstraText('当前内核未提供 Vulkan，已保留原设置并使用自动选择。')),
      ListTile(leading:const Icon(Icons.restore),title:const Text('恢复解码与输出默认设置'),
        onTap:() async {
          final choice = await _systemChoice(ctx,false,'恢复默认设置？',['取消','恢复默认设置'],
              info:'将重置本机解码、输出和兼容模式。保留各房间的画质、线路和音量。');
          if (choice != 1 || !mounted) return;
          save({
            'hardware':true,'customPlayerOutput':false,'videoHardwareDecoder':'auto',
            if (mobileSurface) 'playerCompatMode':false,
            if (s.television) 'tvNativeSurfaceView':false,
            if (out.windows) 'enableRtxVsr':false,
            if (out.canDetach) 'standaloneMpvWindow':false,
            if (mobileSurface || out.canDetach) 'videoOutputDriver':out.videoDrivers.first,
            if (out.audioDrivers.length > 1) 'audioOutputDriver':'auto',
          });
        }),
    ];
  }
}
