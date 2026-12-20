<#
    Interaction cases: drive the real UI with synthetic input and read the
    result back from the mouse itself, so the whole chain (click -> debounce ->
    HID write -> device) is covered end to end.

    The DPI and the fifth preset are restored by the teardown registered below,
    so the suite always leaves the machine as it found it.
#>

$script:OriginalDpi = Get-DeviceDpi
$script:OriginalPreset5 = $null
try {
    $script:OriginalPreset5 = (Get-ItemProperty 'HKCU:\Software\KeychronDpi' -ErrorAction Stop).Preset4
} catch { }

Register-Teardown {
    if ($script:OriginalDpi -gt 0) { Set-DeviceDpi $script:OriginalDpi }
    if ($null -ne $script:OriginalPreset5) {
        Set-ItemProperty 'HKCU:\Software\KeychronDpi' -Name Preset4 -Value $script:OriginalPreset5 -Type DWord
    } else {
        Remove-ItemProperty 'HKCU:\Software\KeychronDpi' -Name Preset4 -ErrorAction SilentlyContinue
    }
}

Register-Test -Name 'preset button applies its DPI' -Tag Interaction -Why `
    'The primary path: click a pill, the mouse actually changes.' -Body {

    Assert-InputUsable 'the preset click test'
    $h = Get-AppWindow
    Assert-True ($h -ne [IntPtr]::Zero) 'window not found'
    Assert-True (Send-Click $h 288 198) 'could not click the 3,200 preset - wrong pixel?'

    Start-Sleep -Milliseconds 2200
    Assert-Equal 3200 (Get-DeviceDpi) 'clicking the 3,200 preset did not reach the mouse'

    $ui = Get-UiaValue (Find-UiaEdit $h)
    Assert-Equal '3200' "$ui" 'the DPI box did not follow the preset'
}

Register-Test -Name 'typed entry applies an exact DPI' -Tag Interaction -Why `
    'Typing is the escape hatch for values outside the presets; it must commit on Enter.' -Body {

    Assert-InputUsable 'the typed entry test'
    $h = Get-AppWindow
    Assert-True (Send-Click $h 120 62) 'could not focus the DPI box'
    Start-Sleep -Milliseconds 350

    Send-Text '2400'
    Send-Key 0x0D            # Enter
    Start-Sleep -Milliseconds 2200

    Assert-Equal 2400 (Get-DeviceDpi) 'the typed value did not reach the mouse'
}

Register-Test -Name 'slider drag lands on a snapped value' -Tag Interaction -Why `
    'Drag-to-set is the headline interaction; the value must be snapped to the step.' -Body {

    Assert-InputUsable 'the slider drag test'
    $h = Get-AppWindow
    # client (103,126) -> (200,126): the handle ends at 47 % of the track,
    # which on a 50-40000 range with a 50 DPI step resolves to 18900.
    Assert-True (Send-Drag $h @(103, 126, 200, 126)) 'could not drag the slider - wrong pixel?'

    Start-Sleep -Milliseconds 2200
    $dpi = Get-DeviceDpi
    Assert-Equal 18900 $dpi 'the drag landed on an unexpected value'
    Assert-Equal 0 ($dpi % 50) "value $dpi is not snapped to the 50 DPI step"
}

Register-Test -Name 'right-click stores the preset without changing DPI' -Tag Interaction -Why `
    'Saving a preset must be a pure registry write - changing the DPI here would be a nasty surprise.' -Body {

    Assert-InputUsable 'the right-click test'
    $h = Get-AppWindow
    $before = Get-DeviceDpi
    Assert-True ($before -gt 0) 'no device DPI to compare against'

    Assert-True (Send-Click $h 366 198 -Right) 'could not right-click the 6,400 preset'
    Start-Sleep -Milliseconds 1400

    $saved = (Get-ItemProperty 'HKCU:\Software\KeychronDpi' -ErrorAction SilentlyContinue).Preset4
    Assert-Equal $before ([int]$saved) 'right-click stored the wrong value into Preset4'
    Assert-Equal $before (Get-DeviceDpi) 'right-clicking a preset changed the DPI'
}

Register-Test -Name 'active preset is highlighted' -Tag Interaction -Why `
    'Visual state has to track the hardware, otherwise the UI lies about what is active.' -Body {

    Assert-InputUsable 'the highlight test'
    $h = Get-AppWindow
    # 1,600 sits in slot 3 (client x 210); sample above the label so we read
    # the pill fill rather than the text.
    Assert-True (Send-Click $h 210 198) 'could not click the 1,600 preset'
    Start-Sleep -Milliseconds 2200

    $active = Get-ScreenPixel $h 210 187
    Assert-True ($active.B -gt ($active.R + 40)) `
        ("the 1,600 pill does not read as accent blue (got {0},{1},{2})" -f $active.R, $active.G, $active.B)

    $inactive = Get-ScreenPixel $h 288 187
    Assert-True ($inactive.B -lt ($inactive.R + 40)) `
        ("the 3,200 pill looks active too (got {0},{1},{2})" -f $inactive.R, $inactive.G, $inactive.B)

    Save-WindowShot $h 'interaction-active-preset' | Out-Null
}

Register-Test -Name 'device and window agree after the changes' -Tag Interaction -Why `
    'Final consistency check across everything the suite just did.' -Body {

    $h = Get-AppWindow
    $dev = -1
    $ui = $null
    $deadline = (Get-Date).AddSeconds(9)
    do {
        $dev = Get-DeviceDpi
        $ui = Get-UiaValue (Find-UiaEdit $h)
        if ($null -ne $ui -and $ui -match '^\d+$' -and [int]$ui -eq $dev) { break }
        Start-Sleep -Milliseconds 700
    } while ((Get-Date) -lt $deadline)

    Assert-Equal $dev ([int]$ui) 'the window and the mouse disagree at the end of the run'
}
