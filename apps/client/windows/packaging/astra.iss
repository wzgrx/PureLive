; Build against the completed x64 Flutter bundle. The Astra application ID,
; installation folder and settings are independent of the production client.
#ifndef Bundle
  #define Bundle "..\..\build\windows\x64\runner\Release"
#endif
#ifndef ClientVersion
  #define ClientVersion GetFileVersion(Bundle + "\astra.exe")
#endif

[Setup]
AppId={{E9969C4A-0737-4130-B583-29A9F4CF04A5}
AppName=PureLive Astra
AppVersion={#ClientVersion}
AppPublisher=PureLive
DefaultDirName={localappdata}\Programs\PureLive Astra
DefaultGroupName=PureLive Astra
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputBaseFilename=PureLive-Astra-{#ClientVersion}-windows-x64
OutputDir=..\..\build\installers
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\astra.exe
CloseApplications=no
RestartApplications=no
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktop"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "identity.txt"; DestDir: "{app}"; DestName: ".purelive-astra-install"; Flags: ignoreversion
Source: "{#Bundle}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs; Excludes: "*.pdb,*.exp,*.lib"

[Icons]
Name: "{group}\PureLive Astra"; Filename: "{app}\astra.exe"; WorkingDir: "{app}"
Name: "{userdesktop}\PureLive Astra"; Filename: "{app}\astra.exe"; WorkingDir: "{app}"; Tasks: desktop; Check: WriteShortcut

[Run]
Filename: "{app}\astra.exe"; Description: "{cm:LaunchProgram,PureLive Astra}"; Flags: postinstall nowait skipifsilent

[Code]
function WriteShortcut: Boolean;
var
  Shortcut, Target: String;
  Automation, Existing: Variant;
begin
  Shortcut := ExpandConstant('{userdesktop}\PureLive Astra.lnk');
  Result := True;
  if FileExists(Shortcut) then begin
    try
      Automation := CreateOleObject('WScript.Shell');
      Existing := Automation.CreateShortcut(Shortcut);
      Target := Automation.ExpandEnvironmentStrings(Existing.TargetPath);
      Result := CompareText(ExpandFileName(Target), ExpandConstant('{app}\astra.exe')) <> 0;
    except
      Log('Kept the existing unreadable desktop shortcut.');
      Result := False;
    end;
  end;
end;

function ReadyForMaintenance: Boolean;
var
  Client: String;
  Status: Integer;
begin
  Client := ExpandConstant('{app}\astra.exe');
  Result := not FileExists(Client);
  if Result then exit;
  if not FileExists(ExpandConstant('{app}\.purelive-astra-install')) then begin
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
  if not ReadyForMaintenance then
    Result := 'Close PureLive Astra or choose an empty installation folder.';
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usUninstall then begin
    if not ReadyForMaintenance then
      RaiseException('PureLive Astra is still running. Close it before uninstalling.');
  end;
end;
