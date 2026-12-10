<p align="center">
  <img src="docs/banner.png" alt="QuickFavorites - your favorite shortcuts, one click away (illustration)" width="100%">
</p>

<p align="center">
  <img alt="License: MIT" src="https://img.shields.io/badge/License-MIT-green.svg">
  <img alt="Windows 10 | 11" src="https://img.shields.io/badge/Windows-10%20%7C%2011-0078D4">
  <img alt="PowerShell 5.1" src="https://img.shields.io/badge/PowerShell-5.1-5391FE">
  <img alt="No admin rights" src="https://img.shields.io/badge/admin%20rights-not%20required-brightgreen">
</p>

# QuickFavorites

**A floating favorites launcher for Windows 10 and 11 — with cascading menus and built-in file search.**

Windows 11 removed the classic taskbar toolbars. QuickFavorites brings back a fast, folder-driven launcher: a small, draggable **Desktop »** button opens a cascading menu of your favorite folders, files, applications and shortcuts.

It also includes **Quick Search**, which finds files and folders by name in the configured Favorites folder or a selected local fixed drive. You can choose an existing Favorites folder and use it directly. Changing the folder does not copy, move, overwrite or delete its contents.

QuickFavorites is built with Windows PowerShell 5.1 and Windows Forms. It runs in the current user's session and does not require administrator rights.

## Highlights

- **Floating launcher:** Move the Desktop » button, lock its position, or reset it.
- **Cascading favorites menu:** Organize shortcuts, files, applications and folders with ordinary folders and subfolders.
- **Built-in Quick Search:** Search filenames and folder names in Favorites or a selected local fixed drive.
- **Use-as-is folder selection:** Choose an existing folder directly. There are no Copy or Move migration options.
- **Keyboard shortcuts:** Open the menu, search, select the Favorites folder, lock/reset position, toggle startup and exit.
- **Multi-monitor recovery:** Saves the preferred display and position and attempts to recover after display changes.
- **No administrator rights:** Per-user installation and operation; no UAC elevation requested.
- **Readable PowerShell source:** No compiled application binary is required to run the portable script.

## Screenshots

> The menu and options images below show the existing launcher interface. A current Search-window screenshot will be added after the revised UI has been captured and verified on Windows.

<p align="center">
  <img src="docs/screenshots/menu.png" alt="Cascading favorites menu opening above the floating Desktop button (illustration)" width="85%">
</p>

<p align="center">
  <img src="docs/screenshots/options.png" alt="Right-click options: open folder, lock position, reset position, start with Windows, exit (illustration)" width="60%">
</p>

## Quick start

**Easiest - the installer (no admin rights needed):**

1. Download the latest ZIP from the [Releases page](../../releases) (or **Code > Download ZIP**).
2. Right-click the ZIP, choose **Properties**, tick **Unblock** if you see it, click OK - *then* extract it (it creates a folder named `QuickFavorites`).
3. Double-click **`Install.bat`** and answer a few yes/no questions (just press **Enter** for Yes):
   - create a **sample favorites menu** (folders, Notepad, Calculator, sample documents and web links) so you can try it immediately
   - create a **desktop shortcut**
   - start with Windows
4. The **Desktop »** button appears just above the taskbar. Click it.
5. Right-click the button, choose **Open favorites folder**, and replace the samples with your own shortcuts.

