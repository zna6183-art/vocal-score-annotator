param(
    [Parameter(Mandatory = $true)][string]$ImageDir,
    [Parameter(Mandatory = $true)][string]$SpecJson,
    [Parameter(Mandatory = $true)][string]$OutPdf,
    [string]$ImagePrefix = 'page_',
    [double]$PageWidthMm = 210.0
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

if (-not (Test-Path -LiteralPath $SpecJson)) {
    throw "Spec JSON not found: $SpecJson"
}
$spec = Get-Content -LiteralPath $SpecJson -Raw -Encoding UTF8 | ConvertFrom-Json

# Locate Edge executable
$edgeExe = @(
    "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
    "C:\Program Files\Microsoft\Edge\Application\msedge.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $edgeExe) {
    throw "Microsoft Edge (msedge.exe) not found for headless PDF generation."
}

# Load page images
$pageImages = Get-ChildItem -Path $ImageDir -Filter ("{0}*.png" -f $ImagePrefix) | Sort-Object {
    if ($_.Name -match '(\d+)') { [int]$matches[1] } else { 0 }
}
if ($pageImages.Count -eq 0) {
    $pageImages = Get-ChildItem -Path $ImageDir -Filter ("{0}*.jpg" -f $ImagePrefix) | Sort-Object {
        if ($_.Name -match '(\d+)') { [int]$matches[1] } else { 0 }
    }
}
if ($pageImages.Count -eq 0) {
    throw "No score images matching '${ImagePrefix}*.png/.jpg' in $ImageDir"
}

$bmps = @{}
$imgMeta = @{}
foreach ($fi in $pageImages) {
    if ($fi.Name -match '(\d+)') { [int]$pNum = $matches[1] } else { continue }
    $b = [System.Drawing.Bitmap]::FromFile($fi.FullName)
    $bmps[$pNum] = $b
    $imgMeta[$pNum] = @{ Path = $fi.FullName; Width = $b.Width; Height = $b.Height; Ext = $fi.Extension.TrimStart('.').ToLower() }
}

$dummy = New-Object System.Drawing.Bitmap(10, 10)
$g = [System.Drawing.Graphics]::FromImage($dummy)

$collisions = 0
$boxes = @()

# Check box regions (legend / footer panels)
if ($spec.boxes) {
    foreach ($bx in $spec.boxes) {
        [int]$p = $bx.p
        if (-not $bmps.ContainsKey($p)) { throw "Invalid page number $p in boxes" }
        $bmp = $bmps[$p]
        [int]$rx = $bx.x; [int]$ry = $bx.y; [int]$rw = $bx.w; [int]$rh = $bx.h
        $boxes += [PSCustomObject]@{ p = $p; x = $rx; y = $ry; w = $rw; h = $rh; label = ("BOX:" + $bx.id) }
        $hitCount = 0
        for ($yy = [Math]::Max(0, $ry); $yy -lt [Math]::Min($bmp.Height, $ry + $rh); $yy++) {
            for ($xx = [Math]::Max(0, $rx); $xx -lt [Math]::Min($bmp.Width, $rx + $rw); $xx += 2) {
                $c = $bmp.GetPixel($xx, $yy)
                if ($c.R -lt 185 -or $c.G -lt 185 -or $c.B -lt 185) { $hitCount++ }
            }
        }
        if ($hitCount -gt 0) {
            $collisions++
            Write-Host ("COLLISION P{0} BOX [{1}..{2}, {3}..{4}] ({5} hits): {6}" -f $p, $rx, ($rx+$rw), $ry, ($ry+$rh), $hitCount, $bx.id)
        }
    }
}

# Check all text annotations
if ($spec.annots) {
    foreach ($a in $spec.annots) {
        [int]$p = $a.p
        if (-not $bmps.ContainsKey($p)) { throw "Invalid page number $p in annots" }
        $bmp = $bmps[$p]
        [float]$fs = $a.fs
        $fontName = if ($a.cls -match '\bsym\b') { 'Times New Roman' } else { 'Microsoft YaHei' }
        $font = New-Object System.Drawing.Font($fontName, $fs, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
        $sz = $g.MeasureString($a.text, $font, 3000, [System.Drawing.StringFormat]::GenericTypographic)
        [int]$rx = $a.x
        [int]$ry = [Math]::Floor($a.y - $fs * 0.92)
        [int]$rw = [Math]::Ceiling($sz.Width + 2)
        [int]$rh = [Math]::Ceiling($fs * 1.12)
        $font.Dispose()

        $boxes += [PSCustomObject]@{ p = $p; x = $rx; y = $ry; w = $rw; h = $rh; label = $a.text }
        $hitCount = 0
        for ($yy = [Math]::Max(0, $ry); $yy -lt [Math]::Min($bmp.Height, $ry + $rh); $yy++) {
            for ($xx = [Math]::Max(0, $rx); $xx -lt [Math]::Min($bmp.Width, $rx + $rw); $xx += 2) {
                $c = $bmp.GetPixel($xx, $yy)
                if ($c.R -lt 185 -or $c.G -lt 185 -or $c.B -lt 185) { $hitCount++ }
            }
        }
        if ($hitCount -gt 0) {
            $collisions++
            Write-Host ("COLLISION P{0} [{1}..{2}, {3}..{4}] ({5} hits): {6}" -f $p, $rx, ($rx+$rw), $ry, ($ry+$rh), $hitCount, $a.text)
        }
    }
}

# Check text-to-text / text-to-box overlaps
$t2t = 0
for ($i = 0; $i -lt $boxes.Count; $i++) {
    for ($j = $i + 1; $j -lt $boxes.Count; $j++) {
        $b1 = $boxes[$i]; $b2 = $boxes[$j]
        if ($b1.p -ne $b2.p) { continue }
        $ox = [Math]::Min($b1.x + $b1.w, $b2.x + $b2.w) - [Math]::Max($b1.x, $b2.x)
        $oy = [Math]::Min($b1.y + $b1.h, $b2.y + $b2.h) - [Math]::Max($b1.y, $b2.y)
        if ($ox -gt 0 -and $oy -gt 0) {
            $t2t++
            Write-Host ("T2T OVERLAP P{0} ({1}x{2}): '{3}' vs '{4}'" -f $b1.p, $ox, $oy, $b1.label, $b2.label)
        }
    }
}

$g.Dispose(); $dummy.Dispose()
foreach ($k in $bmps.Keys) { $bmps[$k].Dispose() }

Write-Host ("Score collisions: {0} | T2T overlaps: {1}" -f $collisions, $t2t)
if ($collisions -gt 0 -or $t2t -gt 0) {
    Write-Error "Aborting PDF build due to collisions/overlaps. Adjust coordinates and re-run."
    exit 1
}

# Derive page height in mm from Page 1 aspect ratio
$p1 = $imgMeta[1]
$pageHeightMm = [Math]::Round($PageWidthMm * $p1.Height / $p1.Width, 2)

$pagesHtml = ""
foreach ($pNum in ($imgMeta.Keys | Sort-Object)) {
    $meta = $imgMeta[$pNum]
    $mime = if ($meta.Ext -eq 'jpg' -or $meta.Ext -eq 'jpeg') { 'image/jpeg' } else { 'image/png' }
    $rawB = [System.IO.File]::ReadAllBytes($meta.Path)
    $dataUri = "data:${mime};base64," + [Convert]::ToBase64String($rawB)

    $svgBody = ""
    if ($spec.boxes) {
        foreach ($bx in ($spec.boxes | Where-Object { $_.p -eq $pNum })) {
            $stroke = if ($bx.stroke) { $bx.stroke } else { '#90A4AE' }
            $fill = if ($bx.fill) { $bx.fill } else { 'rgba(250,251,252,0.96)' }
            $svgBody += "    <rect x=`"$($bx.x)`" y=`"$($bx.y)`" width=`"$($bx.w)`" height=`"$($bx.h)`" rx=`"6`" fill=`"$fill`" stroke=`"$stroke`" stroke-width=`"1.3`"/>`n"
            if ($bx.lines) {
                foreach ($ln in $bx.lines) {
                    $esc = [System.Security.SecurityElement]::Escape($ln.text)
                    $lfs = if ($ln.fs) { $ln.fs } else { 13 }
                    $lcls = if ($ln.cls) { $ln.cls } else { 'black' }
                    $svgBody += "    <text x=`"$($ln.x)`" y=`"$($ln.y)`" font-size=`"$lfs`" class=`"$lcls`">$esc</text>`n"
                }
            }
        }
    }
    if ($spec.annots) {
        foreach ($a in ($spec.annots | Where-Object { $_.p -eq $pNum })) {
            $esc = [System.Security.SecurityElement]::Escape($a.text)
            $svgBody += "    <text x=`"$($a.x)`" y=`"$($a.y)`" font-size=`"$($a.fs)`" class=`"$($a.cls)`">$esc</text>`n"
        }
    }
    $pagesHtml += "<section class=`"page`"><img src=`"$dataUri`" /><svg viewBox=`"0 0 $($meta.Width) $($meta.Height)`" xmlns=`"http://www.w3.org/2000/svg`">`n$svgBody</svg></section>`n"
}

$html = @"
<!DOCTYPE html><html lang="zh-CN"><head><meta charset="utf-8" /><style>
  @page { size: ${PageWidthMm}mm ${pageHeightMm}mm; margin: 0; }
  html, body { margin: 0; padding: 0; background: #fff; }
  .page { position: relative; width: ${PageWidthMm}mm; height: ${pageHeightMm}mm; overflow: hidden; page-break-after: always; }
  .page:last-child { page-break-after: auto; }
  .page img, .page svg { position: absolute; inset: 0; width: 100%; height: 100%; }
  text { font-family: "Microsoft YaHei", "PingFang SC", "SimHei", sans-serif; font-weight: 600; }
  .sym { font-family: "Times New Roman", Georgia, serif; font-weight: 700; }
  .red { fill: #C62828; } .blue { fill: #1565C0; } .green { fill: #2E7D32; } .purple { fill: #6A1B9A; } .black { fill: #111111; }
</style></head><body>$pagesHtml</body></html>
"@

$htmlPath = Join-Path $ImageDir "annotated_build.html"
Set-Content -Path $htmlPath -Value $html -Encoding UTF8
$outDir = Split-Path -Parent $OutPdf
if ($outDir -and -not (Test-Path -LiteralPath $outDir)) {
    New-Item -ItemType Directory -Force -Path $outDir | Out-Null
}

& $edgeExe --headless --disable-gpu --no-sandbox --print-to-pdf="$OutPdf" --no-pdf-header-footer "$htmlPath"
Start-Sleep -Seconds 2
if (-not (Test-Path -LiteralPath $OutPdf)) {
    throw "Failed to generate PDF: $OutPdf"
}
Get-Item -LiteralPath $OutPdf | Select-Object Name, FullName, Length, LastWriteTime
