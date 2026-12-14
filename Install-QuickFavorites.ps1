#Requires -Version 5.1
<#
.SYNOPSIS
    Installs (or removes) QuickFavorites for the current user. No administrator rights needed.

.DESCRIPTION
    Install : lets the user choose the installation folder, remembers that location for future
              updates/uninstall, optionally creates a sample favorites menu, a desktop shortcut
              and "start with Windows", then starts the bar.
              Re-running it simply updates the program files. Your own Menu folder and settings are
              never overwritten or deleted by an install or update.
    Uninstall: stops the bar and removes the startup entry and desktop shortcut. It deletes your
              favorites and settings only if you explicitly say yes.

.PARAMETER Uninstall
    Remove QuickFavorites instead of installing it.

.PARAMETER Quiet
    No questions. Install: update files, create the sample menu only if the Menu folder is empty,
    keep an existing autostart entry (never adds a new one), start the bar. Uninstall: never deletes your data.
#>
[CmdletBinding()]
param(
    [switch]$Uninstall,
    [switch]$Quiet
)

$ErrorActionPreference = 'Stop'

$src      = $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($src)) {
    Write-Host 'Please run this installer from its saved .ps1 file (not pasted into a console).' -ForegroundColor Red
    exit 1
}
$installKey = 'HKCU:\Software\QuickFavorites'
$runKey   = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$storedInstall = Get-ItemProperty -Path $installKey -Name 'InstallPath' -ErrorAction SilentlyContinue
$target = if ($storedInstall -and -not [string]::IsNullOrWhiteSpace($storedInstall.InstallPath)) {
    [Environment]::ExpandEnvironmentVariables([string]$storedInstall.InstallPath)
} else {
    Join-Path $env:USERPROFILE 'QuickFavorites'
}
$menuDir  = Join-Path $target 'Menu'
$runName  = 'QuickFavoritesBar'
$lnkPath  = Join-Path ([Environment]::GetFolderPath('Desktop')) 'QuickFavorites.lnk'
$appFiles = 'FavoritesMenu.ps1', 'Start-QuickFavorites.bat', 'Install-QuickFavorites.ps1'

# Windowless launcher: a tiny GUI-subsystem exe (compiled locally below) that starts the bar's
# PowerShell host with no console window at all. Plain "powershell.exe -WindowStyle Hidden" can only
# hide its console AFTER Windows created it, so with Windows Terminal as the default terminal a blank
# window stays open and closing it ends the bar. If the launcher cannot be built, the previous
# hidden-PowerShell launch is used instead.
function Build-Launcher {
    $exe = Join-Path $target 'QuickFavorites.exe'
    $code = @'
using System;
using System.Diagnostics;
using System.IO;

public static class QuickFavoritesLauncher
{
    public static void Main()
    {
        string dir = AppDomain.CurrentDomain.BaseDirectory;
        string script = Path.Combine(dir, "FavoritesMenu.ps1");
        if (!File.Exists(script)) { return; }
        string ps = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
        ProcessStartInfo psi = new ProcessStartInfo(ps,
            "-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -STA -File \"" + script + "\"");
        psi.UseShellExecute = false;
        psi.CreateNoWindow = true;
        psi.EnvironmentVariables["QF_WINDOWLESS"] = "1";
        psi.WorkingDirectory = dir;
        Process.Start(psi);
    }
}
'@
    try {
        if (Test-Path -LiteralPath $exe) { Remove-Item -LiteralPath $exe -Force -ErrorAction Stop }
        Add-Type -TypeDefinition $code -OutputAssembly $exe -OutputType WindowsApplication -ReferencedAssemblies 'System' -ErrorAction Stop
        return (Test-Path -LiteralPath $exe)
    } catch {
        Write-Host ('Note: the windowless launcher could not be built (' + $_.Exception.Message + '). Using the standard hidden launch instead.') -ForegroundColor Yellow
        return $false
    }
}

# Start the installed app without administrator rights: via the windowless launcher when it exists,
# otherwise through a hidden Windows PowerShell process.
function Get-StartupCommand {
    $launcher = Join-Path $target 'QuickFavorites.exe'
    if (Test-Path -LiteralPath $launcher) { return ('"{0}"' -f $launcher) }
    $file = Join-Path $target 'FavoritesMenu.ps1'
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    return ('"{0}" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File "{1}"' -f $ps, $file)
}

