<#
    Shared plumbing for the Keychron DPI sanity suite.

    Everything here is dependency-free: PowerShell 5.1 + the Win32/UI Automation
    APIs that ship with Windows. No Pester, no NuGet, nothing to install.
#>

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes

Add-Type -ReferencedAssemblies 'System.dll' -TypeDefinition @"
using System;
using System.Text;
using System.Runtime.InteropServices;

/// <summary>Thrown by Skip-Test to mark a case as not applicable.</summary>
public class TestSkipped : Exception
{
    public TestSkipped(string message) : base(message) { }
}

public struct TPoint { public int X; public int Y; }
public struct TRect  { public int Left, Top, Right, Bottom; }

public static class Win
{
    public delegate bool EnumProc(IntPtr h, IntPtr l);

    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out TRect r);
    [DllImport("user32.dll")] public static extern IntPtr WindowFromPoint(TPoint p);
    [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr h, uint flags);
    [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref TPoint p);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern bool GetCursorPos(out TPoint p);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, UIntPtr e);
    [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint f, UIntPtr e);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint msg, IntPtr w, IntPtr l, uint flags, uint timeout, out IntPtr result);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint f);
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);

    /// <summary>Finds a top-level window of a process by exact title.</summary>
    public static IntPtr Find(uint pid, string title)
    {
        IntPtr found = IntPtr.Zero;
        EnumWindows(delegate(IntPtr h, IntPtr l)
        {
            uint p; GetWindowThreadProcessId(h, out p);
            if (p != pid) return true;
            StringBuilder t = new StringBuilder(256); GetWindowText(h, t, 256);
            if (t.ToString() == title) { found = h; return false; }
            return true;
        }, IntPtr.Zero);
        return found;
    }

    /// <summary>Finds any top-level window by exact title - for modal dialogs,
    /// which are their own windows and need the keyboard pointed at them.</summary>
    public static IntPtr FindAny(string title)
    {
        IntPtr found = IntPtr.Zero;
        EnumWindows(delegate(IntPtr h, IntPtr l)
        {
            StringBuilder t = new StringBuilder(256); GetWindowText(h, t, 256);
            if (t.ToString() == title) { found = h; return false; }
            return true;
        }, IntPtr.Zero);
        return found;
    }

    /// <summary>Lists the visible top-level windows of a process as
    /// "class|title" - kept for test diagnostics.</summary>
    public static string ListWindows(uint pid)
    {
        StringBuilder all = new StringBuilder();
        EnumWindows(delegate(IntPtr h, IntPtr l)
        {
            uint p; GetWindowThreadProcessId(h, out p);
            if (p != pid) return true;
            if (!IsWindowVisible(h)) return true;
            StringBuilder c = new StringBuilder(256); GetClassName(h, c, 256);
            StringBuilder t = new StringBuilder(256); GetWindowText(h, t, 256);
            all.Append(c.ToString()).Append('|').Append(t.ToString()).Append(';');
            return true;
        }, IntPtr.Zero);
        return all.ToString();
    }

    /// <summary>Finds the open dropdown window of a process: a visible, empty
    /// titled WinForms window that is not the main window. WinForms numbers
    /// the class per style ("WindowsForms10.Window.20808...") and the number
    /// is not stable across systems, so only the prefix is matched.</summary>
    public static IntPtr FindDropDown(uint pid, IntPtr main)
    {
        IntPtr found = IntPtr.Zero;
        EnumWindows(delegate(IntPtr h, IntPtr l)
        {
            uint p; GetWindowThreadProcessId(h, out p);
            if (p != pid) return true;
            if (!IsWindowVisible(h)) return true;
            if (h == main) return true;
            StringBuilder c = new StringBuilder(256); GetClassName(h, c, 256);
            if (!c.ToString().StartsWith("WindowsForms10.Window")) return true;
            StringBuilder t = new StringBuilder(256); GetWindowText(h, t, 256);
            if (t.Length != 0) return true;
            found = h;
            return false;
        }, IntPtr.Zero);
        return found;
    }

    /// <summary>Top-level windows of a process that look like error dialogs.</summary>
    public static string[] Dialogs(uint pid)
    {
        System.Collections.Generic.List<string> rows = new System.Collections.Generic.List<string>();
        EnumWindows(delegate(IntPtr h, IntPtr l)
        {
            uint p; GetWindowThreadProcessId(h, out p);
            if (p != pid || !IsWindowVisible(h)) return true;
            StringBuilder c = new StringBuilder(256); GetClassName(h, c, 256);
            if (c.ToString() == "#32770")
            {
                StringBuilder t = new StringBuilder(256); GetWindowText(h, t, 256);
                rows.Add(t.ToString());
            }
            return true;
        }, IntPtr.Zero);
        return rows.ToArray();
    }

    /// <summary>WM_NULL ping; returns false when the target stopped responding.</summary>
    public static bool Responds(IntPtr h)
    {
        IntPtr r;
        return SendMessageTimeout(h, 0x0000, IntPtr.Zero, IntPtr.Zero, 0x0002, 1500, out r) != IntPtr.Zero;
    }
}
"@

