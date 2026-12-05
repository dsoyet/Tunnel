; OpenAI Tunnel Windows installer, MPL-2.0.
; Based on Syncthing Windows Setup by Bill Stewart (bstewart AT iname.com).
#if Ver != EncodeVer(6,4,3,0)
  #error This script requires the pinned Inno Setup 6.4.3 compiler.
#endif
#ifndef PackageVersion
  #error PackageVersion is required. Use scripts/Build.ps1.
#endif
#ifndef PayloadDir
  #error PayloadDir is required.
#endif
#ifndef TargetArch
  #define TargetArch "x64"
#endif
[Setup]
AppId={{9E6E70AC-7F05-4D3B-9614-6A21406D3E10}
AppName=OpenAI Tunnel
AppVersion={#PackageVersion}
AppPublisher=Share
AppPublisherURL=https://github.com/dsoyet/Tunnel
AppSupportURL=https://github.com/dsoyet/Tunnel/issues
DefaultDirName={localappdata}\Programs\OpenAITunnel
DefaultGroupName=OpenAI Tunnel
PrivilegesRequired=lowest
MinVersion=10.0.22000
#if TargetArch == "arm64"
ArchitecturesAllowed=arm64
ArchitecturesInstallIn64BitMode=arm64
#else
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
#endif
OutputDir=dist
OutputBaseFilename=OpenAITunnel-{#PackageVersion}-{#TargetArch}-setup
VersionInfoVersion={#PackageVersion}
VersionInfoProductName=OpenAI Tunnel
VersionInfoCompany=Share
UninstallDisplayName=OpenAI Tunnel
UninstallDisplayIcon={app}\client\tunnel-client.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ChangesEnvironment=yes
CloseApplications=no
RestartApplications=no
DisableProgramGroupPage=yes
LicenseFile=LICENSE
[Files]
Source: "{#PayloadDir}\*"; DestDir: "{app}\client"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "runtime\*"; DestDir: "{app}\runtime"; Flags: ignoreversion
Source: "scripts\Update-OpenAITunnel.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#MetadataFile}"; DestDir: "{app}"; DestName: "release-info.json"; Flags: ignoreversion
Source: "LICENSE"; DestDir: "{app}"; DestName: "INSTALLER-LICENSE.txt"; Flags: ignoreversion
Source: "THIRD-PARTY-NOTICES.md"; DestDir: "{app}"; Flags: ignoreversion
[Icons]
Name: "{group}\Start"; Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoLogo -NoProfile -ExecutionPolicy Bypass -File ""{app}\runtime\Manage-OpenAITunnel.ps1"" -Action Start"; Flags: runminimized
Name: "{group}\Stop"; Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoLogo -NoProfile -ExecutionPolicy Bypass -File ""{app}\runtime\Manage-OpenAITunnel.ps1"" -Action Stop"; Flags: runminimized
Name: "{group}\Restart"; Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoLogo -NoProfile -ExecutionPolicy Bypass -File ""{app}\runtime\Manage-OpenAITunnel.ps1"" -Action Restart"; Flags: runminimized
Name: "{group}\Status"; Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoLogo -NoProfile -NoExit -ExecutionPolicy Bypass -File ""{app}\runtime\Manage-OpenAITunnel.ps1"" -Action Status"
Name: "{group}\View Logs"; Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoLogo -NoProfile -ExecutionPolicy Bypass -File ""{app}\runtime\Manage-OpenAITunnel.ps1"" -Action ViewLogs"
Name: "{group}\Enable Autostart"; Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoLogo -NoProfile -ExecutionPolicy Bypass -File ""{app}\runtime\Manage-OpenAITunnel.ps1"" -Action EnableAutostart"; Flags: runminimized
Name: "{group}\Disable Autostart"; Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoLogo -NoProfile -ExecutionPolicy Bypass -File ""{app}\runtime\Manage-OpenAITunnel.ps1"" -Action DisableAutostart"; Flags: runminimized
[Code]
function Manage(const Action: String): Boolean;
var Code: Integer;
begin
  Result := Exec(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
    '-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' + ExpandConstant('{app}\runtime\Manage-OpenAITunnel.ps1') + '" -Action ' + Action,
    '', SW_HIDE, ewWaitUntilTerminated, Code);
  Result := Result and (Code = 0);
end;
function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  Result := '';
  if FileExists(ExpandConstant('{app}\runtime\Manage-OpenAITunnel.ps1')) then
    if not Manage('BeforeUpgrade') then
      Result := 'Cannot stop the managed Tunnel. Check task permissions and retry. User configuration is preserved.';
end;
procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssPostInstall then
    if not Manage('AfterUpgrade') then
      RaiseException('Runtime registration failed. Re-run this installer; user configuration is preserved.');
end;
function InitializeUninstall(): Boolean;
begin
  Result := Manage('Uninstall');
  if not Result then MsgBox('Cannot clean up the managed task and PATH. Resolve the error and retry uninstall.', mbError, MB_OK);
end;
