#define MyAppName "QuickFavorites"
#define MyAppVersion "1.2.1"
#define MyAppPublisher "Ajay Naik"
#define MyAppURL "https://github.com/ajay19886/QuickFavorites"

[Setup]
AppId={{9E45D5AE-4C35-4C75-A7B4-2D8F0D7A9E31}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
DefaultDirName={%USERPROFILE}\QuickFavorites
DisableDirPage=yes
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\dist
OutputBaseFilename=QuickFavorites-Setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
UninstallDisplayName=QuickFavorites
CloseApplications=yes
RestartApplications=no
Uninstallable=yes

[Files]
Source: "..\FavoritesMenu.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\Start-QuickFavorites.bat"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\Install-QuickFavorites.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\sample-menu\*"; DestDir: "{app}\sample-menu"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\QuickFavorites"; Filename: "{app}\Start-QuickFavorites.bat"; WorkingDir: "{app}"

[Run]
; Keep the existing installer prompts and behaviour; the script creates the Desktop
; shortcut only when the user agrees and asks separately about Start with Windows.
Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\Install-QuickFavorites.ps1"""; StatusMsg: "Configuring QuickFavorites for this Windows account..."; Flags: waituntilterminated

[UninstallRun]
; Remove startup registration and Desktop shortcut without deleting user favorites/settings.
Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\Install-QuickFavorites.ps1"" -Uninstall -Quiet"; Flags: runhidden waituntilterminated; RunOnceId: "QuickFavoritesCleanup"

[UninstallDelete]
; Only the compiled launcher is removed; user-created Menu contents and settings are deliberately preserved.
Type: files; Name: "{app}\QuickFavorites.exe"