[Win]::SetProcessDPIAware() | Out-Null

# ------------------------------------------------------------------ registry

$script:AppRoot   = $null
$script:ExePath   = $null
$script:DiagPath  = $null
$script:DeviceAbsent = $false
$script:Artifacts = $null
$script:AppProcess = $null

function Set-AppLocation
{
    param([string]$Directory, [string]$ArtifactDirectory, [bool]$NoDevice)

    # Note: deliberately not called "AppDir"/"AssumeNoDevice" - the runner owns
    # parameters with those names and dot-sourcing shares one script scope.
    $script:AppRoot = $Directory
    $script:ExePath = Join-Path $Directory 'dist\KeychronDpi.exe'
    $script:DiagPath = Join-Path $Directory 'dist\kbd-diag.exe'
    $script:Artifacts = $ArtifactDirectory
    $script:DeviceAbsent = $NoDevice
}

# ---------------------------------------------------------------- assertions

$script:Tests = New-Object System.Collections.ArrayList
$script:Teardowns = New-Object System.Collections.ArrayList

<#
    Registers a sanity case.

    Name  - short imperative title, used in the console and in the JUnit report
    Tag   - Static | Lifecycle | Device | Interaction (Device/Interaction need
            the mouse plugged in and are skipped automatically when it is not)
    Why   - one line explaining what regression this case protects against
    Body  - the script block; throw (or call Assert-*) to fail, Skip-Test to skip
#>
function Register-Test
{
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$Tag,
        [Parameter(Mandatory = $true)][string]$Why,
        [Parameter(Mandatory = $true)][scriptblock]$Body
    )
    [void]$script:Tests.Add([pscustomobject]@{
        Name = $Name; Tag = $Tag; Why = $Why; Body = $Body
    })
}

<#
    Runs after every case, even when cases fail, so the suite always leaves the
    machine the way it found it (device DPI, Run key, running processes).
#>
function Register-Teardown
{
    param([Parameter(Mandatory = $true)][scriptblock]$Body)
    [void]$script:Teardowns.Add($Body)
}

function Assert-True
{
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw "Assertion failed: $Message" }
}

function Assert-Equal
{
    param($Expected, $Actual, [string]$Message)
    if ("$Expected" -ne "$Actual")
    {
        throw "Assertion failed: $Message (expected '$Expected', got '$Actual')"
    }
}

function Assert-NotEqual
{
    param($Unexpected, $Actual, [string]$Message)
    if ("$Unexpected" -eq "$Actual")
    {
        throw "Assertion failed: $Message (did not expect '$Unexpected')"
    }
}

function Assert-Match
{
    param([string]$Value, [string]$Pattern, [string]$Message)
    if ($Value -notmatch $Pattern)
    {
        throw "Assertion failed: $Message (value '$Value' does not match '$Pattern')"
    }
}

function Assert-NotMatch
{
    param([string]$Value, [string]$Pattern, [string]$Message)
    if ($Value -match $Pattern)
    {
        throw "Assertion failed: $Message (value '$Value' unexpectedly matches '$Pattern')"
    }
}

function Skip-Test
{
    param([string]$Reason)
    throw (New-Object TestSkipped $Reason)
}

# ------------------------------------------------- environment capabilities

$script:InputOk = $null

<#
    Some sessions (hosted CI runners, locked desktops) accept window queries
    but silently drop synthetic input. Cases that click need to know the
    difference, otherwise an environment limitation looks like an app bug.
