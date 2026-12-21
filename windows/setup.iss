#ifndef WindowsBuild
#define WindowsBuild "0"
#endif

[Setup]
AppId=Sabuflix.Desktop
AppName=Sabuflix
AppVersion=0.1.{#WindowsBuild}
DefaultDirName={localappdata}\Programs\Sabuflix
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..
OutputBaseFilename=Sabuflix-Setup-x64
SetupIconFile=runner\resources\app_icon.ico
UninstallDisplayIcon={app}\sabuflix.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
[Languages]
Name: "ptbr"; MessagesFile: "compiler:Languages\BrazilianPortuguese.isl"
[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
[Icons]
Name: "{userprograms}\Sabuflix"; Filename: "{app}\sabuflix.exe"
[Run]
Filename: "{app}\sabuflix.exe"; Description: "Abrir Sabuflix"; Flags: postinstall nowait skipifsilent
