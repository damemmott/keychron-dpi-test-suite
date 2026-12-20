<#
    Macro and profile cases. No mouse needed: they drive the UI and read the
    profile store back, so they run on CI like the Lifecycle cases do.

    The one case that writes to the user's profiles.json keeps a copy and the
    teardown puts it back, so a run never leaves macros behind.
#>

$script:JsonPath = Join-Path $env:APPDATA 'KeychronDpi\profiles.json'
$script:JsonBackup = $null

function Backup-ProfileStore
{
    if ($script:JsonBackup -ne $null) { return }
    if (-not (Test-Path $script:JsonPath)) { return }
    $script:JsonBackup = $script:JsonPath + '.suite-backup'
    Copy-Item $script:JsonPath $script:JsonBackup -Force
}

Register-Teardown {
    if ($script:JsonBackup -ne $null -and (Test-Path $script:JsonBackup))
    {
        Copy-Item $script:JsonBackup $script:JsonPath -Force
        Remove-Item $script:JsonBackup -Force
        $script:JsonBackup = $null
    }
}

function Get-MacroState
{
    # Returns the active profile's macro count and total step count, or $null
    # when there is no store to read.
    if (-not (Test-Path $script:JsonPath)) { return $null }
    $data = Get-Content $script:JsonPath -Raw | ConvertFrom-Json
    if ($null -eq $data -or $null -eq $data.Profiles) { return $null }
    $active = $data.Profiles[[int]$data.Active]
    if ($null -eq $active) { return $null }
    $steps = 0
    if ($active.Macros) { foreach ($m in $active.Macros) { if ($m.Steps) { $steps += $m.Steps.Count } } }
    $count = 0
    if ($active.Macros) { $count = @($active.Macros).Count }
    return @{ Macros = $count; Steps = $steps }
}

function Open-MacroTab
{
    param([IntPtr]$Handle)
    Assert-True (Send-Click $Handle 315 325) 'could not click the Macros tab'
    Start-Sleep -Milliseconds 600
}

Register-Test -Name 'macro tab switches pages' -Tag Lifecycle -Why `
    'The tab strip is the new front door; a switch that leaves stale controls behind is a layout bug.' -Body {

    $h = Get-AppWindow
    Assert-True ($h -ne [IntPtr]::Zero) 'window not found'

    Open-MacroTab $h
    $text = Get-UiaText $h
    Assert-Match $text 'Profile' 'the macro page did not appear (no Profile row)'
    Assert-Match $text 'Assign to' 'the assignment row is missing'

    Assert-True (Send-Click $h 105 325) 'could not click the DPI tab'
    Start-Sleep -Milliseconds 600
    $text = Get-UiaText $h
    Assert-Match $text 'Start with Windows' 'the DPI page did not come back'
    Assert-NotMatch $text 'Assign to' 'the macro page is still visible on the DPI tab'
}

Register-Test -Name 'profile bar shows the active profile' -Tag Lifecycle -Why `
    'A dropdown that shows nothing tells the user nothing; it must expose its value.' -Body {

    $h = Get-AppWindow
    Open-MacroTab $h

    # The profile picker sits at client (68,44) - a custom control, so read it
    # back through UI Automation rather than pixels.
    $picker = Find-UiaAt $h 100 55
    Assert-True ($null -ne $picker) 'the profile picker was not found'
    $name = $picker.Current.Name
    Assert-True (-not [string]::IsNullOrEmpty($name)) 'the profile picker exposes no value'
}

Register-Test -Name 'recorded macro survives a restart' -Tag Lifecycle -Why `
    'Macros only exist if they are written to disk; a restart is the only honest check.' -Body {

    $h = Get-AppWindow
    Backup-ProfileStore

    $before = Get-MacroState
    if ($null -eq $before) { Skip-Test 'no profile store to compare against' }

    Open-MacroTab $h

    # New macro, one recorded take: keys go through a hook that swallows them,
    # so nothing leaks into whatever has focus on a CI runner.
    Assert-True (Send-Click $h 51 229) 'could not click New'
    Start-Sleep -Milliseconds 500
    Assert-True (Send-Click $h 353 225) 'could not add a delay step'
    Start-Sleep -Milliseconds 400
    Assert-True (Send-Click $h 201 225) 'could not start recording'
    Start-Sleep -Milliseconds 400
    Send-Text 'hi'
    Send-Key 0x1B          # Esc stops the recording and is not recorded
    Start-Sleep -Milliseconds 800

    $withMacro = Get-MacroState
    Assert-Equal ($before.Macros + 1) $withMacro.Macros 'the new macro was not stored'
    # one delay step + H down/up + I down/up
    Assert-True ($withMacro.Steps -ge ($before.Steps + 5)) 'the recording produced too few steps'

    # Restart and read it back from disk.
    Stop-TestApp
    Start-TestApp | Out-Null
    $h2 = Get-AppWindow
    Assert-True ($h2 -ne [IntPtr]::Zero) 'the window did not come back after a restart'
    Open-MacroTab $h2

    $afterRestart = Get-MacroState
    Assert-Equal $withMacro.Macros $afterRestart.Macros 'the macro did not survive the restart'
    Assert-Equal $withMacro.Steps $afterRestart.Steps 'the steps did not survive the restart'

    # Put the store back the way we found it: select the macro and delete it.
    Assert-True (Send-Click $h2 86 104) 'could not select the macro'
    Start-Sleep -Milliseconds 500
    Assert-True (Send-Click $h2 120 229) 'could not click Delete'
    Start-Sleep -Milliseconds 600

    $cleaned = Get-MacroState
    Assert-Equal $before.Macros $cleaned.Macros 'the macro could not be deleted again'
}
