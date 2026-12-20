<#
    Device cases: the app is talking to real hardware. These skip automatically
    when no Keychron mouse is attached (that is what happens on CI).
#>

Register-Test -Name 'mouse is detected over HID' -Tag Device -Why `
    'Everything else depends on the receiver answering; this is the canary.' -Body {

    $d = Get-DeviceState
    Assert-True ($null -ne $d) 'kbd-diag.exe could not find a Keychron mouse'

    Assert-Match $d.Model 'Keychron' "unexpected model name: '$($d.Model)'"
    Assert-True ($d.Min -lt $d.Max) "implausible DPI range: $($d.Min)-$($d.Max)"
    Assert-True ($d.Step -gt 0) 'DPI step must be positive'
    Assert-True ($d.Battery -ge 0 -and $d.Battery -le 100) "battery reading out of range: $($d.Battery)"
    Assert-True ($d.Stages -ge 1) "stage count must be at least 1, got $($d.Stages)"
}

Register-Test -Name 'window shows the model it found' -Tag Device -Why `
    'Proves the UI is bound to the same device the diagnostic tool sees.' -Body {

    $h = Get-AppWindow
    Assert-True ($h -ne [IntPtr]::Zero) 'window not found'

    $text = Get-UiaText $h
    Assert-Match $text 'Keychron' "status line does not mention the mouse: '$text'"

    Save-WindowShot $h 'device-connected' | Out-Null
}

Register-Test -Name 'DPI box matches what the mouse reports' -Tag Device -Why `
    'Catches the UI showing a stale value while the hardware has moved on.' -Body {

    $h = Get-AppWindow
    Assert-True ($h -ne [IntPtr]::Zero) 'window not found'

    # The app polls every 3 s, so give it a moment to catch up.
    $deadline = (Get-Date).AddSeconds(9)
    $ui = $null
    $dev = -1
    do {
        $dev = Get-DeviceDpi
        $edit = Find-UiaEdit $h
        $ui = Get-UiaValue $edit
        if ($null -ne $ui -and $ui -match '^\d+$' -and [int]$ui -eq $dev) { break }
        Start-Sleep -Milliseconds 700
    } while ((Get-Date) -lt $deadline)

    Assert-True ($null -ne $ui) 'the window has no editable DPI box'
    Assert-Match "$ui" '^\d+$' "the DPI box does not hold a number: '$ui'"
    Assert-Equal $dev ([int]$ui) 'the DPI box disagrees with the mouse'
}

Register-Test -Name 'battery reading is plausible while running' -Tag Device -Why `
    'A battery of 0 % or 255 % means the status byte is being parsed wrong.' -Body {

    $d = Get-DeviceState
    Assert-True ($null -ne $d) 'no device state'
    Assert-True ($d.Battery -ge 0 -and $d.Battery -le 100) "battery reading out of range: $($d.Battery)"
}
