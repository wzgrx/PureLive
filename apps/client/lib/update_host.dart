part of 'main.dart';

String _architecture() {
  if (Platform.isAndroid) {
    return switch (ffi.Abi.current()) {
      ffi.Abi.androidArm64 => 'arm64-v8a',
      ffi.Abi.androidArm => 'armeabi-v7a',
      ffi.Abi.androidX64 => 'x86_64',
      _ => 'unknown',
    };
  }
  return switch (ffi.Abi.current()) {
    ffi.Abi.linuxX64 || ffi.Abi.windowsX64 || ffi.Abi.macosX64 => 'x64',
    ffi.Abi.linuxArm64 || ffi.Abi.windowsArm64 || ffi.Abi.macosArm64 => 'arm64',
    _ => 'unknown',
  };
}

ReleaseChannel _releases(Host host,Recorder recorder,DesktopShell? desktop) {
  return GithubReleases(Directory(host.root.path+'/updates'),
      settings:host.store,platform:Platform.operatingSystem,abi:_architecture(),
      identify:() async {
        final meta=await PackageInfo.fromPlatform();
        final local=ReleaseNumber.read(meta.version,meta.buildNumber,local:true);
        if (local==null || local.build==0) {
          throw const Failure(Problem.unavailable,'本机版本信息不完整，请在发布页核对版本');
        }
        return local;
      },
      visit:(uri)=>launchUrl(uri,mode:LaunchMode.externalApplication),
      handle:(file,asset) async {
        bool busy() => recorder.converting.isNotEmpty || recorder.tasks.any((task)=>task.running);
        if ((asset.action==PackageAction.android || asset.action==PackageAction.setup) && busy()) {
          throw const Failure(Problem.unavailable,'录制或转码进行中，请完成后再安装');
        }
        switch (asset.action) {
          case PackageAction.android:
            final mode=await const MethodChannel('astra/host').invokeMethod<String>('install',file.path);
            return switch (mode) {
              'settings'=>'允许安装后，请返回此处重新选择安装',
              'opened'=>'已打开系统安装界面',
              'incompatible'=>'安装包与当前应用的包名、签名或构建号不匹配',
              _=>'未找到系统安装器，请在发布页选择适配的安装包',
            };
          case PackageAction.export:
            final shown = await const MethodChannel('astra/files').invokeMethod<bool>('export',file.path);
            if (shown!=true) throw const Failure(Problem.unavailable,'打开系统导出面板失败');
            return null;
          case PackageAction.setup:
            // Windows ShellExecute handles the elevation prompt. Only exit
            // after the OS accepted a user-confirmed launch.
            if (!await launchUrl(file.uri,mode:LaunchMode.externalApplication)) {
              throw const Failure(Problem.unavailable,'安装器未启动，已保留本次会话');
            }
            if (!busy()) {
              if (desktop!=null) {
                await desktop.installerLaunched();
              } else {
                await ServicesBinding.instance.exitApplication(ui.AppExitType.required);
              }
            }
            return '安装器已启动';
          case PackageAction.reveal:
            if (Platform.isMacOS) {
              final shown = await const MethodChannel('astra/files').invokeMethod<bool>('reveal',file.path);
              if (shown!=true) throw const Failure(Problem.unavailable,'在访达中显示文件失败');
              return null;
            }
            if (!await launchUrl(file.parent.uri,mode:LaunchMode.externalApplication)) {
              return '已保存到 '+file.parent.path;
            }
            return null;
        }
      });
}