#>
function Test-InputInjection
{
    if ($null -ne $script:InputOk) { return $script:InputOk }

    # One retry: a single dropped click would otherwise silently skip every
    # input-dependent case for the rest of the run.
    for ($attempt = 1; $attempt -le 2; $attempt++)
    {
        if (Invoke-InputProbe) { $script:InputOk = $true; break }
        if ($attempt -lt 2)
        {
            if ($env:KEYCHRON_TEST_DEBUG) { Write-Host '   probe: attempt failed, retrying' }
            Start-Sleep -Milliseconds 700
        }
    }
    if ($null -eq $script:InputOk) { $script:InputOk = $false }
    return $script:InputOk
}

function Invoke-InputProbe
{
    try
    {
        # 1. can the cursor be moved at all?
        $origin = New-Object TPoint
        [Win]::GetCursorPos([ref]$origin) | Out-Null
        [Win]::SetCursorPos(140, 140) | Out-Null
        Start-Sleep -Milliseconds 150
        $here = New-Object TPoint
        [Win]::GetCursorPos([ref]$here) | Out-Null
        if ($env:KEYCHRON_TEST_DEBUG) { Write-Host ("   probe: cursor target=140,140 got={0},{1}" -f $here.X, $here.Y) }
        if ($here.X -ne 140 -or $here.Y -ne 140)
        {
            [Win]::SetCursorPos($origin.X, $origin.Y) | Out-Null
            return $false
        }

        # 2. does a click actually reach a control?
        $form = New-Object System.Windows.Forms.Form
        $form.StartPosition = 'Manual'
        $form.FormBorderStyle = 'None'
        $form.Bounds = New-Object System.Drawing.Rectangle 40, 40, 220, 100
        $form.TopMost = $true
        $form.Text = 'input-probe'

        $script:ProbeHit = $false
        $button = New-Object System.Windows.Forms.Button
        $button.Bounds = New-Object System.Drawing.Rectangle 20, 20, 160, 44
        $button.Add_Click({ $script:ProbeHit = $true })
        [void]$form.Controls.Add($button)

        $form.Show()
        [System.Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 350

        $center = $button.PointToScreen((New-Object System.Drawing.Point 80, 22))
        [Win]::SetCursorPos($center.X, $center.Y) | Out-Null
        Start-Sleep -Milliseconds 200
        [Win]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
        Start-Sleep -Milliseconds 70
        [Win]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)

        # PowerShell has no message loop of its own, so pump until the click is
        # delivered (or we time out) - otherwise the probe always reports false.
        $deadline = (Get-Date).AddMilliseconds(900)
        while ((Get-Date) -lt $deadline -and -not $script:ProbeHit)
        {
            [System.Windows.Forms.Application]::DoEvents()
            Start-Sleep -Milliseconds 25
        }

        $hit = [bool]$script:ProbeHit
        if ($env:KEYCHRON_TEST_DEBUG) { Write-Host ("   probe: click delivered={0}" -f $hit) }

        $form.Close()
        $form.Dispose()
        [Win]::SetCursorPos($origin.X, $origin.Y) | Out-Null
        return $hit
    }
    catch
    {
        if ($env:KEYCHRON_TEST_DEBUG) { Write-Host ("   probe: exception {0}" -f $_.Exception.Message) }
        return $false
    }
}

function Assert-InputUsable
{
    param([string]$What)
    if (-not (Test-InputInjection))
    {
        Skip-Test "$What needs synthetic mouse input, which this session does not deliver"
    }
}

# ------------------------------------------------------------ app lifecycle

function Stop-TestApp
{
    Get-Process KeychronDpi -ErrorAction SilentlyContinue | ForEach-Object { $_.Kill() }
    Start-Sleep -Milliseconds 700
}

function Start-TestApp
{
    param([switch]$Hidden)

    Stop-TestApp
    if ($Hidden) {
        $script:AppProcess = Start-Process -FilePath $script:ExePath -ArgumentList '--tray' -PassThru
    } else {
        $script:AppProcess = Start-Process -FilePath $script:ExePath -PassThru
    }
    Start-Sleep -Seconds 3
    $script:AppProcess.Refresh()
    return $script:AppProcess
}

