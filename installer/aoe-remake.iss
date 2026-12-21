; Inno Setup Script for AoE 1 Remake (Windows single-file Setup.exe builder)
[Setup]
AppName=AoE 1 Remake
AppVersion=0.5.0
DefaultDirName={autopf}\AoE 1 Remake
DefaultGroupName=AoE 1 Remake
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
OutputDir=..\dist\installer
OutputBaseFilename=AoE-Remake-Setup-x64
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Tasks]
Name: "desktopicon"; Description: "Desktop-Symbol erstellen"; GroupDescription: "Verknüpfungen:"

[Files]
Source: "..\dist\windows\AoE-Remake.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\dist\windows\aoe_godot.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\dist\windows\aoe-server.exe"; DestDir: "{app}"; Flags: ignoreversion skipifsourcedoesntexist
Source: "..\dist\windows\README-Spielen.txt"; DestDir: "{app}"; Flags: ignoreversion skipifsourcedoesntexist

[Icons]
Name: "{group}\AoE 1 Remake"; Filename: "{app}\AoE-Remake.exe"
Name: "{group}\Deinstallieren"; Filename: "{uninstallexe}"
Name: "{autodesktop}\AoE 1 Remake"; Filename: "{app}\AoE-Remake.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\AoE-Remake.exe"; Description: "AoE 1 Remake jetzt starten"; Flags: nowait postinstall skipifsilent
