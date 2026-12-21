part of 'main.dart';

String _installedVersion(PackageInfo package) {
  const suffix = String.fromEnvironment('PURELIVE_PRERELEASE');
  final version = package.version;
  if (!suffix.startsWith('-') || version.contains('-')) return version;
  return version + suffix;
}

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

ReleaseChannel _releases(Host host,Recorder recorder,DesktopShell? desktop,{required bool portable}) {
  final folders=_PackageStorage(host);
  return GithubReleases(Directory(host.root.path+'/updates'),
      storage:folders,copyVerified:folders.save,
      settings:host.store,platform:Platform.operatingSystem,abi:_architecture(),preferPortable:portable,
      identify:() async {
        final meta=await PackageInfo.fromPlatform();
        final local=ReleaseNumber.read(_installedVersion(meta),meta.buildNumber,local:true);
        if (local==null || local.build==0) {
          throw const Failure(Problem.unavailable,'本机版本信息不完整，请在发布页核对版本');
        }
        return local;
      },
      visit:(uri)=>launchUrl(uri,mode:LaunchMode.externalApplication),
      handle:(file,asset,stillRequested) async {
        bool busy() => recorder.converting.isNotEmpty || recorder.activeRecordingCount>0;
        void requireIdle() {
          if (busy()) throw const Failure(Problem.unavailable,'录制或转码进行中，请完成后再安装');
        }
        switch (asset.action) {
          case PackageAction.android:
            requireIdle();
            const channel=MethodChannel('astra/host');
            final ticket=await channel.invokeMethod<String>('prepareInstall',file.path);
            if (!stillRequested() || ticket==null) return null;
            requireIdle();
            final mode=ticket=='incompatible' ? ticket : await channel.invokeMethod<String>('install',ticket);
            return switch (mode) {
              'settings'=>'允许安装后，请返回此处重新选择安装',
              'opened'=>'已打开系统安装界面',
              'incompatible'=>'安装包与当前应用的包名、签名或构建号不匹配',
              _=>'未找到系统安装器，请在发布页选择适配的安装包',
            };
          case PackageAction.export:
            return folders.save(file,asset);
          case PackageAction.setup:
            requireIdle();
            // Windows ShellExecute handles the elevation prompt. Only exit
            // after the OS accepted a user-confirmed launch.
            if (!await launchUrl(file.uri,mode:LaunchMode.externalApplication)) {
              throw const Failure(Problem.unavailable,'安装器未启动，已保留本次会话');
            }
            // A scheduled recording may have started during the OS prompt.
            // Never treat a failed shutdown as a completed installation.
            if (busy()) return '安装器已启动，录制或转码结束后请退出应用';
            final accepted = desktop!=null
                ? await desktop.installerLaunched()
                : await ServicesBinding.instance.exitApplication(ui.AppExitType.required)!=ui.AppExitResponse.cancel;
            return accepted ? '安装器已启动' : '安装器已启动，应用尚未退出，请完成当前操作后退出';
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

Future<bool> _matchSavedPackage(String path,int size,String expected)=>Isolate.run(() async {
  final file=File(path);
  return await FileSystemEntity.type(path,followLinks:false)==FileSystemEntityType.file &&
      await file.length()==size && (await sha256.bind(file.openRead()).first).toString()==expected;
},debugName:'PureLive update copy');

final class _PackageStorage implements ReleaseStorage {
  _PackageStorage(this.host);
  final Host host;
  static const _pathKey='downloadDirectoryPath';
  static const _answered='downloadDirectoryDecisionMade';
  static const _picker='system-document';
  String get _location {
    final value=host.store.preference(_pathKey);
    return value is String ? value : '';
  }

  @override
  bool get systemPicker=>Platform.isAndroid || Platform.isIOS;
  @override
  bool get custom=>systemPicker?_location==_picker:_location.isNotEmpty;
  @override
  String get label=>!custom?'应用默认目录':systemPicker?'每次选择副本位置':_location;

  @override
  Future<bool> needsChoice() async {
    if (host.store.preference(_answered)!=true) return true;
    if (systemPicker) return _location.isNotEmpty && !custom;
    return custom && await host._lastDirectory(_pathKey)==null;
  }

  @override
  Future<bool> choose({required bool useDefault}) async {
    String path='';
    if (!useDefault) {
      if (systemPicker) {
        path=_picker;
      } else {
        final uri=await FilePicker.pickDirectory(dialogTitle:'选择更新包保存目录',
            initialDirectory:await host._lastDirectory(_pathKey));
        if (uri==null) return false;
        if (uri.scheme!='file') throw const Failure(Problem.unsupported,'请选择本机文件夹');
        final folder=Directory.fromUri(uri);
        if (!folder.isAbsolute || !await folder.exists()) {
          throw const Failure(Problem.unavailable,'所选文件夹已不可用');
        }
        path=folder.path;
      }
    }
    host.store.setPreferences({_pathKey:path,_answered:true});
    return true;
  }

  Future<String?> save(File file,ReleaseAsset asset) async {
    if (systemPicker) {
      if (Platform.isIOS) {
        try {
          final saved=await const MethodChannel('astra/files').invokeMethod<bool>('export',file.path);
          if (saved==null) throw const Failure(Problem.unavailable,'打开系统导出面板失败');
          return saved?'更新包副本已保存':'已取消保存副本，更新包仍在应用内';
        } on PlatformException catch(e) {
          throw Failure(Problem.unavailable,e.code=='presenting' || e.code=='busy'?'请先关闭当前系统面板':'打开系统导出面板失败');
        }
      }
      final answer=await const MethodChannel('astra/host').invokeMethod<Object>('exportPackage',file.path);
      if (answer=='downloads') return '副本已保存到 Download/PureLive';
      return answer==true?'更新包副本已保存':'已取消保存副本，仍可从应用内安装';
    }
    final folder=await host._lastDirectory(_pathKey);
    if (folder==null) throw const Failure(Problem.unavailable,'请重新选择更新包保存目录');
    final destination=File(folder+Platform.pathSeparator+asset.name);
    Future<bool> matches()=>_matchSavedPackage(destination.path,asset.bytes,asset.digest);
    try {
      final kind=await FileSystemEntity.type(destination.path,followLinks:false);
      if (kind!=FileSystemEntityType.notFound) {
        if (await matches()) return '所选目录已有相同的更新包';
        throw const Failure(Problem.unavailable,'目录存在其他同名文件，请另选目录');
      }
      // Never truncate a pre-existing download. Stream even very large
      // packages, and never use the public copy for launching setup.
      await destination.create(exclusive:true);
      final guard=await destination.stat();
      if (guard.type!=FileSystemEntityType.file || guard.size!=0 ||
          await FileSystemEntity.type(destination.path,followLinks:false)!=FileSystemEntityType.file) {
        throw const Failure(Problem.unavailable,'保存位置已变化，请重新选择目录');
      }
      await file.openRead().pipe(destination.openWrite(mode:FileMode.append));
      if (!await matches()) throw const Failure(Problem.unavailable,'副本校验失败，请移除残缺副本。原安装包仍保留在应用内');
      return '已保存并校验副本';
    } on FileSystemException {
      throw const Failure(Problem.unavailable,'保存副本失败，请检查目录权限或磁盘空间。已校验的原文件仍可使用');
    }
  }
}
