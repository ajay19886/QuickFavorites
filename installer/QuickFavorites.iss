#define MyAppName "QuickFavorites"
#define MyAppVersion "1.0.0"
#define MyAppPublisher "Ajay Naik"
#define MyAppURL "https://github.com/ajay19886/QuickFavorites"

[Setup]
AppId={{9E45D5AE-4C35-4C75-A7B4-2D8F0D7A9E31}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
DefaultDirName={userprofile}\\QuickFavorites
DisableDirPage=yes
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\\dist
OutputBaseFilename=QuickFavorites-Setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
UninstallDisplayName=QuickFavorites
CloseApplications=yes
RestartApplications=no
Uninstallable=yes

[Files]
Source: "..\\FavoritesMenu.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\\Start-QuickFavorites.bat"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\\Install-QuickFavorites.ps1"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\\QuickFavorites"; Filename: "{app}\\Start-QuickFavorites.bat"; WorkingDir: "{app}"
Name: "{autodesktop}\\QuickFavorites"; Filename: "{app}\\Start-QuickFavorites.bat"; WorkingDir: "{app}"

[Run]
; Run the EXISTING full installer interactively after files are copied. This retains its
; sample-menu, shortcut and startup prompts and its current-user-only behaviour.
Filename: "{sys}\\WindowsPowerShell\\v1.0\\powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\\Install-QuickFavorites.ps1"""; StatusMsg: "Configuring QuickFavorites for this Windows account..."; Flags: postinstall

[UninstallRun]
; Same user-scoped cleanup and explicit data-deletion prompt as the existing project.
Filename: "{sys}\\WindowsPowerShell\\v1.0\\powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\\Install-QuickFavorites.ps1"" -Uninstall"; Flags: runhidden waituntilterminated; RunOnceId: "QuickFavoritesCleanup"

; No UninstallDelete section: user data under {app} is retained unless user explicitly deletes it.
