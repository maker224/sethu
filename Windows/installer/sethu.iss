#ifndef MyAppVersion
  #define MyAppVersion "1.1.26"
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

[Files]
Source: "..\dist\win-x64\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Sethu"; Filename: "{app}\Sethu.exe"
Name: "{autodesktop}\Sethu"; Filename: "{app}\Sethu.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\Sethu.exe"; Description: "Launch Sethu"; Flags: nowait postinstall skipifsilent