function Start-Bar {
    $launcher = Join-Path $target 'QuickFavorites.exe'
    if (Test-Path -LiteralPath $launcher) {
        Start-Process -FilePath $launcher -WorkingDirectory $target
        return
    }
    $file = Join-Path $target 'FavoritesMenu.ps1'
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $psArgs = '-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File "{0}"' -f $file
    Start-Process -FilePath $ps -ArgumentList $psArgs -WindowStyle Hidden
}

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
function Read-YesNo {
    param([string]$Question, [bool]$Default)
    if ($Quiet) { return $Default }
    $hint = if ($Default) { '[Y/n] (Enter = Yes)' } else { '[y/N] (Enter = No)' }
    while ($true) {
        $answer = (Read-Host "$Question $hint").Trim().ToLowerInvariant()
        if ($answer -eq '')               { return $Default }
        if ($answer -in 'y', 'yes')       { return $true }
        if ($answer -in 'n', 'no')        { return $false }
    }
}

function Select-InstallFolder {
    Add-Type -AssemblyName System.Windows.Forms

    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    $dialog.Description = 'Choose the folder where QuickFavorites should be installed. You can create a new folder here.'
    $dialog.ShowNewFolderButton = $true
    $initial = if (Test-Path -LiteralPath $target -PathType Container) { $target } else { $env:USERPROFILE }
    $dialog.SelectedPath = $initial

    try {
        $result = $dialog.ShowDialog()
        if ($result -ne [System.Windows.Forms.DialogResult]::OK) {
            throw 'Installation cancelled. No files were changed.'
        }

        $chosen = [System.IO.Path]::GetFullPath($dialog.SelectedPath).TrimEnd('\')
        $root = [System.IO.Path]::GetPathRoot($chosen).TrimEnd('\')
        if ([string]::IsNullOrWhiteSpace($chosen) -or $chosen -eq $root) {
            throw 'Please select a folder below the drive root, not the drive root itself.'
        }

        $sourcePath = [System.IO.Path]::GetFullPath($src).TrimEnd('\')
        if ($chosen.Equals($sourcePath, [System.StringComparison]::OrdinalIgnoreCase)) {
            throw 'The installation folder cannot be the extracted download/source folder. Choose a separate folder.'
        }
        return $chosen
    } finally {
        $dialog.Dispose()
    }
}

function New-Shortcut {
    param(
        [string]$Path,
        [string]$Target,
        [string]$WorkingDirectory = '',
        [int]$WindowStyle = 1,
        [string]$Description = ''
    )
    $ws = New-Object -ComObject WScript.Shell
    try {
        $s = $ws.CreateShortcut($Path)
        $s.TargetPath  = $Target
        if ($WorkingDirectory) { $s.WorkingDirectory = $WorkingDirectory }
        if ($Description)      { $s.Description = $Description }
        $s.WindowStyle = $WindowStyle
        $s.Save()
    } finally {
        [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($ws)
    }
}

# Stops a running bar (only processes whose command line mentions FavoritesMenu.ps1)
function Stop-QuickFavorites {
    Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe' OR Name = 'conhost.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -like '*FavoritesMenu.ps1*' -and $_.ProcessId -ne $PID } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
}

# Sample menu: files come from the "sample-menu" folder of the download; shortcuts to
# built-in Windows tools and your own folders are created here so the paths are always correct.
function New-SampleMenu {
    $null = New-Item -ItemType Directory -Path $menuDir -Force

    $sample = Join-Path $src 'sample-menu'
    if (Test-Path -LiteralPath $sample) {
        Copy-Item -Path (Join-Path $sample '*') -Destination $menuDir -Recurse -Force
    }

    $tools = Join-Path $menuDir '03 - Tools'
    $quick = Join-Path $menuDir '04 - Quick folders'
    $null = New-Item -ItemType Directory -Path $tools, $quick -Force

    $sys = Join-Path $env:SystemRoot 'System32'
    $toolList = [ordered]@{
        'Notepad'       = Join-Path $sys 'notepad.exe'
        'Calculator'    = Join-Path $sys 'calc.exe'
        'Paint'         = Join-Path $sys 'mspaint.exe'
        'Task Manager'  = Join-Path $sys 'taskmgr.exe'
        'File Explorer' = Join-Path $env:SystemRoot 'explorer.exe'
    }
    foreach ($name in $toolList.Keys) {
        if (Test-Path -LiteralPath $toolList[$name]) {
            New-Shortcut -Path (Join-Path $tools "$name.lnk") -Target $toolList[$name]
        }
    }

    $downloads = $null
    try { $downloads = (New-Object -ComObject Shell.Application).NameSpace('shell:Downloads').Self.Path } catch { }
    if (-not $downloads) { $downloads = Join-Path $env:USERPROFILE 'Downloads' }

    $folderList = [ordered]@{
        'Downloads' = $downloads
        'Documents' = [Environment]::GetFolderPath('MyDocuments')
        'Desktop'   = [Environment]::GetFolderPath('Desktop')
        'Pictures'  = [Environment]::GetFolderPath('MyPictures')
    }
    foreach ($name in $folderList.Keys) {
        $p = $folderList[$name]
        if ($p -and (Test-Path -LiteralPath $p)) {
            New-Shortcut -Path (Join-Path $quick "$name.lnk") -Target $p
        }
    }
}

# ---------------------------------------------------------------------------
# Install / update
# ---------------------------------------------------------------------------
function Install-App {
    foreach ($f in 'FavoritesMenu.ps1', 'Start-QuickFavorites.bat') {
        if (-not (Test-Path -LiteralPath (Join-Path $src $f))) {
            throw "$f was not found next to the installer. Extract the whole download first, then run Install.bat again."
        }
    }

    if (-not $Quiet) {
        $target = Select-InstallFolder
        $menuDir = Join-Path $target 'Menu'
    }

    Write-Host ''
    Write-Host 'QuickFavorites installer' -ForegroundColor Cyan
    Write-Host "Install folder: $target"
    Write-Host 'Questions: just press Enter for Yes, or type n for No.'
    Write-Host ''

    $null = New-Item -ItemType Directory -Path $target -Force
    Stop-QuickFavorites

    if ((Resolve-Path -LiteralPath $src).Path -ine (Resolve-Path -LiteralPath $target).Path) {
        foreach ($f in $appFiles) {
            Copy-Item -LiteralPath (Join-Path $src $f) -Destination $target -Force
        }
    }
    Get-ChildItem -LiteralPath $target -File | Unblock-File -ErrorAction SilentlyContinue
    if (Build-Launcher) {
        Write-Host 'Windowless launcher built (no console window at sign-in).' -ForegroundColor Green
    }
    New-Item -Path $installKey -Force | Out-Null
    Set-ItemProperty -Path $installKey -Name 'InstallPath' -Value $target -Type String
    Write-Host 'Program files installed (existing favorites and settings were not touched).' -ForegroundColor Green

    # Sample menu - only offered when there are no favorites yet
    $hasMenu = (Test-Path -LiteralPath $menuDir) -and
               (Get-ChildItem -LiteralPath $menuDir -Force -ErrorAction SilentlyContinue | Select-Object -First 1)
    if (-not $hasMenu) {
        if (Read-YesNo 'Create a sample favorites menu so you can try it right away?' $true) {
            New-SampleMenu
            Write-Host 'Sample menu created.' -ForegroundColor Green
        } else {
            $null = New-Item -ItemType Directory -Path $menuDir -Force
        }
    }

    # Quiet updates preserve the existing desktop-shortcut state; they do not create one.
    $shortcutExists = Test-Path -LiteralPath $lnkPath
    $createShortcut = if ($Quiet) { $shortcutExists } else { Read-YesNo 'Create a desktop shortcut to start QuickFavorites?' $true }
    if ($createShortcut) {
        # Recreate the shortcut during interactive installs/updates so stale targets are repaired.
        $launcherExe = Join-Path $target 'QuickFavorites.exe'
        $shortcutTarget = if (Test-Path -LiteralPath $launcherExe) { $launcherExe } else { Join-Path $target 'Start-QuickFavorites.bat' }
        New-Shortcut -Path $lnkPath -Target $shortcutTarget `
                     -WorkingDirectory $target -WindowStyle 7 -Description 'Start QuickFavorites'
        Write-Host $(if ($shortcutExists) { 'Desktop shortcut repaired/updated.' } else { 'Desktop shortcut created.' }) -ForegroundColor Green
    }

    # Quiet updates preserve whether autostart was already enabled; interactive installs ask.
    $existing = Get-ItemProperty -Path $runKey -Name $runName -ErrorAction SilentlyContinue
    $enableStartup = if ($Quiet) { [bool]$existing } else { ([bool]$existing -or (Read-YesNo 'Start QuickFavorites automatically when you sign in to Windows?' $true)) }
    if ($enableStartup) {
        New-Item -Path $runKey -Force | Out-Null
        Set-ItemProperty -Path $runKey -Name $runName -Value (Get-StartupCommand) -Type String
        Write-Host 'Start with Windows is on.' -ForegroundColor Green
    }

    # Start the bar
    Start-Bar

    Write-Host ''
    Write-Host 'Done! Look for the "Desktop >>" button just above the taskbar.' -ForegroundColor Cyan
    Write-Host 'Tip: right-click the button for options. To start it again later, use the desktop shortcut or'
    Write-Host "     $target\Start-QuickFavorites.bat"
    Write-Host 'Keyboard shortcuts:'
    Write-Host '  Ctrl+Alt+Shift+M  Show favorites menu'
    Write-Host '  Ctrl+Alt+Shift+F  Open Quick Search'
    Write-Host '  Ctrl+Alt+Shift+O  Open favorites folder in File Explorer'
    Write-Host '  Ctrl+Alt+Shift+P  Set favorites folder (use existing folder as-is)'
    Write-Host '  Ctrl+Alt+Shift+L  Lock/unlock launcher position'
    Write-Host '  Ctrl+Alt+Shift+R  Reset launcher position'
    Write-Host '  Ctrl+Alt+Shift+W  Toggle Start with Windows'
    Write-Host '  Ctrl+Alt+Shift+X  Exit QuickFavorites'
    Write-Host "Diagnostics log: $target\QuickFavorites.log"
    Write-Host "Install location is saved for future updates: $installKey\InstallPath"
}

# ---------------------------------------------------------------------------
# Uninstall
# ---------------------------------------------------------------------------
function Uninstall-App {
    Write-Host ''
    Write-Host 'Removing QuickFavorites...' -ForegroundColor Cyan
    Stop-QuickFavorites
    Remove-ItemProperty -Path $runKey -Name $runName -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $lnkPath -Force -ErrorAction SilentlyContinue
    Write-Host 'Stopped the bar, removed "start with Windows" and the desktop shortcut.' -ForegroundColor Green

    if (Test-Path -LiteralPath $target) {
        if (Read-YesNo "Also DELETE the folder $target, including your favorites menu and settings?" $false) {
            try {
                Set-Location -LiteralPath $env:SystemRoot     # never delete the folder we are standing in
                # cmd's rd removes junctions/symlinks as links only - it never deletes what they point to
                Start-Process -FilePath 'cmd.exe' -ArgumentList '/c', ('rd /s /q "{0}"' -f $target) -Wait -WindowStyle Hidden
                if (Test-Path -LiteralPath $target) { throw 'some files are still in use or protected' }
                Write-Host 'Folder deleted.' -ForegroundColor Green
            } catch {
                Write-Host "Some files could not be deleted ($($_.Exception.Message)). You can delete the folder manually." -ForegroundColor Yellow
            }
        } else {
            Write-Host "Kept $target (your favorites and settings)."
        }
    }
    Remove-ItemProperty -Path $installKey -Name 'InstallPath' -ErrorAction SilentlyContinue
    Write-Host 'Done.'
}

# ---------------------------------------------------------------------------
try {
    if (-not $env:USERPROFILE) { throw 'The USERPROFILE environment variable is not set.' }
    if ($Uninstall) { Uninstall-App } else { Install-App }
} catch {
    Write-Host ''
    Write-Host "Something went wrong: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}