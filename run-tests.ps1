<#
.SYNOPSIS
    Sanity test runner for the Keychron DPI tray app.

.DESCRIPTION
    Dot-sources every case under tests\, runs the ones selected by -Tag, writes
    a JUnit XML report plus window screenshots into artifacts\, prints a summary
    and exits non-zero when anything failed.

    Exit codes:  0 = every selected case passed (skips are fine)
                 1 = at least one case failed, or a teardown failed
                 2 = usage error (bad app directory, no cases selected)

.EXAMPLE
    .\run-tests.ps1
    .\run-tests.ps1 -Tag Static,Lifecycle
    .\run-tests.ps1 -AppDir C:\src\keychron-mouse-settings -Tag Device
#>
[CmdletBinding()]
param(
    # Folder that contains dist\, src\ and build.ps1. Defaults to a sibling
    # clone of the app (keychron-mouse-settings; the older folder names are
    # accepted too).
    [string]$AppDir = '',

    # Static | Lifecycle | Device | Interaction. Empty = everything.
    [string[]]$Tag = @(),

    [string]$OutDir = '',

    # Pretend no mouse is attached - used to prove the hardware cases skip
    # cleanly (this is what happens on the CI runner).
    [switch]$AssumeNoDevice
)

$ErrorActionPreference = 'Stop'
$suiteRoot = $PSScriptRoot

if (-not $AppDir) {
    # Default: a sibling clone. Accept the older names as well.
    $parent = Split-Path $suiteRoot -Parent
    foreach ($candidate in @('keychron-mouse-settings', 'keychron-dpi', 'KeychronDpi')) {
        $probe = Join-Path $parent $candidate
        if (Test-Path (Join-Path $probe 'dist')) { $AppDir = $probe; break }
    }
    if (-not $AppDir) { $AppDir = Join-Path $parent 'keychron-mouse-settings' }
}
if (-not $OutDir) { $OutDir = Join-Path $suiteRoot 'artifacts' }

$AppDir = (Resolve-Path $AppDir -ErrorAction SilentlyContinue)
if (-not $AppDir) {
    Write-Host "ERROR: app directory not found. Clone the app next to this suite:" -ForegroundColor Red
    Write-Host "  git clone https://github.com/damemmott/keychron-mouse-settings.git" -ForegroundColor Yellow
    Write-Host "  .\run-tests.ps1 -AppDir <path-to-keychron-mouse-settings>" -ForegroundColor Yellow
    exit 2
}
$AppDir = "$AppDir"

if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Force -Path $OutDir | Out-Null }

# --------------------------------------------------------------- load cases

. (Join-Path $suiteRoot 'tests\TestLib.ps1')
Set-AppLocation -Directory $AppDir -ArtifactDirectory $OutDir -NoDevice ([bool]$AssumeNoDevice)

Get-ChildItem (Join-Path $suiteRoot 'tests') -Filter '*.ps1' |
    Where-Object { $_.Name -ne 'TestLib.ps1' } |
    Sort-Object Name |
    ForEach-Object { . $_.FullName }

$selected = @($script:Tests)
if ($Tag.Count -gt 0) {
    # -File passes "-Tag Static,Lifecycle" through as one string, so split.
    $wanted = @($Tag | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $selected = @($script:Tests | Where-Object { $wanted -contains $_.Tag })
}

if ($selected.Count -eq 0) {
    Write-Host "ERROR: no cases match -Tag $($Tag -join ',')" -ForegroundColor Red
    Write-Host "       known tags: Static, Lifecycle, Device, Interaction" -ForegroundColor Yellow
    exit 2
}

# ------------------------------------------------------------ run the suite

$needsApp = @($selected | Where-Object { $_.Tag -ne 'Static' }).Count -gt 0
$needsDevice = @($selected | Where-Object { $_.Tag -in @('Device', 'Interaction') }).Count -gt 0

Write-Host ''
Write-Host 'Keychron DPI - sanity suite' -ForegroundColor Cyan
Write-Host ('  app      : {0}' -f $AppDir)
Write-Host ('  cases    : {0} ({1})' -f $selected.Count, (($selected | Group-Object Tag | ForEach-Object { "$($_.Name)=$($_.Count)" }) -join ', '))
if ($needsApp) {
    Write-Host '  launching the app ...'
    Stop-TestApp
    Start-TestApp | Out-Null
    $script:AppWindow = Get-AppWindow
    if ($script:AppWindow -eq [IntPtr]::Zero) {
        Write-Host '  WARNING: the app started but never showed a window.' -ForegroundColor Yellow
    } else {
        Write-Host ('  window   : 0x{0:x}' -f $script:AppWindow.ToInt64())
    }
}
if ($needsDevice) {
    $dev = Get-DeviceState
    if ($null -eq $dev) {
        Write-Host '  device   : not attached - hardware cases will be skipped' -ForegroundColor Yellow
    } else {
        Write-Host ('  device   : {0} @ {1} DPI, battery {2}%' -f $dev.Model, $dev.Dpi, $dev.Battery)
    }
}
Write-Host ''

$results = New-Object System.Collections.ArrayList
$sw = [System.Diagnostics.Stopwatch]::StartNew()

$devicePresent = $false
if ($needsDevice) { $devicePresent = ($null -ne (Get-DeviceState)) }

foreach ($case in $selected) {
    $status = 'passed'
    $reason = ''
    $ms = 0

    if ($case.Tag -in @('Device', 'Interaction') -and -not $devicePresent) {
        $status = 'skipped'
        $reason = 'no Keychron device attached'
    } else {
        $t = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            & $case.Body
        } catch [TestSkipped] {
            $status = 'skipped'
            $reason = $_.Exception.Message
        } catch {
            $status = 'failed'
            $reason = $_.Exception.Message
        }
        $t.Stop()
        $ms = [int]$t.ElapsedMilliseconds
    }

    $color = 'Green'
    $label = 'PASS'
    if ($status -eq 'failed') { $color = 'Red'; $label = 'FAIL' }
    if ($status -eq 'skipped') { $color = 'DarkYellow'; $label = 'SKIP' }

    Write-Host ('  {0,-4} [{1,-11}] {2}' -f $label, $case.Tag, $case.Name) -ForegroundColor $color
    if ($reason) { Write-Host ('         {0}' -f $reason) -ForegroundColor DarkGray }

    [void]$results.Add([pscustomobject]@{
        Name = $case.Name; Tag = $case.Tag; Why = $case.Why
        Status = $status; Reason = $reason; Seconds = [math]::Round($ms / 1000, 3)
    })
}

