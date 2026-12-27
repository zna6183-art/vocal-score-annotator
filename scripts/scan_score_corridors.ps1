param(
    [Parameter(Mandatory = $true)][string]$ImageDir,
    [string]$Pattern = 'page_*.png',
    [int]$MinGapPx = 16
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$files = Get-ChildItem -Path $ImageDir -Filter $Pattern | Sort-Object {
    if ($_.Name -match '(\d+)') { [int]$matches[1] } else { 0 }
}
if ($files.Count -eq 0) {
    throw "No images matching '$Pattern' in $ImageDir"
}

foreach ($f in $files) {
    $bmp = [System.Drawing.Bitmap]::FromFile($f.FullName)
    $w = $bmp.Width; $h = $bmp.Height
    Write-Host ("=== {0} ({1}x{2}) ===" -f $f.Name, $w, $h)

    # 1. Detect horizontal staff systems
    [int]$xMin = [Math]::Round($w * 0.14)
    [int]$xMax = [Math]::Round($w * 0.88)
    [int]$thresh = [Math]::Round(($xMax - $xMin) / 2 * 0.55)
    $staffRows = @()
    for ($y = 0; $y -lt $h; $y++) {
        $dark = 0
        for ($x = $xMin; $x -lt $xMax; $x += 2) {
            $c = $bmp.GetPixel($x, $y)
            if ($c.R -lt 145 -and $c.G -lt 145 -and $c.B -lt 145) { $dark++ }
        }
        if ($dark -gt $thresh) { $staffRows += $y }
    }
    $staves = @()
    if ($staffRows.Count -gt 0) {
        $curTop = $staffRows[0]; $curBot = $staffRows[0]
        for ($i = 1; $i -lt $staffRows.Count; $i++) {
            if ($staffRows[$i] - $curBot -le 20) { $curBot = $staffRows[$i] }
            else {
                $staves += [PSCustomObject]@{ Top = $curTop; Bot = $curBot }
                $curTop = $staffRows[$i]; $curBot = $staffRows[$i]
            }
        }
        $staves += [PSCustomObject]@{ Top = $curTop; Bot = $curBot }
    }
    $staffSummary = ($staves | Where-Object { ($_.Bot - $_.Top) -ge 22 } | ForEach-Object { "[$($_.Top)-$($_.Bot)]" }) -join ', '
    Write-Host ("  Staves Y: {0}" -f $staffSummary)

    # 2. Detect vertical barlines for each staff
    foreach ($st in $staves) {
        $sh = $st.Bot - $st.Top + 1
        if ($sh -lt 22) { continue }
        $bars = @()
        [int]$bxStart = [Math]::Round($w * 0.06)
        [int]$bxEnd = [Math]::Round($w * 0.96)
        for ($x = $bxStart; $x -lt $bxEnd; $x++) {
            $dark = 0
            for ($y = $st.Top; $y -le $st.Bot; $y++) {
                $c = $bmp.GetPixel($x, $y)
                if ($c.R -lt 145) { $dark++ }
            }
            if ($dark -ge ($sh - 2)) {
                if ($bars.Count -eq 0 -or ($x - $bars[-1]) -gt 12) { $bars += $x }
            }
        }
        Write-Host ("    Staff {0}-{1} bars X: {2}" -f $st.Top, $st.Bot, ($bars -join ', '))
    }

    # 3. Detect 4-band ink-free whitespace corridors
    $bands = @(
        @('B1', [int][Math]::Round($w * 0.115), [int][Math]::Round($w * 0.315)),
        @('B2', [int][Math]::Round($w * 0.315), [int][Math]::Round($w * 0.515)),
        @('B3', [int][Math]::Round($w * 0.515), [int][Math]::Round($w * 0.740)),
        @('B4', [int][Math]::Round($w * 0.740), [int][Math]::Round($w * 0.955))
    )
    Write-Host "  4-Band Ink-Free Corridors:"
    foreach ($b in $bands) {
        $name = $b[0]; $x0 = $b[1]; $x1 = $b[2]
        $free = @(); $start = -1
        for ($y = 50; $y -lt ($h - 60); $y++) {
            $hasInk = $false
            for ($x = $x0; $x -le $x1; $x += 2) {
                $c = $bmp.GetPixel($x, $y)
                if ($c.R -lt 195 -or $c.G -lt 195 -or $c.B -lt 195) { $hasInk = $true; break }
            }
            if (-not $hasInk) {
                if ($start -eq -1) { $start = $y }
            } else {
                if ($start -ne -1) {
                    if (($y - $start) -ge $MinGapPx) { $free += ("{0}-{1}" -f $start, ($y - 1)) }
                    $start = -1
                }
            }
        }
        if ($start -ne -1 -and (($h - 60) - $start) -ge $MinGapPx) { $free += ("{0}-{1}" -f $start, ($h - 61)) }
        Write-Host ("    {0} ({1}-{2}): {3}" -f $name, $x0, $x1, ($free -join ', '))
    }

    $bmp.Dispose()
}
