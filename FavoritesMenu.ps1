#Requires -Version 5.1
<#
.SYNOPSIS
    Floating "Desktop >>" quick-launch bar that shows a folder of shortcuts as a menu.
    Position is saved against the home monitor; temporary fallback is used while it is disconnected and the bar returns when it reconnects.

.NOTES
    Log file         : beside this script (QuickFavorites.log)
    Favorites folder : selected by the user; defaults to the per-user Menu folder
    Settings file    : per-user QuickFavorites settings location
    Run manually     : double-click Start-QuickFavorites.bat (or use Install.bat for a one-click setup)
    Right-click the bar for: Open folder, Lock position, Reset position, Start with Windows, Exit.
#>

param([switch]$Detached, [switch]$Foreground)

# Always run the bar in its own process that has NO console window. When Windows Terminal is the
# default terminal, "powershell.exe -WindowStyle Hidden" cannot hide the window it is started in,
# so a blank terminal stays open and closing it would close the bar. Whatever launches this script
# (Windows startup entry, shortcut, .bat, Win+R) therefore only acts as a short-lived starter: it
# starts a windowless copy (CREATE_NO_WINDOW) and exits, which also closes its own window.
# -Foreground keeps the bar in the current console (handy for debugging: warnings stay visible).
# -Detached is accepted only so older shortcuts and startup entries keep working.
if (-not $Foreground -and $env:QF_WINDOWLESS -ne '1' -and $PSCommandPath) {
    try {
        $ps  = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName         = $ps
        $psi.Arguments        = '-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -STA -File "{0}"' -f $PSCommandPath
        $psi.UseShellExecute  = $false
        $psi.CreateNoWindow   = $true
        $psi.WorkingDirectory = Split-Path -Parent $PSCommandPath
        $psi.EnvironmentVariables['QF_WINDOWLESS'] = '1'
        [void][System.Diagnostics.Process]::Start($psi)
        return
    } catch { }   # if the relaunch fails, simply continue in this process
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# Per-user diagnostic log; logging failures must never interrupt the launcher.
$script:logFile = Join-Path $PSScriptRoot 'QuickFavorites.log'
$script:loggedOnce = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
function Write-QFLog {
    param([string]$Message, [string]$Level = 'INFO', [switch]$Once)
    try {
        if ($Once -and -not $script:loggedOnce.Add(('{0}|{1}' -f $Level, $Message))) { return }
        $dir = Split-Path -Parent $script:logFile
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        if ((Test-Path -LiteralPath $script:logFile) -and (Get-Item -LiteralPath $script:logFile).Length -gt 1MB) {
            for ($n = 3; $n -ge 1; $n--) {
                $from = if ($n -eq 1) { $script:logFile } else { "$($script:logFile).$($n-1)" }
                $to = "$($script:logFile).$n"
                if (Test-Path -LiteralPath $from) {
                    if (Test-Path -LiteralPath $to) { Remove-Item -LiteralPath $to -Force -ErrorAction SilentlyContinue }
                    Move-Item -LiteralPath $from -Destination $to -Force -ErrorAction SilentlyContinue
                }
            }
        }
        Add-Content -LiteralPath $script:logFile -Value ('{0:yyyy-MM-dd HH:mm:ss.fff} [{1}] {2}' -f (Get-Date), $Level, $Message) -Encoding UTF8
    } catch { }
}

# ---------------------------------------------------------------------------
# Single instance (a second launch exits silently instead of stacking a bar)
# ---------------------------------------------------------------------------
$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, 'Local\QuickFavoritesBar', [ref]$createdNew)
if (-not $createdNew) { $mutex.Dispose(); return }
Write-QFLog "QuickFavorites started. Application directory: $PSScriptRoot" INFO