function Get-AppWindow
{
    param([int]$TimeoutSeconds = 8)

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    do
    {
        $proc = Get-Process KeychronDpi -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($proc)
        {
            $h = [Win]::Find([uint32]$proc.Id, 'Keychron DPI')
            if ($h -ne [IntPtr]::Zero)
            {
                # Nothing else may sit on top of the controls we are about to
                # click, otherwise the hit-test guard refuses the click (and
                # rightly so). The app is killed when the run ends.
                [Win]::SetWindowPos($h, [IntPtr](-1), 0, 0, 0, 0, 0x0001 -bor 0x0002) | Out-Null
                return $h
            }
        }
        Start-Sleep -Milliseconds 250
    } while ((Get-Date) -lt $deadline)

    return [IntPtr]::Zero
}

function Get-WindowBox
{
    param([IntPtr]$Handle)
    $r = New-Object TRect
    [Win]::GetWindowRect($Handle, [ref]$r) | Out-Null
    return $r
}

# ----------------------------------------------------------------- UI input

function Send-CloseToTray
{
    param([IntPtr]$Handle)
    # WM_SYSCOMMAND / SC_CLOSE: exactly what the title bar X sends.
    [Win]::PostMessage($Handle, 0x0112, [IntPtr]0xF060, [IntPtr]::Zero) | Out-Null
}

