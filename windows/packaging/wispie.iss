; wispie Windows installer (Inno Setup 6).
; Stage the GPUI executable as build/windows/desktop-x64/wispie.exe.
; Compile: iscc /DMyAppVersion=<version> windows\packaging\wispie.iss
#ifndef MyAppVersion
  #define MyAppVersion "1.3.3"
#endif

[Setup]
AppId={{268D1B56-28AC-416D-83CA-114929289DF4}
AppName=wispie
AppVersion={#MyAppVersion}
AppPublisher=sillygru
DefaultDirName={autopf}\wispie
DefaultGroupName=wispie
OutputDir=..\..\build\windows-installer
OutputBaseFilename=Wispie-Setup-x64
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
SetupIconFile=..\..\assets\app_icon.ico
UninstallDisplayIcon={app}\wispie.exe

[Files]
Source: "..\..\build\windows\desktop-x64\wispie.exe"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{group}\wispie"; Filename: "{app}\wispie.exe"
Name: "{autodesktop}\wispie"; Filename: "{app}\wispie.exe"; Tasks: desktopicon

[Tasks]
Name: "desktopicon"; Description: "Create a &desktop icon"; Flags: unchecked

[Run]
Filename: "{app}\wispie.exe"; Description: "Launch wispie"; Flags: nowait postinstall skipifsilent