# ---------------------------------------------------------------------------
# DPI awareness - must happen before any window is created (sharp text, correct
# coordinates on 125% / 150% displays)
# ---------------------------------------------------------------------------
try {
    Add-Type -Namespace QuickFav -Name Native -ReferencedAssemblies 'System.Drawing' -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
[DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr value);
[DllImport("user32.dll")] public static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);
[DllImport("user32.dll")] public static extern bool UnregisterHotKey(IntPtr hWnd, int id);
[DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
[DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int index);
[DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int cmd);
[DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
[DllImport("shell32.dll")] static extern int SHQueryUserNotificationState(out int state);

// Restores the TopMost flag if some other program cleared it (no activation, no move)
public static void EnsureTopMost(IntPtr h) {
    if ((GetWindowLong(h, -20) & 0x8) == 0) SetWindowPos(h, new IntPtr(-1), 0, 0, 0, 0, 0x13);
}
public static bool IsShown(IntPtr h) { return IsWindowVisible(h); }
// Hide / show WITHOUT stealing focus from the app the user is working in
public static void SetShown(IntPtr h, bool show) { ShowWindow(h, show ? 4 : 0); }
// 2 = full-screen app, 3 = Direct3D full-screen, 4 = presentation mode, 5 = normal
public static int FullScreenState() {
    int s;
    return SHQueryUserNotificationState(out s) == 0 ? s : 5;
}

// ---- Shell icons (same icons Explorer shows) ----
[StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
struct SHFILEINFO {
    public IntPtr hIcon;
    public int iIcon;
    public uint dwAttributes;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string szDisplayName;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 80)]  public string szTypeName;
}
[DllImport("shell32.dll", CharSet = CharSet.Unicode)]
static extern IntPtr SHGetFileInfo(string path, uint attrs, ref SHFILEINFO fi, uint size, uint flags);
[DllImport("user32.dll")] static extern bool DestroyIcon(IntPtr h);

// isFolder   : generic folder icon, no disk access
// byExtension: icon of the file TYPE (docx, pdf...), no disk access
// otherwise  : the item's own icon (.lnk target, .exe, .ico, .url)
public static System.Drawing.Icon GetShellIcon(string path, bool isFolder, bool byExtension) {
    SHFILEINFO fi = new SHFILEINFO();
    uint flags = 0x100 | 0x1;                 // SHGFI_ICON | SHGFI_SMALLICON
    uint attrs = 0;
    if (isFolder)         { flags |= 0x10; attrs = 0x10; }   // SHGFI_USEFILEATTRIBUTES + FILE_ATTRIBUTE_DIRECTORY
    else if (byExtension) { flags |= 0x10; attrs = 0x80; }   // SHGFI_USEFILEATTRIBUTES + FILE_ATTRIBUTE_NORMAL
    SHGetFileInfo(path, attrs, ref fi, (uint)Marshal.SizeOf(fi), flags);
    if (fi.hIcon == IntPtr.Zero) return null;
    System.Drawing.Icon clone = (System.Drawing.Icon)System.Drawing.Icon.FromHandle(fi.hIcon).Clone();
    DestroyIcon(fi.hIcon);
    return clone;
}
'@
    # System-DPI awareness keeps the one-time $scale factor and every window consistent
    # on all monitors. Per-Monitor-V2 would need live re-layout that this script does not do.
    [void][QuickFav.Native]::SetProcessDPIAware()
} catch {
    # The bar can still run without native display helpers.
    Write-QFLog "Native helpers unavailable: $($_.Exception.Message)" WARN
}
# A Form subclass receives WM_HOTKEY messages registered with RegisterHotKey.
try {
    Add-Type -ReferencedAssemblies 'System.Windows.Forms' -TypeDefinition @'
using System;
using System.Windows.Forms;
namespace QuickFav {
    public class HotkeyForm : Form {
        public event Action<int> HotkeyPressed;
        protected override void WndProc(ref Message m) {
            if (m.Msg == 0x0312) {
                var handler = HotkeyPressed;
                if (handler != null) handler(m.WParam.ToInt32());
            }
            base.WndProc(ref m);
        }
    }
}
'@
} catch {
    Write-QFLog "Native hotkey window unavailable: $($_.Exception.Message)" WARN
}
# Search worker runs entirely in compiled .NET code. PowerShell scriptblocks are
# deliberately kept off the worker thread to avoid "no runspace" failures.
try {
    Add-Type -ReferencedAssemblies 'System', 'System.Core' -TypeDefinition @'
using System;
using System.IO;
using System.Collections.Generic;
using System.ComponentModel;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
namespace QuickFav {
    public sealed class SearchSummary {
        public int Count { get; set; }
        public bool Skipped { get; set; }
        public bool Cancelled { get; set; }
        public bool Truncated { get; set; }
        public string Error { get; set; }
    }
    public class SearchWorker : BackgroundWorker {
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        static extern SafeFileHandle CreateFile(string name, uint access, uint share, IntPtr security,
            uint creation, uint flags, IntPtr template);
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        static extern uint GetFinalPathNameByHandle(SafeFileHandle handle, System.Text.StringBuilder path,
            uint length, uint flags);
        static readonly System.Text.StringBuilder CanonicalBuffer = new System.Text.StringBuilder(32768);
        static readonly object CanonicalLock = new object();
        static string CanonicalDirectory(string path) {
            try {
                using (SafeFileHandle h = CreateFile(path, 0, 7, IntPtr.Zero, 3, 0x02000000, IntPtr.Zero)) {
                    if (h == null || h.IsInvalid) return null;
                    lock (CanonicalLock) {
                    CanonicalBuffer.Length = 0;
                    uint n = GetFinalPathNameByHandle(h, CanonicalBuffer, (uint)CanonicalBuffer.Capacity, 0);
                    if (n == 0 || n >= CanonicalBuffer.Capacity) return null;
                    string value = CanonicalBuffer.ToString();
                    if (value.StartsWith(@"\\?\UNC\", StringComparison.OrdinalIgnoreCase))
                        value = @"\\" + value.Substring(8);
                    else if (value.StartsWith(@"\\?\", StringComparison.OrdinalIgnoreCase))
                        value = value.Substring(4);
                    return value.TrimEnd('\\');
                    }
                }
            } catch { return null; }
        }
        public SearchWorker() {
            WorkerReportsProgress = true;
            WorkerSupportsCancellation = true;
        }
        protected override void OnDoWork(DoWorkEventArgs e) {
            string root = (string)((object[])e.Argument)[0];
            string term = (string)((object[])e.Argument)[1];
            var summary = new SearchSummary();
            string canonicalRoot = CanonicalDirectory(root) ?? Path.GetFullPath(root);
            string rootPrefix = canonicalRoot.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar) + Path.DirectorySeparatorChar;
            var stack = new Stack<string>();
            var visited = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            stack.Push(root);
            while (stack.Count > 0 && !CancellationPending) {
                string folder = stack.Pop();
                try {
                    string canonical = CanonicalDirectory(folder);
                    if (canonical == null) {
                        if ((File.GetAttributes(folder) & FileAttributes.ReparsePoint) != 0) { summary.Skipped = true; continue; }
                        canonical = Path.GetFullPath(folder);
                    }
                    if (!canonical.Equals(canonicalRoot, StringComparison.OrdinalIgnoreCase) &&
                        !canonical.StartsWith(rootPrefix, StringComparison.OrdinalIgnoreCase)) { summary.Skipped = true; continue; }
                    if (!visited.Add(canonical)) continue;
                    foreach (string entry in Directory.EnumerateFileSystemEntries(folder)) {
                        if (CancellationPending) break;
                        try {
                            FileAttributes attributes = File.GetAttributes(entry);
                            bool isDir = (attributes & FileAttributes.Directory) == FileAttributes.Directory;
                            string name = Path.GetFileName(entry);
                            if (name.IndexOf(term, StringComparison.OrdinalIgnoreCase) >= 0) {
                                string kind = isDir ? "Folder" : Path.GetExtension(entry).TrimStart('.').ToUpperInvariant();
                                string parent = Path.GetDirectoryName(entry) ?? "";
                                ReportProgress(0, new string[] { name, kind, parent, entry });
                                summary.Count++;
                                if (summary.Count >= 300) { summary.Truncated = true; break; }
                            }
                            // Follow junctions/symlinks, but canonicalize each directory before
                            // traversal so cycles and duplicate aliases are visited only once.
                            if (isDir) stack.Push(entry);
                        } catch { summary.Skipped = true; }
                    }
                } catch { summary.Skipped = true; }
                if (summary.Truncated) break;
            }
            summary.Cancelled = CancellationPending;
            e.Result = summary;
            e.Cancel = false;
        }
    }
}
'@
} catch {
    Write-QFLog "Search engine could not be loaded: $($_.Exception.Message)" ERROR
}
[System.Windows.Forms.Application]::EnableVisualStyles()

# ---------------------------------------------------------------------------
# Paths and settings
# ---------------------------------------------------------------------------
$scriptPath   = $PSCommandPath
$baseDir      = Join-Path $env:USERPROFILE 'QuickFavorites'
$defaultRoot  = Join-Path $baseDir 'Menu'
$settingsFile = Join-Path $baseDir 'settings.json'
$script:root  = $defaultRoot
$runKey       = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$runName      = 'QuickFavoritesBar'
$skipAttr     = [System.IO.FileAttributes]'Hidden,System'   # hides desktop.ini, Thumbs.db etc.

# Reliable per-user sign-in command. Run-key launches PowerShell hidden directly;
# avoiding conhost --headless here prevents startup failures on some Windows 11 builds.
function Get-StartupCommand {
    # Prefer the windowless launcher built by the installer (no console window, so nothing to close
    # by accident); fall back to a hidden PowerShell process when it is not present.
    $launcher = Join-Path (Split-Path -Parent $scriptPath) 'QuickFavorites.exe'
    if (Test-Path -LiteralPath $launcher) { return ('"{0}"' -f $launcher) }
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    return ('"{0}" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File "{1}"' -f $ps, $scriptPath)
}

$script:settings = @{ Left = $null; Top = $null; OffsetX = 15; OffsetBottom = 0; HomeDeviceName = ''; HomeWidth = 0; HomeHeight = 0; Locked = $false; MenuPath = $defaultRoot }
try {
    if (Test-Path -LiteralPath $settingsFile) {
        $json = Get-Content -LiteralPath $settingsFile -Raw | ConvertFrom-Json
        if ($null -ne $json.Left)   { $script:settings.Left   = [int]$json.Left }
        if ($null -ne $json.Top)    { $script:settings.Top    = [int]$json.Top }
        if ($null -ne $json.OffsetX) { $script:settings.OffsetX = [int]$json.OffsetX }
        if ($null -ne $json.OffsetBottom) { $script:settings.OffsetBottom = [int]$json.OffsetBottom }
        if ($null -ne $json.HomeDeviceName) { $script:settings.HomeDeviceName = [string]$json.HomeDeviceName }
        if ($null -ne $json.HomeWidth)  { $script:settings.HomeWidth  = [int]$json.HomeWidth }
        if ($null -ne $json.HomeHeight) { $script:settings.HomeHeight = [int]$json.HomeHeight }
        if ($null -ne $json.Locked) { $script:settings.Locked = [bool]$json.Locked }
        if ($null -ne $json.MenuPath -and -not [string]::IsNullOrWhiteSpace([string]$json.MenuPath)) {
            $script:settings.MenuPath = [Environment]::ExpandEnvironmentVariables([string]$json.MenuPath)
        }
    }
} catch { Write-QFLog "Settings load failed; defaults will be used: $($_.Exception.Message)" WARN }

$script:root = [System.IO.Path]::GetFullPath([string]$script:settings.MenuPath)
$script:settings.MenuPath = $script:root
$null = New-Item -ItemType Directory -Path $script:root -Force -ErrorAction SilentlyContinue

function Save-Settings {
    try {
        $script:settings | ConvertTo-Json | Set-Content -LiteralPath $settingsFile -Encoding UTF8 -ErrorAction Stop
    } catch { Write-QFLog "Settings write failed: $($_.Exception.Message)" ERROR }
}

# ---------------------------------------------------------------------------
# Main bar
# ---------------------------------------------------------------------------
$script:hotkeyWindowAvailable = $false
try {
    if ('QuickFav.HotkeyForm' -as [type]) {
        $form = New-Object QuickFav.HotkeyForm
        $script:hotkeyWindowAvailable = $true
    } else {
        throw 'Hotkey window type is unavailable.'
    }
} catch {
    Write-QFLog "Global shortcuts unavailable; mouse controls remain enabled. $($_.Exception.Message)" WARN
    $form = New-Object System.Windows.Forms.Form
}
$form.Text            = 'Desktop'
$form.FormBorderStyle = 'None'
$form.StartPosition   = 'Manual'
$form.TopMost         = $true
$form.ShowInTaskbar   = $false
$form.BackColor       = [System.Drawing.Color]::FromArgb(38, 55, 70)

$g = $form.CreateGraphics(); $scale = $g.DpiX / 96.0; $g.Dispose()
$form.Size = New-Object System.Drawing.Size([int](110 * $scale), [int](34 * $scale))

$button = New-Object System.Windows.Forms.Button
$button.Text      = 'Desktop  ' + [char]0x00BB          # built from a char code: no file-encoding problems
$button.Dock      = 'Fill'
$button.TabStop   = $false
$button.FlatStyle = 'Flat'
$button.FlatAppearance.BorderSize         = 0
$button.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::FromArgb(55, 78, 98)
$button.FlatAppearance.MouseDownBackColor = [System.Drawing.Color]::FromArgb(70, 95, 118)
$button.BackColor = $form.BackColor
$button.ForeColor = [System.Drawing.Color]::White
$button.Font      = New-Object System.Drawing.Font('Segoe UI', 9)
$form.Controls.Add($button)

$menu = New-Object System.Windows.Forms.ContextMenuStrip
$menu.Font            = New-Object System.Drawing.Font('Segoe UI', 10)
$menu.ShowImageMargin = $true
$menu.ShowItemToolTips = $true
$iconSize = [int][Math]::Round(16 * $scale)
$menu.ImageScalingSize = New-Object System.Drawing.Size($iconSize, $iconSize)

# Dark theme for the dropdowns, matching the bar (falls back to the normal look if compiling fails)
$darkRenderer = $null
try {
    Add-Type -ReferencedAssemblies 'System.Windows.Forms', 'System.Drawing' -TypeDefinition @'
using System.Drawing;
using System.Windows.Forms;
public class QfColors : ProfessionalColorTable {
    static Color Bg  = Color.FromArgb(38, 55, 70);
    static Color Sel = Color.FromArgb(55, 78, 98);
    static Color Brd = Color.FromArgb(70, 95, 118);
    public override Color ToolStripDropDownBackground { get { return Bg; } }
    public override Color ImageMarginGradientBegin { get { return Bg; } }
    public override Color ImageMarginGradientMiddle { get { return Bg; } }
    public override Color ImageMarginGradientEnd { get { return Bg; } }
    public override Color MenuBorder { get { return Brd; } }
    public override Color MenuItemBorder { get { return Brd; } }
    public override Color MenuItemSelected { get { return Sel; } }
    public override Color MenuItemSelectedGradientBegin { get { return Sel; } }
    public override Color MenuItemSelectedGradientEnd { get { return Sel; } }
    public override Color MenuItemPressedGradientBegin { get { return Sel; } }
    public override Color MenuItemPressedGradientMiddle { get { return Sel; } }
    public override Color MenuItemPressedGradientEnd { get { return Sel; } }
    public override Color SeparatorDark { get { return Brd; } }
    public override Color SeparatorLight { get { return Brd; } }
    public override Color CheckBackground { get { return Sel; } }
    public override Color CheckSelectedBackground { get { return Sel; } }
    public override Color CheckPressedBackground { get { return Sel; } }
}

// Draws a clearly visible white tick (the default tick is dark and disappears on a dark menu)
public class QfRenderer : ToolStripProfessionalRenderer {
    public QfRenderer(ProfessionalColorTable table) : base(table) { }
    // White sub-menu arrows (the default arrow is dark and hard to see on the dark menu)
    protected override void OnRenderArrow(ToolStripArrowRenderEventArgs e) {
        e.ArrowColor = Color.White;
        base.OnRenderArrow(e);
    }
    protected override void OnRenderItemCheck(ToolStripItemImageRenderEventArgs e) {
        Rectangle r = e.ImageRectangle;
        Graphics g = e.Graphics;
        g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
        using (SolidBrush b = new SolidBrush(Color.FromArgb(70, 95, 118)))
            g.FillRectangle(b, r);
        using (Pen p = new Pen(Color.White, 2f)) {
            g.DrawLines(p, new Point[] {
                new Point(r.Left + 4, r.Top + r.Height / 2),
                new Point(r.Left + r.Width / 2 - 1, r.Bottom - 5),
                new Point(r.Right - 4, r.Top + 4) });
        }
    }
}
'@
    $darkRenderer = New-Object QfRenderer -ArgumentList (New-Object QfColors)
    $darkRenderer.RoundedEdges = $false
    $menu.Renderer = $darkRenderer
} catch {
    $darkRenderer = $null
    Write-Warning "Dark menu theme unavailable: $($_.Exception.Message)"
}
$menuFore = if ($darkRenderer) { [System.Drawing.Color]::White } else { [System.Drawing.SystemColors]::ControlText }

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
function Show-Warning {
    param([string]$Message)
    [void][System.Windows.Forms.MessageBox]::Show(
        $form, $Message, 'Quick Favorites',
        [System.Windows.Forms.MessageBoxButtons]::OK,
        [System.Windows.Forms.MessageBoxIcon]::Warning)
}

# Icons are cached (per path for .lnk/.exe/.ico/.url, per extension otherwise)
$script:iconCache = @{}
function Test-QFNetworkDrivePath {
    param([string]$CandidatePath)
    if ([string]::IsNullOrWhiteSpace($CandidatePath)) { return $false }
    if ($CandidatePath.StartsWith('\\') -or $CandidatePath.StartsWith('//')) { return $true }
    if ($CandidatePath -match '^[A-Za-z]:\\') {
        try {
            $driveRoot = [System.IO.Path]::GetPathRoot($CandidatePath)
            return ([System.IO.DriveInfo]::new($driveRoot).DriveType -eq [System.IO.DriveType]::Network)
        } catch { return $false }
    }
    return $false
}

function Get-ItemImage {
    param([string]$Path, [bool]$IsFolder)
    try {
        $ext = [System.IO.Path]::GetExtension($Path).ToLowerInvariant()
        $key = if ($IsFolder) { '<folder>' }
               elseif ($ext -in '.lnk', '.exe', '.ico', '.url', '') { $Path }
               else { $ext }
        if (-not $script:iconCache.ContainsKey($key)) {
            $byExt = (-not $IsFolder) -and ($ext -notin '.lnk', '.exe', '.ico', '.url', '')
            $icon  = $null
            # Do not synchronously query Shell icons for UNC paths; network shortcuts
            # can stall the WinForms UI while Explorer resolves an unavailable share.
            $isNetworkPath = Test-QFNetworkDrivePath -CandidatePath $Path
            if (-not $isNetworkPath -and $ext -eq '.lnk') {
                $linkShell = $null
                try {
                    $linkShell = New-Object -ComObject WScript.Shell
                    $linkTarget = [string]$linkShell.CreateShortcut($Path).TargetPath
                    if (Test-QFNetworkDrivePath -CandidatePath $linkTarget) { $isNetworkPath = $true }
                } catch { Write-QFLog "Shortcut target inspection failed for '$Path': $($_.Exception.Message)" WARN }
                finally { if ($linkShell) { [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($linkShell) } }
            }
            if (-not $isNetworkPath) {
                try { $icon = [QuickFav.Native]::GetShellIcon($Path, $IsFolder, $byExt) }
                catch { Write-QFLog "Shell icon lookup failed for '$Path': $($_.Exception.Message)" WARN }
                if (-not $icon -and -not $IsFolder) {
                    try { $icon = [System.Drawing.Icon]::ExtractAssociatedIcon($Path) }
                    catch { Write-QFLog "Associated icon lookup failed for '$Path': $($_.Exception.Message)" WARN }
                }
            }
            if ($icon) { $script:iconCache[$key] = $icon.ToBitmap(); $icon.Dispose() }
            else       { $script:iconCache[$key] = $null }
        }
        return $script:iconCache[$key]
    } catch { Write-QFLog "Icon generation failed for '$Path': $($_.Exception.Message)" WARN; return $null }
}

function Clear-MenuItems {
    param([System.Windows.Forms.ToolStripItemCollection]$Items)
    $old = @($Items)
    $Items.Clear()
    foreach ($i in $old) { $i.Dispose() }     # avoids leaking handles on every rebuild
}

function Start-Favorite {
    param([string]$Path)
    try {
        if (-not (Test-Path -LiteralPath $Path)) { throw "This item no longer exists:`n$Path" }
        Start-Process -FilePath $Path -ErrorAction Stop
    } catch {
        Show-Warning $_.Exception.Message
    }
}

# Opens a folder from the menu in Explorer (instead of drilling down into it) and closes the menu
function Open-FavoriteFolder {
    param([string]$Path)
    try { $menu.Close() } catch { }
    Start-Favorite -Path $Path
}

$natural = { [regex]::Replace($_.Name, '\d+', { param($m) $m.Value.PadLeft(12, '0') }) }

# Adds one level only. Sub-folders are filled when they are opened (lazy), so a
# big or looping folder tree (junctions/symlinks) can never freeze the bar.
function Add-Entries {
    param(
        [System.Windows.Forms.ToolStripItemCollection]$Items,
        [string]$Folder
    )

    try {
        $all = @(Get-ChildItem -LiteralPath $Folder -Force -ErrorAction Stop)
    } catch {
        # Access denied, offline network share, folder deleted... show it in the menu instead of hiding it
        $bad = New-Object System.Windows.Forms.ToolStripMenuItem("(can't open this folder)")
        $bad.Enabled     = $false
        $bad.ToolTipText = $_.Exception.Message
        [void]$Items.Add($bad)
        return
    }

    $entries = @($all |
        Where-Object { ([int]($_.Attributes -band $skipAttr)) -eq 0 } |
        Sort-Object @{ Expression = { -not $_.PSIsContainer } }, @{ Expression = $natural })

    foreach ($entry in $entries) {
        $item = New-Object System.Windows.Forms.ToolStripMenuItem
        $item.ToolTipText = $entry.FullName
        $item.ForeColor = $menuFore
        $item.Image = Get-ItemImage -Path $entry.FullName -IsFolder $entry.PSIsContainer

        if ($entry.PSIsContainer) {
            $item.Text = $entry.Name -replace '&', '&&'            # '&' would otherwise become a hotkey underline
            $item.Tag  = $entry.FullName
            $item.ToolTipText = "$($entry.FullName)`n(Double-click or right-click to open this folder)"

            # Hover/click still drills down; double-click or right-click opens the folder itself
            $item.DoubleClickEnabled = $true
            $item.Add_DoubleClick({
                param($sender, $e)
                Open-FavoriteFolder -Path ([string]$sender.Tag)
            })
            $item.Add_MouseUp({
                param($sender, $e)
                if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Right) {
                    Open-FavoriteFolder -Path ([string]$sender.Tag)
                }
            })

            [void]$item.DropDownItems.Add((New-Object System.Windows.Forms.ToolStripMenuItem('...')))   # placeholder so the arrow shows
            $item.Add_DropDownOpening({
                param($sender, $e)
                Clear-MenuItems $sender.DropDownItems
                Add-Entries -Items $sender.DropDownItems -Folder ([string]$sender.Tag)
                if ($sender.DropDownItems.Count -eq 0) {
                    $empty = New-Object System.Windows.Forms.ToolStripMenuItem('(empty)')
                    $empty.Enabled = $false
                    [void]$sender.DropDownItems.Add($empty)
                }
            })
        }
        else {
            # Hide .lnk/.url extensions, keep others so "Report.docx" and "Report.pdf" stay distinguishable
            $ext  = $entry.Extension.ToLowerInvariant()
            $name = if ($ext -in '.lnk', '.url') { [System.IO.Path]::GetFileNameWithoutExtension($entry.Name) } else { $entry.Name }
            $item.Text = $name -replace '&', '&&'
            $item.Tag  = $entry.FullName
            $item.Add_Click({
                param($sender, $e)
                Start-Favorite -Path ([string]$sender.Tag)
            })
        }
        [void]$Items.Add($item)
    }
}

function Get-PreferredScreen {
    # Prefer the physically largest available display. Do not assume that an
    # external monitor is always non-primary: Windows allows the external display
    # to be configured as the primary display.
    $screens = @([System.Windows.Forms.Screen]::AllScreens)
    if ($screens.Count -gt 0) {
        return ($screens | Sort-Object `
            @{ Expression = { $_.WorkingArea.Width * $_.WorkingArea.Height }; Descending = $true }, `
            @{ Expression = { $_.Primary }; Descending = $true } |
            Select-Object -First 1)
    }
    return [System.Windows.Forms.Screen]::PrimaryScreen
}

function Test-PositionOnAnyScreen {
    param([int]$X, [int]$Y)
    foreach ($screen in @([System.Windows.Forms.Screen]::AllScreens)) {
        if (Test-PositionOnScreen -X $X -Y $Y -Screen $screen) { return $true }
    }
    return $false
}

function Test-PositionOnScreen {
    param([int]$X, [int]$Y, [System.Windows.Forms.Screen]$Screen)
    if ($null -eq $Screen) { return $false }
    $wa = $Screen.WorkingArea
    # Require the entire bar to fit inside the preferred monitor's work area.
    return ($X -ge $wa.Left -and $Y -ge $wa.Top -and
            ($X + $form.Width) -le $wa.Right -and ($Y + $form.Height) -le $wa.Bottom)
}

function Get-VisiblePosition {
    # Clamp coordinates to a specified monitor. The preferred external display is
    # used by default; this avoids Screen.FromRectangle choosing the wrong display
    # when saved coordinates are stale or completely off-screen.
    param([int]$X, [int]$Y, [System.Windows.Forms.Screen]$TargetScreen = $null)
    if ($null -eq $TargetScreen) { $TargetScreen = Get-PreferredScreen }
    $wa = $TargetScreen.WorkingArea
    $maxX = [Math]::Max($wa.Left, $wa.Right - $form.Width)
    $maxY = [Math]::Max($wa.Top,  $wa.Bottom - $form.Height)
    $nx = [Math]::Max($wa.Left, [Math]::Min($X, $maxX))
    $ny = [Math]::Max($wa.Top,  [Math]::Min($Y, $maxY))
    return [System.Drawing.Point]::new([int]$nx, [int]$ny)
}

function Get-TaskbarAnchoredPosition {
    # Position relative to the selected monitor's usable work area, not absolute
    # desktop coordinates. WorkingArea automatically accounts for the taskbar
    # whether it is at the bottom, top, left, or right of the display.
    $screen = Get-PreferredScreen
    $wa = $screen.WorkingArea
    $offsetX = [int]$script:settings.OffsetX
    $offsetBottom = [int]$script:settings.OffsetBottom
    $x = $wa.Left + $offsetX
    $y = $wa.Bottom - $form.Height - $offsetBottom
    return Get-VisiblePosition $x $y $screen
}

function Save-CurrentPosition {
    $script:settings.Left = [int]$form.Left
    $script:settings.Top  = [int]$form.Top

    # Store position relative to the taskbar/work area so Windows changing
    # monitor origins after sign-in, lock/unlock or resume cannot randomize it.
    $screen = [System.Windows.Forms.Screen]::FromRectangle(
        (New-Object System.Drawing.Rectangle($form.Left, $form.Top, $form.Width, $form.Height)))
    if ($null -eq $screen) { $screen = Get-PreferredScreen }
    $wa = $screen.WorkingArea
    $script:settings.OffsetX = [int]($form.Left - $wa.Left)
    $script:settings.OffsetBottom = [int]($wa.Bottom - ($form.Top + $form.Height))
    $script:settings.HomeDeviceName = [string]$screen.DeviceName
    $script:settings.HomeWidth  = [int]$screen.Bounds.Width
    $script:settings.HomeHeight = [int]$screen.Bounds.Height
    Save-Settings
}

# Finds the user's home monitor. Windows can renumber \\.\DISPLAYn after docking, so a
# name match is trusted only if the resolution still matches; otherwise a monitor with
# the saved resolution is used when exactly one exists.
function Get-HomeScreen {
    $name = [string]$script:settings.HomeDeviceName
    if ([string]::IsNullOrWhiteSpace($name)) { return $null }
    $w = [int]$script:settings.HomeWidth
    $h = [int]$script:settings.HomeHeight
    $screens = @([System.Windows.Forms.Screen]::AllScreens)
    $byName = $screens | Where-Object { $_.DeviceName -eq $name } | Select-Object -First 1
    if ($byName -and ($w -le 0 -or ($byName.Bounds.Width -eq $w -and $byName.Bounds.Height -eq $h))) { return $byName }
    if ($w -gt 0) {
        $bySize = @($screens | Where-Object { $_.Bounds.Width -eq $w -and $_.Bounds.Height -eq $h })
        if ($bySize.Count -eq 1) { return $bySize[0] }
    }
    return $byName
}

function Get-DisplaySignature {
    return ((@([System.Windows.Forms.Screen]::AllScreens) | Sort-Object DeviceName | ForEach-Object {
        '{0}:{1},{2},{3},{4}:{5}' -f $_.DeviceName, $_.Bounds.X, $_.Bounds.Y, $_.Bounds.Width, $_.Bounds.Height, $_.Primary
    }) -join '|')
}

# ---------------------------------------------------------------------------
# Left click: show favorites (opens upward near the bottom, downward near the top)
# ---------------------------------------------------------------------------
$script:dragging      = $false
$script:suppressClick = $false
$script:mouseStart    = [System.Drawing.Point]::Empty
$script:formStart     = [System.Drawing.Point]::Empty
$dragThreshold        = [int][Math]::Round(6 * $scale)

$button.Add_Click({
    if ($script:suppressClick) { $script:suppressClick = $false; return }

    Clear-MenuItems $menu.Items
    Add-Entries -Items $menu.Items -Folder $script:root
    if ($menu.Items.Count -eq 0) {
        $empty = New-Object System.Windows.Forms.ToolStripMenuItem('(no favorites yet - right-click the bar > Open favorites folder)')
        $empty.Enabled = $false
        [void]$menu.Items.Add($empty)
    }

    $wa = [System.Windows.Forms.Screen]::FromControl($form).WorkingArea
    if ($form.Top -gt ($wa.Top + $wa.Height / 2)) {
        $menu.Show($button, [System.Drawing.Point]::new(0, 0), [System.Windows.Forms.ToolStripDropDownDirection]::AboveRight)
    } else {
        $menu.Show($button, [System.Drawing.Point]::new(0, $button.Height), [System.Windows.Forms.ToolStripDropDownDirection]::BelowRight)
    }
})

# ---------------------------------------------------------------------------
# Drag to move (disabled while locked), position saved on release
# ---------------------------------------------------------------------------
$button.Add_MouseDown({
    param($sender, $e)
    if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
        $script:dragging      = $false
        $script:suppressClick = $false
        $script:mouseStart    = [System.Windows.Forms.Control]::MousePosition
        $script:formStart     = $form.Location
    }
})

$button.Add_MouseMove({
    param($sender, $e)
    if ($script:settings.Locked) { return }
    if ($e.Button -ne [System.Windows.Forms.MouseButtons]::Left) { return }

    $cur = [System.Windows.Forms.Control]::MousePosition
    $dx  = $cur.X - $script:mouseStart.X
    $dy  = $cur.Y - $script:mouseStart.Y

    if ($script:dragging -or [Math]::Abs($dx) -gt $dragThreshold -or [Math]::Abs($dy) -gt $dragThreshold) {
        $script:dragging = $true
        $nextX = $script:formStart.X + $dx
        $nextY = $script:formStart.Y + $dy
        $nextRect = New-Object System.Drawing.Rectangle($nextX, $nextY, $form.Width, $form.Height)
        $dragScreen = [System.Windows.Forms.Screen]::FromRectangle($nextRect)
        $form.Location = Get-VisiblePosition $nextX $nextY $dragScreen
    }
})

$button.Add_MouseUp({
    if ($script:dragging) {
        $script:dragging      = $false
        $script:suppressClick = $true
        Save-CurrentPosition
    } else {
        $script:suppressClick = $false
    }
})

# ---------------------------------------------------------------------------
# Change Favorites folder. The selected folder is used directly (Use as-is).
# No files or folders are copied, moved, overwritten, or deleted.
# ---------------------------------------------------------------------------
function Set-FavoritesFolder {
    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    $dialog.Description = 'Choose the existing folder QuickFavorites should use directly for its menu items.'
    $dialog.ShowNewFolderButton = $true
    if (Test-Path -LiteralPath $script:root -PathType Container) {
        $dialog.SelectedPath = $script:root
    } elseif (Test-Path -LiteralPath $defaultRoot -PathType Container) {
        $dialog.SelectedPath = $defaultRoot
    }

    try {
        if ($dialog.ShowDialog($form) -ne [System.Windows.Forms.DialogResult]::OK) { return }
        $destination = [System.IO.Path]::GetFullPath($dialog.SelectedPath)
        if ([string]::IsNullOrWhiteSpace($destination) -or
            -not (Test-Path -LiteralPath $destination -PathType Container)) {
            Show-Warning 'Please select an existing folder.'
            return
        }

        $destinationRoot = [System.IO.Path]::GetPathRoot($destination)
        if (-not [string]::Equals($destination, $destinationRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
            $destination = $destination.TrimEnd('\')
        }

        $source = [System.IO.Path]::GetFullPath($script:root)
        $sourceRoot = [System.IO.Path]::GetPathRoot($source)
        if (-not [string]::Equals($source, $sourceRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
            $source = $source.TrimEnd('\')
        }

        if ([string]::Equals($source, $destination, [System.StringComparison]::OrdinalIgnoreCase)) {
            [void][System.Windows.Forms.MessageBox]::Show(
                $form, 'This is already the active Favorites folder.', 'QuickFavorites',
                [System.Windows.Forms.MessageBoxButtons]::OK,
                [System.Windows.Forms.MessageBoxIcon]::Information)
            return
        }

        # Use the selected folder as-is. Do not enumerate, copy, move, or delete its contents.
        $script:root = $destination
        $script:settings.MenuPath = $destination
        Save-Settings

        [void][System.Windows.Forms.MessageBox]::Show(
            $form,
            "Favorites folder updated successfully.`n`nQuickFavorites will now use this folder directly:`n$destination`n`nNo files were copied, moved, overwritten, or deleted.",
            'QuickFavorites',
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Information)
    } catch {
        Show-Warning ("Could not change the Favorites folder.`n`n" + $_.Exception.Message + "`n`nThe active folder has not been changed.")
    } finally {
        $dialog.Dispose()
    }
}

# ---------------------------------------------------------------------------
# Quick Search: search configured Favorites folder or a selected local drive.
# Filename/path matching only in this release; no document-content indexing.
# ---------------------------------------------------------------------------
function Show-QuickSearch {
    if ($script:searchForm -and -not $script:searchForm.IsDisposed) {
        $script:searchForm.Activate()
        return
    }

    $sf = New-Object System.Windows.Forms.Form
    $sf.Text = 'QuickFavorites Search'
    $sf.StartPosition = 'CenterScreen'
    $sf.ClientSize = New-Object System.Drawing.Size(800, 500)
    $sf.MinimumSize = New-Object System.Drawing.Size(620, 400)
    $sf.Font = New-Object System.Drawing.Font('Segoe UI', 9)
    $sf.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::Dpi
    $sf.BackColor = [System.Drawing.Color]::FromArgb(38, 55, 70)
    $sf.ForeColor = [System.Drawing.Color]::White
    $sf.KeyPreview = $true

    # Layout uses docked containers instead of fixed coordinates so controls
    # resize together and remain aligned at different window sizes / DPI scales.
    $topPanel = New-Object System.Windows.Forms.Panel
    $topPanel.Dock = [System.Windows.Forms.DockStyle]::Top
    $topPanel.Height = 76
    $topPanel.Padding = New-Object System.Windows.Forms.Padding(12, 10, 12, 4)
    $topPanel.BackColor = $sf.BackColor

    $searchRow = New-Object System.Windows.Forms.TableLayoutPanel
    $searchRow.Dock = [System.Windows.Forms.DockStyle]::Top
    $searchRow.Height = 34
    $searchRow.ColumnCount = 3
    $searchRow.RowCount = 1
    $searchRow.Margin = [System.Windows.Forms.Padding]::Empty
    $searchRow.Padding = [System.Windows.Forms.Padding]::Empty
    $searchRow.ColumnStyles.Clear()
    [void]$searchRow.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::Percent, 55)))
    [void]$searchRow.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::Percent, 29)))
    [void]$searchRow.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::Percent, 16)))
    $searchRow.RowStyles.Clear()
    [void]$searchRow.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Percent, 100)))

    $query = New-Object System.Windows.Forms.TextBox
    $query.Dock = [System.Windows.Forms.DockStyle]::Fill
    $query.Margin = New-Object System.Windows.Forms.Padding(0, 2, 8, 2)
    $query.Font = New-Object System.Drawing.Font('Segoe UI', 11)
    $query.BackColor = [System.Drawing.Color]::FromArgb(30, 43, 55)
    $query.ForeColor = [System.Drawing.Color]::FromArgb(240, 244, 248)
    $query.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle

    $scope = New-Object System.Windows.Forms.ComboBox
    $scope.Dock = [System.Windows.Forms.DockStyle]::Fill
    $scope.Margin = New-Object System.Windows.Forms.Padding(0, 2, 8, 2)
    $scope.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
    $scope.BackColor = [System.Drawing.Color]::FromArgb(30, 43, 55)
    $scope.ForeColor = [System.Drawing.Color]::FromArgb(240, 244, 248)
    $scope.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    [void]$scope.Items.Add('Favorites folder')
    foreach ($drive in [System.IO.DriveInfo]::GetDrives()) {
        if ($drive.IsReady -and $drive.DriveType -eq [System.IO.DriveType]::Fixed) {
            [void]$scope.Items.Add(("Drive {0}" -f $drive.Name.TrimEnd('\')))
        }
    }
    $scope.SelectedIndex = 0

    $searchButton = New-Object System.Windows.Forms.Button
    $searchButton.Text = 'Search'
    $searchButton.Dock = [System.Windows.Forms.DockStyle]::Fill
    $searchButton.Margin = New-Object System.Windows.Forms.Padding(0, 1, 0, 1)
    $searchButton.Enabled = $true
    $searchButton.BackColor = [System.Drawing.Color]::FromArgb(55, 78, 98)
    $searchButton.ForeColor = [System.Drawing.Color]::White
    $searchButton.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $searchButton.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(90, 115, 138)

    [void]$searchRow.Controls.Add($query, 0, 0)
    [void]$searchRow.Controls.Add($scope, 1, 0)
    [void]$searchRow.Controls.Add($searchButton, 2, 0)

    $hint = New-Object System.Windows.Forms.Label
    $hint.Dock = [System.Windows.Forms.DockStyle]::Bottom
    $hint.Height = 24
    $hint.Margin = [System.Windows.Forms.Padding]::Empty
    $hint.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $hint.ForeColor = [System.Drawing.Color]::FromArgb(205, 215, 225)
    $hint.Text = 'Enter part of a file or folder name. Double-click to open; right-click for its location.'

    [void]$topPanel.Controls.Add($hint)
    [void]$topPanel.Controls.Add($searchRow)

    $results = New-Object System.Windows.Forms.ListView
    $results.Dock = [System.Windows.Forms.DockStyle]::Fill
    $results.Margin = New-Object System.Windows.Forms.Padding(12, 0, 12, 0)
    $results.View = [System.Windows.Forms.View]::Details
    $results.FullRowSelect = $true
    $results.GridLines = $false
    $results.HideSelection = $false
    $results.BackColor = [System.Drawing.Color]::FromArgb(30, 43, 55)
    $results.ForeColor = [System.Drawing.Color]::FromArgb(240, 244, 248)
    [void]$results.Columns.Add('Name', 300)
    [void]$results.Columns.Add('Type', 110)
    [void]$results.Columns.Add('Location', 360)

    $footer = New-Object System.Windows.Forms.Panel
    $footer.Dock = [System.Windows.Forms.DockStyle]::Bottom
    $footer.Height = 46
    $footer.Padding = New-Object System.Windows.Forms.Padding(12, 7, 12, 7)
    $footer.BackColor = $sf.BackColor

    $status = New-Object System.Windows.Forms.Label
    $status.Dock = [System.Windows.Forms.DockStyle]::Fill
    $status.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $status.ForeColor = [System.Drawing.Color]::FromArgb(205, 215, 225)
    $status.Text = 'Search starts when you type at least 2 characters.'

    $cancel = New-Object System.Windows.Forms.Button
    $cancel.Text = 'Cancel search'
    $cancel.Dock = [System.Windows.Forms.DockStyle]::Right
    $cancel.Width = 122
    $cancel.Margin = New-Object System.Windows.Forms.Padding(8, 0, 0, 0)
    $cancel.Enabled = $false
    $cancel.BackColor = [System.Drawing.Color]::FromArgb(55, 78, 98)
    $cancel.ForeColor = [System.Drawing.Color]::White
    $cancel.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat

    [void]$footer.Controls.Add($status)
    [void]$footer.Controls.Add($cancel)

    # Add fill content first, then the fixed top and bottom bands.
    [void]$sf.Controls.Add($results)
    [void]$sf.Controls.Add($footer)
    [void]$sf.Controls.Add($topPanel)

    $resizeSearchColumns = {
        if ($results.Columns.Count -eq 3) {
            $usableWidth = [Math]::Max(300, $results.ClientSize.Width - 4)
            $results.Columns[0].Width = [int]($usableWidth * 0.38)
            $results.Columns[1].Width = [int]($usableWidth * 0.14)
            $results.Columns[2].Width = [Math]::Max(80, $usableWidth - $results.Columns[0].Width - $results.Columns[1].Width)
        }
    }
    $results.Add_SizeChanged($resizeSearchColumns)
    $sf.Add_Shown($resizeSearchColumns)
    $script:searchForm = $sf
    $worker = New-Object QuickFav.SearchWorker
    $script:searchWorker = $worker
    $script:searchRerun = $false

    $worker.add_ProgressChanged({
        param($sender, $e)
        $v = [string[]]$e.UserState
        $li = New-Object System.Windows.Forms.ListViewItem($v[0])
        [void]$li.SubItems.Add($v[1])
        [void]$li.SubItems.Add($v[2])
        $li.Tag = $v[3]
        [void]$results.Items.Add($li)
    })
    $worker.add_RunWorkerCompleted({
        param($sender, $e)
        $cancel.Enabled = $false
        $searchButton.Enabled = $true
        $sf.Cursor = [System.Windows.Forms.Cursors]::Default
        if ($e.Error) {
            $detail = $e.Error.GetBaseException().Message
            $status.Text = "Search error: $detail"
        } elseif ($e.Cancelled -or ($e.Result -and $e.Result.Cancelled)) {
            $status.Text = 'Search cancelled.'
        } elseif ($e.Result) {
            $n = $e.Result.Count
            $status.Text = if ($e.Result.Truncated) { "Showing first 300 matches. Refine your search for more." } else { "$n matching item(s) found." }
            if ($e.Result.Skipped) { $status.Text += ' Some protected folders were skipped.' }
        } else {
            $status.Text = 'Search ended without a result. Check the selected folder or drive.'
        }
        if ($script:searchRerun -and -not $sf.IsDisposed) {
            $script:searchRerun = $false
            $debounce.Start()
        }
    })

    $debounce = New-Object System.Windows.Forms.Timer
    $debounce.Interval = 450
    $startSearch = {
        $debounce.Stop()
        $term = $query.Text.Trim()
        if ($term.Length -lt 2) {
            if ($worker.IsBusy) { $worker.CancelAsync() }
            $results.Items.Clear()
            $status.Text = 'Enter at least 2 characters.'
            return
        }
        if ($worker.IsBusy) {
            $script:searchRerun = $true
            $status.Text = 'Finishing the previous search before starting the new one...'
            $worker.CancelAsync()
            return
        }
        $results.Items.Clear()
        if ($scope.SelectedIndex -eq 0) {
            $searchRoot = $script:root
        } else {
            $searchRoot = ([string]$scope.SelectedItem).Substring(6) + '\'
        }
        if (-not (Test-Path -LiteralPath $searchRoot -PathType Container)) {
            $status.Text = "Search location is not available: $searchRoot"
            $searchButton.Enabled = $true
            return
        }
        $status.Text = "Searching '$term' in $searchRoot ..."
        $searchButton.Enabled = $false
        $sf.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
        $cancel.Enabled = $true
        $worker.RunWorkerAsync([object[]]@([string]$searchRoot, [string]$term))
    }
    $debounce.Add_Tick({ & $startSearch })
    $searchButton.Add_Click({
        $debounce.Stop()
        & $startSearch
    })
    $query.Add_KeyDown({
        if ($_.KeyCode -eq [System.Windows.Forms.Keys]::Enter) {
            $debounce.Stop()
            & $startSearch
            $_.SuppressKeyPress = $true
        } elseif ($_.KeyCode -eq [System.Windows.Forms.Keys]::Down -and $results.Items.Count -gt 0) {
            $results.Focus()
            $results.Items[0].Selected = $true
            $_.SuppressKeyPress = $true
        }
    })
    $query.Add_TextChanged({
        $debounce.Stop()
        if ($query.Text.Trim().Length -ge 2) {
            $status.Text = 'Ready. Searching shortly, or click Search.'
            $debounce.Start()
        }
        else {
            if ($worker.IsBusy) { $worker.CancelAsync() }
            $results.Items.Clear()
            $status.Text = 'Enter at least 2 characters.'
        }
    })
    $scope.Add_SelectedIndexChanged({ if ($query.Text.Trim().Length -ge 2) { $debounce.Stop(); $debounce.Start() } })
    $cancel.Add_Click({ if ($worker.IsBusy) { $worker.CancelAsync(); $status.Text = 'Cancelling search...' } })

    $openSelected = {
        if ($results.SelectedItems.Count -gt 0) {
            $target = [string]$results.SelectedItems[0].Tag
            if (Test-Path -LiteralPath $target) { Start-Process -FilePath $target }
        }
    }
    $results.Add_DoubleClick($openSelected)
    $results.Add_KeyDown({ if ($_.KeyCode -eq [System.Windows.Forms.Keys]::Enter) { & $openSelected; $_.SuppressKeyPress = $true } })
    $results.Add_MouseUp({
        if ($_.Button -eq [System.Windows.Forms.MouseButtons]::Right) {
            $hitItem = $results.GetItemAt($_.X, $_.Y)
            if ($hitItem) {
                $results.SelectedItems.Clear()
                $hitItem.Selected = $true
            }
        }
        if ($_.Button -eq [System.Windows.Forms.MouseButtons]::Right -and $results.SelectedItems.Count -gt 0) {
            # Store the selected path on each menu item. Do not rely on the
            # temporary $target variable inside a later event-handler scope.
            $selectedPath = [string]$results.SelectedItems[0].Tag
            if ([string]::IsNullOrWhiteSpace($selectedPath)) { return }

            if ($script:searchContextMenu) { $script:searchContextMenu.Dispose() }
            $cm = New-Object System.Windows.Forms.ContextMenuStrip
            $script:searchContextMenu = $cm
            $cm.Font = $sf.Font
            if ($darkRenderer) { $cm.Renderer = $darkRenderer }
            if ($darkRenderer) {
                $cm.ForeColor = [System.Drawing.Color]::White
                $cm.BackColor = [System.Drawing.Color]::FromArgb(38, 55, 70)
            } else {
                $cm.ForeColor = [System.Drawing.SystemColors]::MenuText
                $cm.BackColor = [System.Drawing.SystemColors]::Menu
            }
            $open = New-Object System.Windows.Forms.ToolStripMenuItem('Open')
            $open.Tag = $selectedPath
            $open.Add_Click({
                param($sender, $eventArgs)
                $pathToOpen = [string]$sender.Tag
                if (-not [string]::IsNullOrWhiteSpace($pathToOpen) -and
                    (Test-Path -LiteralPath $pathToOpen)) {
                    Start-Process -FilePath $pathToOpen
                }
            })

            $loc = New-Object System.Windows.Forms.ToolStripMenuItem('Open containing folder')
            $loc.Tag = $selectedPath
            $loc.Add_Click({
                param($sender, $eventArgs)
                $pathToLocate = [string]$sender.Tag
                if ([string]::IsNullOrWhiteSpace($pathToLocate) -or
                    -not (Test-Path -LiteralPath $pathToLocate)) { return }

                $folderToOpen = [System.IO.Path]::GetDirectoryName($pathToLocate)
                if (-not [string]::IsNullOrWhiteSpace($folderToOpen) -and
                    (Test-Path -LiteralPath $folderToOpen -PathType Container)) {
                    Start-Process -FilePath 'explorer.exe' -ArgumentList ('/select,"{0}"' -f $pathToLocate)
                }
            })
            [void]$cm.Items.Add($open)
            [void]$cm.Items.Add($loc)
            $cm.Show($results, $_.Location)
        }
    })
    $sf.Add_KeyDown({
        if ($_.KeyCode -eq [System.Windows.Forms.Keys]::Escape) { $sf.Close(); $_.SuppressKeyPress = $true }
        elseif ($_.KeyCode -eq [System.Windows.Forms.Keys]::Down -and $query.Focused -and $results.Items.Count -gt 0) { $results.Focus(); $results.Items[0].Selected = $true; $_.SuppressKeyPress = $true }
    })
    $sf.Add_FormClosing({ if ($worker.IsBusy) { $worker.CancelAsync() } })
    $sf.Add_FormClosed({
        $debounce.Stop(); $debounce.Dispose()
        if ($script:searchContextMenu) { $script:searchContextMenu.Dispose(); $script:searchContextMenu = $null }
        if ($worker.IsBusy) { $worker.CancelAsync() }
        $worker.Dispose()
        $script:searchForm = $null
        $script:searchWorker = $null
    })
    $sf.Add_Shown({ $query.Focus() })
    [void]$sf.ShowDialog($form)
}

# ---------------------------------------------------------------------------
# Right-click menu for the bar itself
# ---------------------------------------------------------------------------
$barMenu = New-Object System.Windows.Forms.ContextMenuStrip
$barMenu.Font = New-Object System.Drawing.Font('Segoe UI', 10)
if ($darkRenderer) { $barMenu.Renderer = $darkRenderer }

$miShow = New-Object System.Windows.Forms.ToolStripMenuItem('Show favorites menu')
$miShow.ShortcutKeyDisplayString = 'Ctrl+Alt+Shift+M'
$miShow.ShowShortcutKeys = $true
$miShow.ToolTipText = 'Open the favorites menu from the keyboard'
$miShow.Add_Click({ $button.PerformClick() })

$miSearch = New-Object System.Windows.Forms.ToolStripMenuItem('Search files...')
$miSearch.ShortcutKeyDisplayString = 'Ctrl+Alt+Shift+F'
$miSearch.ShowShortcutKeys = $true
$miSearch.ToolTipText = 'Search Favorites or an entire local drive by filename'
$miSearch.Add_Click({ Show-QuickSearch })

$miOpen = New-Object System.Windows.Forms.ToolStripMenuItem('Open favorites folder')
$miOpen.ShortcutKeyDisplayString = 'Ctrl+Alt+Shift+O'
$miOpen.ShowShortcutKeys = $true
$miOpen.Add_Click({ Start-Process -FilePath 'explorer.exe' -ArgumentList ('"{0}"' -f $script:root) })

$miSetFolder = New-Object System.Windows.Forms.ToolStripMenuItem('Set favorites folder...')
$miSetFolder.ShortcutKeyDisplayString = 'Ctrl+Alt+Shift+P'
$miSetFolder.ShowShortcutKeys = $true
$miSetFolder.ToolTipText = 'Choose an existing folder to use directly; files are never copied or moved'
$miSetFolder.Add_Click({ Set-FavoritesFolder })

$miLock = New-Object System.Windows.Forms.ToolStripMenuItem('Lock position')
$miLock.ShortcutKeyDisplayString = 'Ctrl+Alt+Shift+L'
$miLock.ShowShortcutKeys = $true
$miLock.CheckOnClick = $true
$miLock.Checked = [bool]$script:settings.Locked
$miLock.Add_Click({
    param($sender, $e)
    $script:settings.Locked = $sender.Checked
    Save-Settings
})

$miReset = New-Object System.Windows.Forms.ToolStripMenuItem('Reset position')
$miReset.ShortcutKeyDisplayString = 'Ctrl+Alt+Shift+R'
$miReset.ShowShortcutKeys = $true
$miReset.Add_Click({
    $script:settings.Left = $null
    $script:settings.Top  = $null
    $script:settings.OffsetX = 15
    $script:settings.OffsetBottom = 0
    $script:settings.HomeDeviceName = ''
    $script:settings.HomeWidth = 0
    $script:settings.HomeHeight = 0
    $form.Location = Get-TaskbarAnchoredPosition
    Save-CurrentPosition
})

# Start with Windows: use one HKCU Run entry. It requires no admin rights and
# launches the current script path hidden at user sign-in.
$miStartup = New-Object System.Windows.Forms.ToolStripMenuItem('Start with Windows')
$miStartup.ShortcutKeyDisplayString = 'Ctrl+Alt+Shift+W'
$miStartup.ShowShortcutKeys = $true
$miStartup.CheckOnClick = $true
$existingStartup = Get-ItemProperty -Path $runKey -Name $runName -ErrorAction SilentlyContinue
$currentStartupCommand = Get-StartupCommand
$miStartup.Checked = [bool]$existingStartup

# Repair an existing QuickFavorites entry if it points to this script but uses
# the older conhost command line that can fail on some Windows 11 installations.
if ($existingStartup -and $existingStartup.$runName -and
    $existingStartup.$runName.IndexOf($scriptPath, [System.StringComparison]::OrdinalIgnoreCase) -ge 0 -and
    $existingStartup.$runName -ne $currentStartupCommand) {
    try { Set-ItemProperty -Path $runKey -Name $runName -Value $currentStartupCommand -ErrorAction Stop } catch { }
}

$miStartup.Add_Click({
    param($sender, $e)
    try {
        if ($sender.Checked) {
            New-Item -Path $runKey -Force -ErrorAction Stop | Out-Null
            Set-ItemProperty -Path $runKey -Name $runName -Value (Get-StartupCommand) -Type String -ErrorAction Stop
        } else {
            Remove-ItemProperty -Path $runKey -Name $runName -ErrorAction SilentlyContinue
        }
    } catch {
        $sender.Checked = -not $sender.Checked
        Show-Warning ("Could not update Windows startup settings:`n" + $_.Exception.Message)
    }
})

$miExit = New-Object System.Windows.Forms.ToolStripMenuItem('Exit')
$miExit.ShortcutKeyDisplayString = 'Ctrl+Alt+Shift+X'
$miExit.ShowShortcutKeys = $true
$miExit.Add_Click({ $form.Close() })

[void]$barMenu.Items.Add($miShow)
[void]$barMenu.Items.Add($miSearch)
[void]$barMenu.Items.Add($miOpen)
[void]$barMenu.Items.Add($miSetFolder)
[void]$barMenu.Items.Add($miLock)
[void]$barMenu.Items.Add($miReset)
[void]$barMenu.Items.Add($miStartup)
[void]$barMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
[void]$barMenu.Items.Add($miExit)
foreach ($i in $barMenu.Items) { $i.ForeColor = $menuFore }
$button.ContextMenuStrip = $barMenu
$button.AccessibleName = 'Open favorites menu'

# Global shortcuts registered with Windows.
# Ctrl+Alt+Shift is used instead of Ctrl+Alt because AltGr can map to Ctrl+Alt
# on international keyboard layouts.
$hotkeyActions = @{
    1 = { Show-QuickSearch }
    2 = { Start-Process -FilePath 'explorer.exe' -ArgumentList ('"{0}"' -f $script:root) }
    3 = { Set-FavoritesFolder }
    4 = { $miLock.PerformClick() }
    5 = { $miReset.PerformClick() }
    6 = { $miStartup.PerformClick() }
    7 = { $form.Close() }
    8 = { [void]$form.Activate(); $button.PerformClick() }
}
$script:registeredHotkeys = @()
$script:hotkeyActionBusy = $false
if ($script:hotkeyWindowAvailable -and ('QuickFav.Native' -as [type])) {
    try {
        $null = $form.Handle
        $mods = [uint32](0x0002 -bor 0x0001 -bor 0x0004) # MOD_CONTROL | MOD_ALT | MOD_SHIFT
        $keyDefs = @(
            @{ Id=1; Key=0x46; Label='Ctrl+Alt+Shift+F' },
            @{ Id=2; Key=0x4F; Label='Ctrl+Alt+Shift+O' },
            @{ Id=3; Key=0x50; Label='Ctrl+Alt+Shift+P' },
            @{ Id=4; Key=0x4C; Label='Ctrl+Alt+Shift+L' },
            @{ Id=5; Key=0x52; Label='Ctrl+Alt+Shift+R' },
            @{ Id=6; Key=0x57; Label='Ctrl+Alt+Shift+W' },
            @{ Id=7; Key=0x58; Label='Ctrl+Alt+Shift+X' },
            @{ Id=8; Key=0x4D; Label='Ctrl+Alt+Shift+M' }
        )
        foreach ($hk in $keyDefs) {
            if ([QuickFav.Native]::RegisterHotKey($form.Handle, [int]$hk.Id, $mods, [uint32]$hk.Key)) {
                $script:registeredHotkeys += [int]$hk.Id
            } else {
                Write-QFLog "Shortcut unavailable: $($hk.Label). It may already be in use." WARN
            }
        }
        if ($form -is [QuickFav.HotkeyForm]) {
            $form.Add_HotkeyPressed({
                param($id)
                if ($hotkeyActions.ContainsKey([int]$id)) {
                    try {
                        if ([int]$id -eq 1 -and $script:searchForm -and -not $script:searchForm.IsDisposed) {
                            if ($script:searchForm.WindowState -eq [System.Windows.Forms.FormWindowState]::Minimized) {
                                $script:searchForm.WindowState = [System.Windows.Forms.FormWindowState]::Normal
                            }
                            $script:searchForm.Activate()
                            return
                        }
                        if ($script:hotkeyActionBusy) { Write-QFLog "Ignored hotkey $id because a modal action is already running." INFO; return }
                        $active = [System.Windows.Forms.Form]::ActiveForm
                        if ($active -and $active -ne $form) { Write-QFLog "Ignored hotkey $id while another window is active." INFO; return }
                        $script:hotkeyActionBusy = $true
                        if ([int]$id -eq 7) {
                            $answer = [System.Windows.Forms.MessageBox]::Show($form, 'Exit QuickFavorites?', 'QuickFavorites',
                                [System.Windows.Forms.MessageBoxButtons]::YesNo,
                                [System.Windows.Forms.MessageBoxIcon]::Question)
                            if ($answer -ne [System.Windows.Forms.DialogResult]::Yes) { return }
                        }
                        & $hotkeyActions[[int]$id]
                    } catch { Write-QFLog "Shortcut action failed: $($_.Exception.Message)" ERROR }
                    finally { $script:hotkeyActionBusy = $false }
                }
            })
        }
        $form.Add_FormClosed({
            foreach ($id in $script:registeredHotkeys) {
                [void][QuickFav.Native]::UnregisterHotKey($form.Handle, [int]$id)
            }
        })
    } catch {
        Write-QFLog "Global shortcut setup failed; mouse controls remain available. $($_.Exception.Message)" WARN
        foreach ($id in $script:registeredHotkeys) {
            try { [void][QuickFav.Native]::UnregisterHotKey($form.Handle, [int]$id) } catch { }
        }
        $script:registeredHotkeys = @()
    }
} else {
    Write-QFLog 'Global shortcuts are disabled because the native hotkey helper could not be loaded.' WARN
}
$hotkeyMenuMap = @(
    @{ Id=1; Text='Search files...' }, @{ Id=2; Text='Open favorites folder' },
    @{ Id=3; Text='Set favorites folder...' }, @{ Id=4; Text='Lock position' },
    @{ Id=5; Text='Reset position' }, @{ Id=6; Text='Start with Windows' },
    @{ Id=7; Text='Exit' }, @{ Id=8; Text='Show favorites menu' }
)
foreach ($entry in $hotkeyMenuMap) {
    $item = $barMenu.Items | Where-Object { $_.Text -eq $entry.Text } | Select-Object -First 1
    if ($item -and -not ($script:registeredHotkeys -contains [int]$entry.Id)) {
        $item.ShortcutKeyDisplayString = 'Unavailable'
        $item.ShowShortcutKeys = $true
        $item.ToolTipText = 'Global shortcut unavailable; use this menu item. See QuickFavorites.log.'
    }
}

# ---------------------------------------------------------------------------
# Initial position: anchor to the preferred (largest) display's taskbar/work area.
# This avoids stale absolute coordinates when Windows changes monitor origins.
# ---------------------------------------------------------------------------
$initialHomeScreen = Get-HomeScreen
if ($initialHomeScreen) {
    $wa = $initialHomeScreen.WorkingArea
    $form.Location = Get-VisiblePosition ($wa.Left + [int]$script:settings.OffsetX) ($wa.Bottom - $form.Height - [int]$script:settings.OffsetBottom) $initialHomeScreen
} elseif ($null -ne $script:settings.Left -and $null -ne $script:settings.Top -and
    (Test-PositionOnAnyScreen -X ([int]$script:settings.Left) -Y ([int]$script:settings.Top))) {
    $savedScreen = [System.Windows.Forms.Screen]::AllScreens |
        Where-Object { Test-PositionOnScreen -X ([int]$script:settings.Left) -Y ([int]$script:settings.Top) -Screen $_ } |
        Select-Object -First 1
    $form.Location = Get-VisiblePosition ([int]$script:settings.Left) ([int]$script:settings.Top) $savedScreen
} else {
    $form.Location = Get-TaskbarAnchoredPosition
}
if (-not $script:settings.HomeDeviceName) { Save-CurrentPosition }
$script:lastDisplaySignature = Get-DisplaySignature

# Housekeeping every 1.5 s. This also acts as a recovery path after lock/unlock,
# sleep/resume, docking, display reconnects, and resolution/scaling changes.
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 1500
$timer.Add_Tick({
    if ($script:dragging) { return }
    try {
        $signature = Get-DisplaySignature

        # The home monitor is user-selected by the last drag. If it reconnects,
        # restore the saved relative position without changing the saved home data.
        $homeScreen = Get-HomeScreen
        $currentScreen = [System.Windows.Forms.Screen]::FromRectangle(
            (New-Object System.Drawing.Rectangle($form.Left, $form.Top, $form.Width, $form.Height)))
        $homePositionInvalid = $false
        if ($homeScreen) {
            $homePositionInvalid = -not (Test-PositionOnScreen -X $form.Left -Y $form.Top -Screen $homeScreen)
        }
        if ($homeScreen -and ($null -eq $currentScreen -or
            $currentScreen.DeviceName -ne $homeScreen.DeviceName -or $homePositionInvalid)) {
            $wa = $homeScreen.WorkingArea
            $homeX = $wa.Left + [int]$script:settings.OffsetX
            $homeY = $wa.Bottom - $form.Height - [int]$script:settings.OffsetBottom
            $form.Location = Get-VisiblePosition $homeX $homeY $homeScreen
            Write-QFLog "Restored launcher to home display $($homeScreen.DeviceName)." INFO
        } elseif (-not (Test-PositionOnAnyScreen -X $form.Left -Y $form.Top)) {
            # Home monitor is absent: use a temporary fallback, but do not persist it.
            $form.Location = Get-TaskbarAnchoredPosition
            Write-QFLog 'Home display is unavailable; using a temporary visible display.' INFO
        }
        $script:lastDisplaySignature = $signature

        $h = $form.Handle
        $state = [QuickFav.Native]::FullScreenState()
        $fullScreen = ($state -eq 2 -or $state -eq 3 -or $state -eq 4)
        $shown = [QuickFav.Native]::IsShown($h)
        if ($fullScreen) {
            if ($shown) { [QuickFav.Native]::SetShown($h, $false) }
            return
        }
        if (-not $shown) { [QuickFav.Native]::SetShown($h, $true) }
        [QuickFav.Native]::EnsureTopMost($h)
    } catch { Write-QFLog "Housekeeping tick failed: $($_.Exception.Message)" WARN -Once }
})
$timer.Start()

# ---------------------------------------------------------------------------
# Run + clean up
# ---------------------------------------------------------------------------
try {
    [System.Windows.Forms.Application]::Run($form)
}
finally {
    $timer.Stop(); $timer.Dispose()
    foreach ($bmp in $script:iconCache.Values) { if ($bmp) { $bmp.Dispose() } }
    $menu.Dispose(); $barMenu.Dispose(); $form.Dispose()
    $mutex.ReleaseMutex(); $mutex.Dispose()
}