The installer copies the program to `%USERPROFILE%\QuickFavorites\`, so Start-with-Windows keeps working even if you delete the download. Re-run `Install.bat` any time to **update** - your own favorites and settings are never overwritten.

To start it again after you choose **Exit**, use the desktop shortcut or double-click `Start-QuickFavorites.bat`.

<details>
<summary>Manual install (no installer)</summary>

1. Download `FavoritesMenu.ps1` and `Start-QuickFavorites.bat` into the same folder and unblock both (right-click > Properties > Unblock).
2. Double-click `Start-QuickFavorites.bat`.

Or press **Win + R**, paste this, and press Enter. Add `-Detached` at the end to run in the current console and see warnings while troubleshooting:

```
powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File "%USERPROFILE%\QuickFavorites\FavoritesMenu.ps1"
```

</details>

The script starts itself in a separate hidden process, so closing any window you launched it from does not close the bar.

`-ExecutionPolicy Bypass` applies to that one PowerShell process only. It does not change your machine's policy and does not grant admin rights.

> **Managed work PC?** Group Policy, AppLocker or similar rules may still block scripts, even without admin rights. Follow your organization's IT policy.

## Features

| Feature | Details |
| --- | --- |
| Floating Desktop » button | Small, draggable, always-on-top launcher |
| Folder-driven cascading menu | Displays shortcuts, files, applications and subfolders from the selected Favorites folder |
| Use-as-is Favorites folder | Select an existing folder. Changing the folder does not copy, move, overwrite or delete its contents |
| Quick Search | Search by file or folder name in the configured Favorites folder or a selected local fixed drive |
| Search results | Shows name, type and containing location; double-click or press Enter to open |
| Search context menu | Right-click a result to open its containing folder and select the item |
| Search limits | Requires at least two characters; displays up to 300 matches; protected folders may be skipped |
| Search cancellation | Cancel an active search or close the Search window |
| Windows Shell icons | Uses Windows icons for menu items, cached for responsiveness |
| Lazy sub-menus | Subfolders load when opened |
| Draggable and lockable | Position is saved; Lock position prevents accidental movement |
| Monitor recovery | Remembers the preferred display and attempts to restore the launcher after display changes |
| Startup option | Current-user Windows startup entry; no administrator rights required |
| Single instance | Prevents multiple copies of the launcher from stacking |
| Dark interface | Dark-themed launcher, menus and Search window |
| Diagnostics | Writes `QuickFavorites.log` beside the running script |

## Keyboard shortcuts

All global shortcuts use **Ctrl + Alt + Shift**.

| Shortcut | Action |
| --- | --- |
| `Ctrl + Alt + Shift + M` | Show the Favorites menu |
| `Ctrl + Alt + Shift + F` | Open Quick Search |
| `Ctrl + Alt + Shift + O` | Open the configured Favorites folder in File Explorer |
| `Ctrl + Alt + Shift + P` | Choose an existing Favorites folder (use as-is) |
| `Ctrl + Alt + Shift + L` | Lock or unlock launcher position |
| `Ctrl + Alt + Shift + R` | Reset launcher position |
| `Ctrl + Alt + Shift + W` | Toggle Start with Windows |
| `Ctrl + Alt + Shift + X` | Exit QuickFavorites |

## Search scope and limits

Quick Search matches **file and folder names only**; it does not search inside document contents. The scope selector offers the configured Favorites folder and available local fixed drives. Network locations and removable drives are not included in the local fixed-drive list. The search requires at least two characters and shows up to 300 matches.

## How it compares

Several free projects solve the same Windows 11 gap in different ways. Pick whichever fits your workflow.

| Project | Approach |
| --- | --- |
| **QuickFavorites** (this project) | A floating, always-on-top button on the desktop; one readable PowerShell script |
| [TrayToolbar](https://github.com/brondavies/TrayToolbar) | Tray-icon menu built from a folder of shortcuts |
| [TaskFolder](https://github.com/rod-trent/TaskFolder) | System-tray launcher menu |
| [WinPinMenu](https://github.com/hatelamers/winpinmenu) | Pins a folder as a popup menu from the taskbar |
| [ExplorerPatcher](https://github.com/valinet/ExplorerPatcher) | Restores the Windows 10 taskbar, including its toolbars |

QuickFavorites' angle: you can *see* it on your desktop, move it where you want, and read the whole source in one file. Check each project's own page for its requirements.

## Using it

- **Left-click** the Desktop » button to open your favorites.
- **Drag** the button to move it. Use **Lock position** to prevent accidental movement.
- **Right-click** the button for launcher options.
- Organize favorites using subfolders. Folders sort first, with natural number order (2 before 10).
- **Search:** press `Ctrl + Alt + Shift + F`, enter at least two characters, and select Favorites folder or a local fixed drive. Double-click a result to open it; right-click to open its containing folder.
- **Change Favorites folder:** press `Ctrl + Alt + Shift + P` or choose **Set favorites folder** from the right-click menu. The selected folder is used as-is.

**Folder selection is Use-as-is only.** QuickFavorites does not provide Copy or Move migration choices and does not copy, move, overwrite or delete the selected folder's contents when changing the Favorites location.

## Where things are stored

| What | Location |
| --- | --- |
| Your shortcuts | `%USERPROFILE%\QuickFavorites\Menu` |
| Settings (position, lock) | `%USERPROFILE%\QuickFavorites\settings.json` |
| Optional autostart | `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`, value `QuickFavoritesBar` |

The script makes **no network connections**. Please do not commit your own shortcuts or `settings.json` to this repository.

## Uninstall

Double-click **`Uninstall.bat`** (from the downloaded folder). It stops the bar and removes "Start with Windows" and the desktop shortcut. It deletes your favorites and settings **only if you answer yes**.

Prefer to do it by hand? Right-click the bar, untick **Start with Windows**, choose **Exit**, then delete the script and, if you wish, the `%USERPROFILE%\QuickFavorites` folder.

## Known limitations

- **Unsigned scripts:** SmartScreen or antivirus software may show a warning. Review the source and follow your organization's security policy.
- **PowerShell requirement:** Built for Windows PowerShell 5.1. PowerShell 7 has not been validated.
- **Filename search only:** Quick Search does not index document contents.
- **Search result cap:** Search displays up to 300 matches.
- **Permissions:** Windows-protected or inaccessible folders may be skipped.
- **Drive scope:** Drive-wide search is limited to available local fixed drives.
- **Display variations:** Monitor recovery depends on Windows display enumeration and configuration. Docking stations, monitor arrangements and DPI combinations can behave differently.
- **Endpoint controls:** Organization-managed security policies may block PowerShell scripts or global keyboard hooks.

## Contributing

Bug reports, ideas and pull requests are welcome. When reporting a display problem, please include your Windows version, scaling and monitor setup.

**Real screenshots wanted:** if you run it, a screenshot (using demo shortcuts, no private folder names) is a great contribution.

## Credits

Created by [@ajay19886](https://github.com/ajay19886), developed with the assistance of Claude (Anthropic).

## License

[MIT](LICENSE) - free to use, change and share.