function Send-Click
{
    param([IntPtr]$Handle, [int]$X, [int]$Y, [switch]$Right)

    # Give the target focus first: the very first click on an inactive window
    # can be spent on activation (especially right after another window was
    # closed), which would make a real control miss the click entirely.
    [void][Win]::SetForegroundWindow($Handle)
    Start-Sleep -Milliseconds 250

    $pt = New-Object TPoint
    $pt.X = $X; $pt.Y = $Y
    [Win]::ClientToScreen($Handle, [ref]$pt) | Out-Null

    # Never click blindly: make sure the app really owns that point.
    $root = [Win]::GetAncestor([Win]::WindowFromPoint($pt), 2)
    if ($root -ne $Handle) { return $false }

    [Win]::SetCursorPos($pt.X, $pt.Y) | Out-Null
    Start-Sleep -Milliseconds 150
    $down = 0x0002; $up = 0x0004
    if ($Right) { $down = 0x0008; $up = 0x0010 }
    [Win]::mouse_event($down, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 70
    [Win]::mouse_event($up, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 200
    return $true
}

function Send-Key
{
    param([byte]$Vk)
    [Win]::keybd_event($Vk, 0, 0, [UIntPtr]::Zero)
    [Win]::keybd_event($Vk, 0, 2, [UIntPtr]::Zero)
}

function Send-Text
{
    param([string]$Text)
    foreach ($ch in $Text.ToCharArray())
    {
        # Virtual keys for letters are the uppercase ASCII codes; sending the
        # lower-case code would inject an IME key instead of a letter.
        $code = [string]$ch
        if ($code -cmatch '^[a-z]$') { $code = $code.ToUpper() }
        Send-Key ([byte][char]$code)
        Start-Sleep -Milliseconds 55
    }
}

function Send-Drag
{
    param([IntPtr]$Handle, [int[]]$Path)
    # $Path is a flat list of client x,y points; the first is the press.
    $pt = New-Object TPoint
    $pt.X = $Path[0]; $pt.Y = $Path[1]
    [Win]::ClientToScreen($Handle, [ref]$pt) | Out-Null
    if ([Win]::GetAncestor([Win]::WindowFromPoint($pt), 2) -ne $Handle) { return $false }

    $i = 0
    while ($i -lt $Path.Count)
    {
        $pt = New-Object TPoint
        $pt.X = $Path[$i]; $pt.Y = $Path[$i + 1]
        [Win]::ClientToScreen($Handle, [ref]$pt) | Out-Null
        [Win]::SetCursorPos($pt.X, $pt.Y) | Out-Null
        if ($i -eq 0)
        {
            Start-Sleep -Milliseconds 150
            [Win]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
            Start-Sleep -Milliseconds 120
        }
        else
        {
            Start-Sleep -Milliseconds 50
        }
        $i += 2
    }
    [Win]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 200
    return $true
}

function Get-ScreenPixel
{
    # Samples one pixel of the live screen at a client coordinate - used to
    # check that a control really drew in the colour the theme promises.
    param([IntPtr]$Handle, [int]$X, [int]$Y)

    $pt = New-Object TPoint
    $pt.X = $X; $pt.Y = $Y
    [Win]::ClientToScreen($Handle, [ref]$pt) | Out-Null

    $bmp = New-Object System.Drawing.Bitmap 1, 1
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($pt.X, $pt.Y, 0, 0, $bmp.Size)
    $g.Dispose()
    $c = $bmp.GetPixel(0, 0)
    $bmp.Dispose()
    return $c
}

# ------------------------------------------------------- UI Automation access

function Get-UiaRoot
{
    param([IntPtr]$Handle)
    return [System.Windows.Automation.AutomationElement]::FromHandle($Handle)
}

<#
    WinForms child windows all come back as ControlType.Pane (their class names
    are WindowsForms10.EDIT.app..., which UIA does not map to a real control
    type), so lookups are done by window class instead.
#>
function Get-UiaElements
{
    param([IntPtr]$Handle)

    $root = Get-UiaRoot $Handle
    if ($null -eq $root) { return @() }
    return @($root.FindAll(
        [System.Windows.Automation.TreeScope]::Descendants,
        [System.Windows.Automation.Condition]::TrueCondition))
}

function Find-UiaElement
{
    param([IntPtr]$Handle, [string]$ClassPattern, [string]$NameContains = '')

    foreach ($el in (Get-UiaElements $Handle))
    {
        if ($el.Current.ClassName -notlike "*$ClassPattern*") { continue }
        if ($NameContains -ne '' -and $el.Current.Name -notlike "*$NameContains*") { continue }
        return $el
    }
    return $null
}

function Find-UiaEdit
{
    param([IntPtr]$Handle)
    return Find-UiaElement $Handle 'EDIT'
}

function Get-UiaValue
{
    param([System.Windows.Automation.AutomationElement]$Element)
    if ($null -eq $Element) { return $null }

    $pattern = $null
    if ($Element.TryGetCurrentPattern(
            [System.Windows.Automation.ValuePattern]::Pattern, [ref]$pattern))
    {
        $value = $pattern.Current.Value
        if ($null -ne $value -and $value -ne '') { return $value }
    }
    # For an edit control the accessible name is the text it holds.
    if ($Element.Current.Name) { return $Element.Current.Name }
    return $null
}

function Get-UiaText
{
    # Every named element inside the window, as one string - handy for
    # asserting that a label really says what the user should see.
    param([IntPtr]$Handle)

    $parts = @()
    foreach ($el in (Get-UiaElements $Handle))
    {
        if ($el.Current.Name) { $parts += $el.Current.Name }
    }
    return ($parts -join ' | ')
}

function Get-ClientOrigin
{
    param([IntPtr]$Handle)
    $p = New-Object TPoint
    $p.X = 0
    $p.Y = 0
    [Win]::ClientToScreen($Handle, [ref]$p) | Out-Null
    return $p
}

function Find-UiaAt
{
    # The UI element covering a client coordinate - the only reliable way to
    # talk to a custom-drawn control, which has no accessible name of its own.
    param([IntPtr]$Handle, [int]$X, [int]$Y)

    $origin = Get-ClientOrigin $Handle
    foreach ($el in (Get-UiaElements $Handle))
    {
        $b = $el.Current.BoundingRectangle
        if ($b.Width -le 0 -or $b.Height -le 0) { continue }
        $cx = [int]($b.X - $origin.X)
        $cy = [int]($b.Y - $origin.Y)
        if ($X -ge $cx -and $X -lt ($cx + [int]$b.Width) -and
            $Y -ge $cy -and $Y -lt ($cy + [int]$b.Height))
        {
            return $el
        }
    }
    return $null
}

function Select-DropdownEntry
{
    # Picks entry N of an open dropdown list by clicking where its window really
    # is. A WinForms dropdown is a top-level window of its own and exposes its
    # entries to neither UIA nor the caller, but its window rectangle is exactly
    # the list of entries, split evenly - so that rectangle is the truth. The
    # window can arrive late on a loaded runner, so it is waited for.
    param([uint32]$ProcessId, [IntPtr]$MainWindow, [int]$Index, [int]$Count, [int]$TimeoutMs = 3000)

    if ($Count -le 0) { return $false }
    $menu = [IntPtr]::Zero
    $deadline = (Get-Date).AddMilliseconds($TimeoutMs)
    do {
        $menu = [Win]::FindDropDown($ProcessId, $MainWindow)
        if ($menu -ne [IntPtr]::Zero) { break }
        Start-Sleep -Milliseconds 150
    } while ((Get-Date) -lt $deadline)

    if ($menu -eq [IntPtr]::Zero)
    {
        # Say what is on screen: on an unfamiliar runner the class names tell
        # whether the dropdown never opened or just looked different.
        Write-Host ("    (no dropdown window; visible: {0})" -f [Win]::ListWindows($ProcessId))
        return $false
    }

    $r = New-Object TRect
    [Win]::GetWindowRect($menu, [ref]$r) | Out-Null
    $slot = ($r.Bottom - $r.Top) / $Count
    $x = $r.Left + 20
    $y = [int]($r.Top + $slot * ($Index + 0.5))
    return Send-ClickScreen $x $y
}

function Send-ClickScreen
{
    # A click at a point on the screen - for popups that live outside any
    # window the helpers know how to address.
    param([double]$X, [double]$Y)

    [Win]::SetCursorPos([int]$X, [int]$Y) | Out-Null
    Start-Sleep -Milliseconds 150
    [Win]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 120
    [Win]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 150
    return $true
}

# ------------------------------------------------------------------ device

function Get-DeviceState
{
    # Reads kbd-diag.exe. Returns $null when no mouse is attached, which is
    # what makes the hardware cases skip instead of fail on machines (or CI
    # runners) that do not have the mouse plugged in.
    if ($script:DeviceAbsent) { return $null }
    if (-not (Test-Path $script:DiagPath)) { return $null }

    $line = (& $script:DiagPath 2>&1 | Out-String).Trim()
    if ($line -notmatch 'DPI \| range') { return $null }

    $state = @{}
    if ($line -match '(?<model>[^|]+?)\s*\|\s*(?<conn>[^|]+?)\s*\|\s*(?<dpi>\d+) DPI \| range (?<min>\d+)-(?<max>\d+) step (?<step>\d+) \| stage (?<stage>\d+)/(?<stages>\d+)')
    {
        $state.Model   = $Matches.model.Trim()
        $state.Conn    = $Matches.conn.Trim()
        $state.Dpi     = [int]$Matches.dpi
        $state.Min     = [int]$Matches.min
        $state.Max     = [int]$Matches.max
        $state.Step    = [int]$Matches.step
        $state.Stage   = [int]$Matches.stage
        $state.Stages  = [int]$Matches.stages
    }
    if ($line -match 'battery (?<batt>\d+)%') { $state.Battery = [int]$Matches.batt }
    else { $state.Battery = -1 }

    if (-not $state.ContainsKey('Dpi')) { return $null }
    return $state
}

function Get-DeviceDpi
{
    $state = Get-DeviceState
    if ($null -eq $state) { return -1 }
    return $state.Dpi
}

function Set-DeviceDpi
{
    param([int]$Dpi)
    & $script:DiagPath --set $Dpi | Out-Null
    Start-Sleep -Milliseconds 400
}

# ---------------------------------------------------------------- artifacts

function Save-WindowShot
{
    param([IntPtr]$Handle, [string]$Name)

    if (-not $script:Artifacts) { return $null }
    $box = Get-WindowBox $Handle
    $w = $box.Right - $box.Left
    $h = $box.Bottom - $box.Top
    if ($w -le 0 -or $h -le 0) { return $null }

    $bmp = New-Object System.Drawing.Bitmap $w, $h
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $dc = $g.GetHdc()
    $ok = [Win]::PrintWindow($Handle, $dc, 2)
    $g.ReleaseHdc($dc)
    if (-not $ok) { $g.Dispose(); $bmp.Dispose(); return $null }

    if (-not (Test-Path $script:Artifacts)) { New-Item -ItemType Directory -Force -Path $script:Artifacts | Out-Null }
    $out = Join-Path $script:Artifacts ("{0}.png" -f $Name)
    $bmp.Save($out, [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose()
    $bmp.Dispose()
    return $out
}
