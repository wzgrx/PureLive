; Build against the completed x64 Flutter bundle. The Astra application ID,
; installation folder and settings are independent of the production client.
#ifndef Bundle
  #define Bundle "..\..\build\windows\x64\runner\Release"
#endif
#define ClientExe Bundle + "\astra.exe"
#define Major
#define Minor
#define Patch
#define Build
#define NumericVersion GetVersionComponents(ClientExe, Major, Minor, Patch, Build)
#define BaseVersion Str(Major) + "." + Str(Minor) + "." + Str(Patch)
#define ProductLabel Trim(GetFileProductVersion(ClientExe))
#if NumericVersion == "" || ProductLabel == ""
  #error Missing Astra version information
#endif
; Use the same version-build pair as the release feed. A preview keeps
; its suffix so it can never be selected as the stable installer.
#define Separator Pos("+", ProductLabel)
#define ReleaseLabel (Separator > 0 ? Copy(ProductLabel, 1, Separator - 1) : ProductLabel)
#if (ReleaseLabel != BaseVersion && Pos(BaseVersion + "-", ReleaseLabel) != 1) || (Separator > 0 && Copy(ProductLabel, Separator + 1) != Str(Build))
  #error Inconsistent Astra product and numeric versions
#endif
#ifndef ClientVersion
  #define ClientVersion ProductLabel
#elif ClientVersion != ProductLabel
  #error ClientVersion must match the packaged Astra binary
#endif

