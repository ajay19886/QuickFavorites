# QuickFavorites Windows release build kit

Adds a Windows per-user installer build and a portable ZIP build.

## Files
- `.github/workflows/release-windows.yml`
- `installer/QuickFavorites.iss`

## Build
1. Copy these two files into the matching paths in the repository.
2. Commit and push to `main`.
3. Open **Actions** → **Build QuickFavorites Windows releases** → **Run workflow**.
4. Download the `QuickFavorites-Windows` artifact.

Outputs:
- `QuickFavorites-Setup.exe` — Inno Setup installer with `PrivilegesRequired=lowest` (no elevation).
- `QuickFavorites-Portable.zip` — bundle containing the existing script, launchers, docs, and sample menu.

## Installer behaviour
The installer targets `%USERPROFILE%\\QuickFavorites`, preserving the existing installation convention. It creates Desktop and Start Menu shortcuts, then launches the original interactive `Install-QuickFavorites.ps1` so its sample menu, desktop shortcut and startup prompts remain intact. The uninstall hook invokes the existing uninstall flow, which prompts before deleting the user's favorites and settings. No forced pinning: after setup, right-click the taskbar/shortcut and use **Pin to taskbar** if Windows offers it.

No UAC bypass is used. The installer is per-user. Unsigned SmartScreen reputation warnings may still appear; those are separate from elevation prompts.

## Portable ZIP
This is a portable *distribution bundle* (no setup required); the application's existing data path remains `%USERPROFILE%\\QuickFavorites`. It is not an isolated USB mode.

## Release
After checking the build and testing installation/uninstallation, push a version tag:
```powershell
git tag v1.0.0
git push origin v1.0.0
```
The workflow attaches the two files to a GitHub Release.
