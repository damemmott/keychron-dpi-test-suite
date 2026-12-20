<#
    Static cases: no app launch, no mouse. These guard the build itself and
    are what CI runs fastest.
#>

Register-Test -Name 'build produces both executables' -Tag Static -Why `
    'A missing or half-written dist\ means the release is broken before the app even starts.' -Body {

    Assert-True (Test-Path $script:ExePath) "KeychronDpi.exe is missing - run build.ps1 first"
    Assert-True (Test-Path $script:DiagPath) "kbd-diag.exe is missing - run build.ps1 first"
}

Register-Test -Name 'executables stay small' -Tag Static -Why `
    'The selling point is a ~70 KB tray app; a size jump usually means a stray dependency crept in.' -Body {

    $app = (Get-Item $script:ExePath).Length
    $diag = (Get-Item $script:DiagPath).Length

    Assert-True ($app -gt 10KB) "KeychronDpi.exe is implausibly small ($app bytes)"
    Assert-True ($app -lt 400KB) "KeychronDpi.exe grew to $([math]::Round($app/1KB)) KB - expected under 400 KB"
    Assert-True ($diag -gt 10KB) "kbd-diag.exe is implausibly small ($diag bytes)"
    Assert-True ($diag -lt 400KB) "kbd-diag.exe grew to $([math]::Round($diag/1KB)) KB - expected under 400 KB"
}

Register-Test -Name 'executables are valid Windows binaries' -Tag Static -Why `
    'Catches a truncated or empty file that would otherwise fail with a confusing load error.' -Body {

    foreach ($path in @($script:ExePath, $script:DiagPath)) {
        $bytes = [System.IO.File]::ReadAllBytes($path)[0..1]
        $magic = -join ($bytes | ForEach-Object { [char]$_ })
        Assert-Equal 'MZ' $magic ("{0} does not start with an MZ header" -f (Split-Path $path -Leaf))
    }
}

Register-Test -Name 'manifest declares DPI awareness' -Tag Static -Why `
    'Without it Windows scales the window and every click coordinate in the suite lands in the wrong place.' -Body {

    $manifest = Join-Path $script:AppRoot 'app.manifest'
    Assert-True (Test-Path $manifest) 'app.manifest is missing'

    $xml = Get-Content $manifest -Raw
    Assert-Match $xml 'dpiAware|dpiAwareness' 'app.manifest does not declare DPI awareness'
}

Register-Test -Name 'README and screenshot ship with the source' -Tag Static -Why `
    'The repo is the deliverable; a missing screenshot or build instructions makes it unusable.' -Body {

    $readme = Join-Path $script:AppRoot 'README.md'
    $shot = Join-Path $script:AppRoot 'docs\screenshot.png'

    Assert-True (Test-Path $readme) 'README.md is missing'
    Assert-True (Test-Path $shot) 'docs/screenshot.png is missing'

    $text = Get-Content $readme -Raw
    Assert-Match $text 'build\.ps1' 'README does not explain how to build'

    $png = [System.IO.File]::ReadAllBytes($shot)[0..3]
    Assert-Equal '137,80,78,71' ($png -join ',') 'docs/screenshot.png is not a valid PNG'
}

Register-Test -Name 'protocol sources are present' -Tag Static -Why `
    'The HID/protocol layer is the heart of the app; losing a file would break everything downstream.' -Body {

    $src = Join-Path $script:AppRoot 'src'
    foreach ($name in @('Hid.cs', 'Keychron.cs', 'Ui.cs', 'Program.cs')) {
        Assert-True (Test-Path (Join-Path $src $name)) "src\$name is missing"
    }
}
