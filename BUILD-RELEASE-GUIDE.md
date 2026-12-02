# QuickFavorites Windows release build kit

This adds a per-user Windows installer build and a portable ZIP build.

## Build
1. Open **Actions** → **Build QuickFavorites Windows releases** → **Run workflow**.
2. Download the `QuickFavorites-Windows` artifact.

Outputs:
- `QuickFavorites-Setup.exe` — Inno Setup installer with `PrivilegesRequired=lowest`; it installs under `%USERPROFILE%\QuickFavorites` without requesting elevation.
- `QuickFavorites-Portable.zip` — no-setup distribution bundle with the existing scripts, launchers, docs, license and sample menu.

## Installer behaviour
The installer creates a Start Menu shortcut and then runs the project's existing interactive `Install-QuickFavorites.ps1`. That script manages the sample menu, Desktop shortcut and optional Start with Windows preference. Existing favourites and settings are not overwritten by an update.

During uninstall, the existing uninstall script runs in quiet mode to remove the startup registration and Desktop shortcut. User files not owned by Inno Setup (including the Menu folder and settings) are left in place. This is intentional data protection.

Taskbar pinning is not forced. After install, pin the shortcut manually using Windows if the option is available.

No UAC bypass is used. The setup is per-user. Because the installer is unsigned, SmartScreen reputation warnings may appear; that is separate from an elevation prompt.

## Portable ZIP
The ZIP does not run a setup process. QuickFavorites still uses its existing data location at `%USERPROFILE%\QuickFavorites`; this bundle is not an isolated USB mode.

## Publish a permanent GitHub Release
After building and testing both outputs, push a version tag, e.g.:
```powershell
git tag v1.0.0
git push origin v1.0.0
```
The workflow then attaches both files to a GitHub Release.
