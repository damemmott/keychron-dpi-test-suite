<#
    Lifecycle cases: the app must start, stay alive, hide to the tray and come
    back - the behaviour people actually notice day to day.
#>

Register-Test -Name 'app opens its main window' -Tag Lifecycle -Why `
    'A tray app that starts without showing anything looks broken to the user.' -Body {

    $h = Get-AppWindow
    Assert-True ($h -ne [IntPtr]::Zero) 'no window titled "Keychron DPI" appeared within 8 seconds'
    Assert-True ([Win]::IsWindowVisible($h)) 'the window exists but is not visible'

    $box = Get-WindowBox $h
    $w = $box.Right - $box.Left
    $ht = $box.Bottom - $box.Top
    Assert-True ($w -ge 400 -and $w -le 500) "unexpected window width: $w"
    Assert-True ($ht -ge 300 -and $ht -le 400) "unexpected window height: $ht"

    Save-WindowShot $h 'lifecycle-window' | Out-Null
}

Register-Test -Name 'window answers ping messages' -Tag Lifecycle -Why `
    'Detects a hung UI thread (a blocking HID read would freeze the whole window).' -Body {

    $h = Get-AppWindow
    Assert-True ($h -ne [IntPtr]::Zero) 'window not found'
    Assert-True ([Win]::Responds($h)) 'the window did not reply to WM_NULL - the UI thread is stuck'
}

Register-Test -Name 'no error dialogs are open' -Tag Lifecycle -Why `
    'An unhandled exception would pop a dialog; the app should never show one.' -Body {

    $proc = Get-Process KeychronDpi -ErrorAction SilentlyContinue | Select-Object -First 1
    Assert-True ($null -ne $proc) 'the app is not running'
    $dialogs = [Win]::Dialogs([uint32]$proc.Id)
    Assert-Equal 0 $dialogs.Count ("unexpected dialog(s): {0}" -f ($dialogs -join '; '))
}

Register-Test -Name 'start-with-windows toggle round-trips' -Tag Lifecycle -Why `
    'Writing (or worse, leaving behind) a Run entry is a classic tray-app bug.' -Body {

    Assert-InputUsable 'the start-with-windows toggle test'

    $run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
    $before = (Get-ItemProperty $run -ErrorAction SilentlyContinue).KeychronDpi

    $h = Get-AppWindow
    Assert-True (Send-Click $h 38 254) 'could not click the toggle - something else owned that pixel'

    Start-Sleep -Milliseconds 1000
    $afterOn = (Get-ItemProperty $run -ErrorAction SilentlyContinue).KeychronDpi
    if ("$before" -eq "$afterOn")
    {
        # Say what the app reports, what the switch looks like, and whether this
        # session can even touch the Run key - that separates "the event never
        # fired" from "the app's write did nothing".
        $ui = Get-UiaText $h
        $knob = 'unavailable'
        $track = 'unavailable'
        try
        {
            $knob = Get-ScreenPixel $h 26 254    # left end: light when OFF
            $track = Get-ScreenPixel $h 50 254   # right end: accent blue when ON
        }
        catch { }

        $runExists = Test-Path $run
        $sandbox = 'unknown'
        try
        {
            Set-ItemProperty -Path $run -Name 'KeychronDpiProbe' -Value 'x'
            $sandbox = ((Get-ItemProperty $run).KeychronDpiProbe -eq 'x')
            Remove-ItemProperty -Path $run -Name 'KeychronDpiProbe' -ErrorAction SilentlyContinue
        }
        catch { $sandbox = "error: $($_.Exception.Message)" }

        throw "Assertion failed: clicking the toggle did not change the Run entry. before='$before' after='$afterOn' runKeyExists=$runExists sandboxWrite=$sandbox. Window text: '$ui'. Toggle pixels: left=$knob right=$track"
    }
    # Whatever it started as, the entry is now in the other state - and the app
    # only ever writes one value, so anything else is a bug.
    Assert-True ("$afterOn" -eq '' -or "$afterOn" -match 'KeychronDpi\.exe') `
        "the Run entry is in a state the app never writes: '$afterOn'"

    Send-Click $h 38 254 | Out-Null
    Start-Sleep -Milliseconds 1000
    $afterOff = (Get-ItemProperty $run -ErrorAction SilentlyContinue).KeychronDpi
    Assert-Equal "$before" "$afterOff" 'the Run entry was not restored to its original state'
}

Register-Test -Name 'closing hides to tray instead of exiting' -Tag Lifecycle -Why `
    'The whole point of the app is that it stays resident and comes back on one click.' -Body {

    $h = Get-AppWindow
    Assert-True ($h -ne [IntPtr]::Zero) 'window not found'
    Send-CloseToTray $h

    Start-Sleep -Milliseconds 1000
    Assert-True (-not [Win]::IsWindowVisible($h)) 'the window is still visible after closing it'

    $proc = Get-Process KeychronDpi -ErrorAction SilentlyContinue | Select-Object -First 1
    Assert-True ($null -ne $proc) 'the process exited when the window was closed'
}

Register-Test -Name 'launching again re-opens the running copy' -Tag Lifecycle -Why `
    'Guards the single-instance mutex: two copies would fight over the HID device.' -Body {

    $second = Start-Process -FilePath $script:ExePath -PassThru
    Start-Sleep -Seconds 2
    $second.Refresh()

    Assert-True $second.HasExited 'the second copy is still running - single instance is broken'

    $copies = @(Get-Process KeychronDpi -ErrorAction SilentlyContinue).Count
    Assert-Equal 1 $copies "expected exactly one app process, found $copies"

    $h = Get-AppWindow
    Assert-True ([Win]::IsWindowVisible($h)) 'the first window did not come back to the front'
}