# ---------------------------------------------------------------- teardown

$teardownFailed = $false
for ($i = $script:Teardowns.Count - 1; $i -ge 0; $i--) {
    try { & $script:Teardowns[$i] }
    catch {
        $teardownFailed = $true
        Write-Host ('  TEARDOWN FAILED: {0}' -f $_.Exception.Message) -ForegroundColor Red
    }
}
Stop-TestApp

$sw.Stop()

# --------------------------------------------------------------- reporting

$passed  = @($results | Where-Object Status -eq 'passed').Count
$failed  = @($results | Where-Object Status -eq 'failed').Count
$skipped = @($results | Where-Object Status -eq 'skipped').Count

Write-Host ''
Write-Host ('-' * 66)
Write-Host ('  {0} passed, {1} failed, {2} skipped   in {3:n1}s' -f `
    $passed, $failed, $skipped, $sw.Elapsed.TotalSeconds) -ForegroundColor $(if ($failed -eq 0) { 'Green' } else { 'Red' })
Write-Host ('  report: {0}' -f (Join-Path $OutDir 'junit.xml'))
if ($needsApp) { Write-Host ('  shots : {0}\*.png' -f $OutDir) }
Write-Host ''

# ------------------------------------------------------------- JUnit output

function Write-JUnitReport
{
    param([array]$Rows, [string]$Path)

    $settings = New-Object System.Xml.XmlWriterSettings
    $settings.Indent = $true
    $settings.OmitXmlDeclaration = $false
    $w = [System.Xml.XmlWriter]::Create($Path, $settings)
    $w.WriteStartDocument()
    $w.WriteStartElement('testsuites')
    $w.WriteAttributeString('name', 'keychron-mouse-settings sanity')

    foreach ($group in ($Rows | Group-Object Tag)) {
        $gFail = @($group.Group | Where-Object Status -eq 'failed').Count
        $gSkip = @($group.Group | Where-Object Status -eq 'skipped').Count
        $gTime = ($group.Group | Measure-Object -Property Seconds -Sum).Sum

        $w.WriteStartElement('testsuite')
        $w.WriteAttributeString('name', "keychron-mouse-settings.$($group.Name)")
        $w.WriteAttributeString('tests', "$($group.Count)")
        $w.WriteAttributeString('failures', "$gFail")
        $w.WriteAttributeString('skipped', "$gSkip")
        $w.WriteAttributeString('time', "$([math]::Round($gTime, 3))")

        foreach ($row in $group.Group) {
            $w.WriteStartElement('testcase')
            $w.WriteAttributeString('name', $row.Name)
            $w.WriteAttributeString('classname', "keychron-mouse-settings.$($row.Tag)")
            $w.WriteAttributeString('time', "$($row.Seconds)")

            if ($row.Status -eq 'failed') {
                $w.WriteStartElement('failure')
                $w.WriteAttributeString('message', $row.Reason)
                $w.WriteString($row.Why)
                $w.WriteEndElement()
            } elseif ($row.Status -eq 'skipped') {
                $w.WriteStartElement('skipped')
                $w.WriteAttributeString('message', $row.Reason)
                $w.WriteEndElement()
            }
            $w.WriteEndElement()
        }
        $w.WriteEndElement()
    }

    $w.WriteEndElement()
    $w.WriteEndDocument()
    $w.Close()
}

try { Write-JUnitReport -Rows $results -Path (Join-Path $OutDir 'junit.xml') } catch {
    Write-Host ('  could not write the JUnit report: {0}' -f $_.Exception.Message) -ForegroundColor Yellow
}

if ($failed -gt 0 -or $teardownFailed) { exit 1 }
exit 0