[Setup]
AppId={{E9969C4A-0737-4130-B583-29A9F4CF04A5}
AppName=PureLive Astra
AppVersion={#ClientVersion}
VersionInfoVersion={#NumericVersion}
VersionInfoTextVersion={#ClientVersion}
VersionInfoProductTextVersion={#ClientVersion}
AppPublisher=PureLive
DefaultDirName={localappdata}\Programs\PureLive Astra
DefaultGroupName=PureLive Astra
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ChangesAssociations=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputBaseFilename=PureLive-{#ReleaseLabel}-{#Build}-windows-x64-setup
OutputDir=..\..\build\installers
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\astra.exe
CloseApplications=no
RestartApplications=no
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ShowLanguageDialog=yes
DisableDirPage=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "chinesesimp"; MessagesFile: "compiler:Default.isl,astra.zh-CN.isl"

[CustomMessages]
english.WrongFolder=This folder contains a different installation. Choose an empty folder or the existing PureLive Astra directory.
chinesesimp.WrongFolder=这个目录中的程序与当前安装标识不符。请选择空目录或原有的 PureLive Astra 安装目录。
english.VersionConflict=The installed version could not be verified or this installer would downgrade PureLive Astra. Use the same or a newer installer.
chinesesimp.VersionConflict=已安装版本无法核实，或此次安装会降级 PureLive Astra。请使用相同版本或更新的安装包。
english.AppBusy=PureLive Astra is still open. Finish any recordings or conversions and close all playback windows and the tray app. Retry the update. No application files have been replaced.
chinesesimp.AppBusy=PureLive Astra 仍在运行。请先完成录制或转码，关闭所有播放窗口并从托盘退出应用，再重试更新。此次尚未替换应用文件。
english.UninstallBusy=Finish recordings and close the tray app and additional playback windows, then retry the uninstall.
chinesesimp.UninstallBusy=请先完成录制和转码，关闭所有播放窗口并从托盘退出，再重新卸载。

[Tasks]
Name: "desktop"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "identity.txt"; DestDir: "{app}"; DestName: ".purelive-astra-install"; Flags: ignoreversion
Source: "{#Bundle}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs; Excludes: "*.pdb,*.exp,*.lib"

[Registry]
; Offer Astra alongside existing handlers. Do not set a default for any extension.
Root: HKCU; Subkey: "Software\Classes\PureLiveAstra.Iptv"; ValueType: string; ValueData: "PureLive Astra IPTV"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\PureLiveAstra.Iptv\DefaultIcon"; ValueType: string; ValueData: """{app}\astra.exe"",0"
Root: HKCU; Subkey: "Software\Classes\PureLiveAstra.Iptv\shell\open\command"; ValueType: string; ValueData: """{app}\astra.exe"" ""%1"""
Root: HKCU; Subkey: "Software\Classes\.m3u\OpenWithProgids"; ValueType: string; ValueName: "PureLiveAstra.Iptv"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.m3u8\OpenWithProgids"; ValueType: string; ValueName: "PureLiveAstra.Iptv"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.txt\OpenWithProgids"; ValueType: string; ValueName: "PureLiveAstra.Iptv"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.xml\OpenWithProgids"; ValueType: string; ValueName: "PureLiveAstra.Iptv"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.gz\OpenWithProgids"; ValueType: string; ValueName: "PureLiveAstra.Iptv"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.json\OpenWithProgids"; ValueType: string; ValueName: "PureLiveAstra.Iptv"; ValueData: ""; Flags: uninsdeletevalue

[Icons]
Name: "{group}\PureLive Astra"; Filename: "{app}\astra.exe"; WorkingDir: "{app}"
Name: "{userdesktop}\PureLive Astra"; Filename: "{app}\astra.exe"; WorkingDir: "{app}"; Tasks: desktop; Check: WriteShortcut

[Run]
Filename: "{app}\astra.exe"; Description: "{cm:LaunchProgram,PureLive Astra}"; Flags: postinstall nowait skipifsilent

[Code]
function WriteShortcut: Boolean;
begin
  { Keep existing shortcuts, including those owned by a different copy. }
  Result := not FileExists(ExpandConstant('{userdesktop}\PureLive Astra.lnk'));
end;

function IsAstraFolder(const Folder: String): Boolean;
var
  Identity: AnsiString;
begin
  Result := False;
  if FileExists(AddBackslash(Folder) + 'pure_live.exe') then exit;
  if LoadStringFromFile(AddBackslash(Folder) + '.purelive-astra-install', Identity) then
    Result := Trim(String(Identity)) = 'PureLive Astra / E9969C4A-0737-4130-B583-29A9F4CF04A5';
end;

function CanInstallInto(const Folder: String): Boolean;
var
  Entry: TFindRec;
begin
  if not DirExists(Folder) then begin
    Result := not FileExists(Folder);
    exit;
  end;
  Result := IsAstraFolder(Folder);
  if Result then exit;
  { An unrelated Flutter app may share data\ and DLLs without astra.exe. }
  if FindFirst(AddBackslash(Folder) + '*', Entry) then begin
    try
      repeat
        if (Entry.Name <> '.') and (Entry.Name <> '..') then exit;
      until not FindNext(Entry);
      Result := True;
    finally
      FindClose(Entry);
    end;
  end;
end;

function CompatibleVersion: Boolean;
var
  Client: String;
  MajorMinor, PatchBuild, Patch, Build: Cardinal;
begin
  Client := ExpandConstant('{app}\astra.exe');
  Result := not FileExists(Client);
  if Result then exit;
  if not GetVersionNumbers(Client, MajorMinor, PatchBuild) then begin
    Log('No readable version in the installed Astra executable.');
    exit;
  end;

  { Compare FILEVERSION before requesting shutdown. An exact build may be
    repaired. Updates must advance the build without rolling back X.Y.Z. }
  Patch := PatchBuild shr 16;
  Build := PatchBuild and $FFFF;
  if Build = {#Build} then
    Result := (MajorMinor = {#Major * 65536 + Minor}) and (Patch = {#Patch})
  else
    Result := (Build < {#Build}) and
              ((MajorMinor < {#Major * 65536 + Minor}) or
               ((MajorMinor = {#Major * 65536 + Minor}) and (Patch <= {#Patch})));
  if not Result then Log('Rejected Astra downgrade or conflicting build.');
end;

function ReadyForMaintenance: Boolean;
var
  Client: String;
  Status: Integer;
begin
  Client := ExpandConstant('{app}\astra.exe');
  Result := not FileExists(Client);
  if Result then exit;
  if not IsAstraFolder(ExpandConstant('{app}')) then begin
    Log('The chosen folder contains a different application.');
    exit;
  end;
  Status := -1;
  Result := Exec(Client, '--close-astra-for-setup', ExpandConstant('{app}'),
                 SW_HIDE, ewWaitUntilTerminated, Status);
  Result := Result and (Status = 42);
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  Result := '';
  if not CanInstallInto(ExpandConstant('{app}')) then
    Result := CustomMessage('WrongFolder')
  else if not CompatibleVersion then
    Result := CustomMessage('VersionConflict')
  else if not ReadyForMaintenance then
    Result := CustomMessage('AppBusy');
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usUninstall then begin
    if not ReadyForMaintenance then
      RaiseException(CustomMessage('UninstallBusy'));
  end;
end;
