#ifndef MyAppVersion
  #define MyAppVersion "1.3.3"
#endif
#ifndef MyAppBuild
  #define MyAppBuild "40"
#endif

[Setup]
AppId={{B5B0C3C0-43E5-4DA7-8A9B-9E0E2D96A001}
AppName=Sethu
AppVersion={#MyAppVersion}
AppVerName=Sethu {#MyAppVersion}
AppPublisher=Sethu
DefaultDirName={autopf}\Sethu
DefaultGroupName=Sethu
DisableProgramGroupPage=yes
OutputDir=..\..\dist
OutputBaseFilename=Sethu-Setup-{#MyAppVersion}-win-x64
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
UninstallDisplayIcon={app}\Sethu.exe
SetupIconFile=..\src\Sethu.Windows.App\Assets\sethu.ico

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Additional icons:"; Flags: unchecked
Name: "autostart"; Description: "Start Sethu when I sign in"; GroupDescription: "Startup:"; Flags: checkedonce
Name: "purgeconfig"; Description: "Remove local Sethu settings when uninstalling"; GroupDescription: "Uninstall:"; Flags: unchecked

[Files]
Source: "..\dist\win-x64\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Sethu"; Filename: "{app}\Sethu.exe"
Name: "{autodesktop}\Sethu"; Filename: "{app}\Sethu.exe"; Tasks: desktopicon

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "Sethu"; ValueData: """{app}\Sethu.exe"""; Flags: uninsdeletevalue; Tasks: autostart

[Run]
Filename: "{app}\Sethu.exe"; Description: "Launch Sethu"; Flags: nowait postinstall skipifsilent

[Code]
procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssPostInstall then
  begin
    if WizardIsTaskSelected('purgeconfig') then
      RegWriteDWordValue(HKCU, 'Software\Sethu', 'PurgeConfigOnUninstall', 1)
    else
      RegWriteDWordValue(HKCU, 'Software\Sethu', 'PurgeConfigOnUninstall', 0);
  end;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  Purge: Cardinal;
begin
  if CurUninstallStep = usPostUninstall then
  begin
    if RegQueryDWordValue(HKCU, 'Software\Sethu', 'PurgeConfigOnUninstall', Purge) and (Purge = 1) then
      DelTree(ExpandConstant('{userappdata}\Sethu-Windows'), True, True, True);
    RegDeleteKeyIfEmpty(HKCU, 'Software\Sethu');
  end;
end;
