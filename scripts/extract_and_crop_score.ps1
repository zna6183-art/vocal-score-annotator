param(
    [Parameter(Mandatory = $true)][string]$PdfPath,
    [Parameter(Mandatory = $true)][string]$OutDir,
    [int]$Width = 1400,
    [switch]$StripThirdPartyTextLayer,
    [switch]$SkipStrips
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $PdfPath)) {
    throw "PDF not found: $PdfPath"
}
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$bytes = [System.IO.File]::ReadAllBytes($PdfPath)
$enc = [System.Text.Encoding]::GetEncoding('ISO-8859-1')
$pdfText = $enc.GetString($bytes)

$hasThirdPartyText = ($pdfText -match 'KSPF\d+' -or $pdfText -match 'ABBYY FineReader')
Write-Host ("PDF Size: {0} bytes | ThirdPartyOCR/TextLayerHint: {1}" -f $bytes.Length, $hasThirdPartyText)

$renderSourcePath = $PdfPath

if ($StripThirdPartyTextLayer) {
    # Locate Page objects and their Contents stream IDs
    $pageMatches = [regex]::Matches($pdfText, "(?s)\b\d+ 0 obj\r?\n<<[^>]*?/Type\s*/Page\b[^>]*?>>")
    $contentIds = @()
    foreach ($pm in $pageMatches) {
        $cm = [regex]::Match($pm.Value, "/Contents\s+(\d+)\s+0\s+R")
        if ($cm.Success) { $contentIds += [int]$cm.Groups[1].Value }
    }
    $xrefMatch = [regex]::Match($pdfText, "startxref\r?\n(\d+)")
    if ($contentIds.Count -gt 0 -and $xrefMatch.Success -and ($pdfText -match "\bxref\b")) {
        $prevXref = [int64]$xrefMatch.Groups[1].Value
        $sizeMatch = [regex]::Match($pdfText, "/Size\s+(\d+)")
        $rootMatch = [regex]::Match($pdfText, "/Root\s+(\d+\s+\d+\s+R)")
        if ($sizeMatch.Success -and $rootMatch.Success) {
            $maxSize = [int]$sizeMatch.Groups[1].Value
            $rootRef = $rootMatch.Groups[1].Value
            $msOut = New-Object System.IO.MemoryStream
            $msOut.Write($bytes, 0, $bytes.Length)
            $nl = $enc.GetBytes("`n")
            $msOut.Write($nl, 0, $nl.Length)

            $updated = @{}
            foreach ($cid in $contentIds) {
                $sm = [regex]::Match($pdfText, "(?s)\b$cid 0 obj\r?\n<<(.*?)>>\r?\n?stream\r?\n")
                if (-not $sm.Success) { continue }
                $start = $sm.Index + $sm.Length
                $lenM = [regex]::Match($sm.Groups[1].Value, "/Length\s+(\d+)")
                if (-not $lenM.Success) { continue }
                [int]$len = $lenM.Groups[1].Value
                $raw = New-Object byte[] $len
                [Array]::Copy($bytes, $start, $raw, 0, $len)
                $streamStr = if ($sm.Groups[1].Value -match "FlateDecode") {
                    [int]$dlen = $len - 2
                    $msIn = New-Object System.IO.MemoryStream($raw, 2, $dlen)
                    $ds = New-Object System.IO.Compression.DeflateStream($msIn, [System.IO.Compression.CompressionMode]::Decompress)
                    $sr = New-Object System.IO.StreamReader($ds, $enc)
                    $out = $sr.ReadToEnd(); $sr.Dispose(); $ds.Dispose(); $msIn.Dispose(); $out
                } else {
                    $enc.GetString($raw)
                }
                $dos = ([regex]::Matches($streamStr, "q[\s\S]{0,160}?Do\s+Q") | ForEach-Object { $_.Value }) -join "`n"
                if ($dos.Length -gt 0) {
                    $updated[$cid] = $msOut.Position
                    $hdr = $enc.GetBytes("$cid 0 obj`n<</Length $($dos.Length)>>`nstream`n")
                    $body = $enc.GetBytes($dos)
                    $ftr = $enc.GetBytes("`nendstream`nendobj`n")
                    $msOut.Write($hdr, 0, $hdr.Length)
                    $msOut.Write($body, 0, $body.Length)
                    $msOut.Write($ftr, 0, $ftr.Length)
                }
            }
            if ($updated.Count -gt 0) {
                $xrefPos = $msOut.Position
                $xrefStr = "xref`n"
                foreach ($cid in ($updated.Keys | Sort-Object)) {
                    $xrefStr += "$cid 1`n"
                    $xrefStr += ("{0:D10} 00000 n `n" -f $updated[$cid])
                }
                $xrefStr += "trailer`n<</Size $maxSize/Root $rootRef/Prev $prevXref>>`nstartxref`n$xrefPos`n%%EOF`n"
                $xb = $enc.GetBytes($xrefStr)
                $msOut.Write($xb, 0, $xb.Length)
                $cleanPdf = Join-Path $OutDir "clean_score.pdf"
                [System.IO.File]::WriteAllBytes($cleanPdf, $msOut.ToArray())
                $renderSourcePath = $cleanPdf
                Write-Host "Stripped third-party text layers into $cleanPdf ($($updated.Count) streams cleaned)."
            }
            $msOut.Dispose()
        }
    } else {
        Write-Warning "PDF does not use standard incremental xref/Contents layout; rendering original PDF directly."
    }
}

# Render PDF pages via Windows.Data.Pdf.LoadFromStreamAsync (sandbox-safe)
Add-Type -AssemblyName System.Runtime.WindowsRuntime
Add-Type -AssemblyName System.Drawing
$null = [Windows.Data.Pdf.PdfDocument, Windows.Data.Pdf, ContentType=WindowsRuntime]
$null = [Windows.Storage.Streams.InMemoryRandomAccessStream, Windows.Storage.Streams, ContentType=WindowsRuntime]
$asTaskGeneric = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.IsGenericMethod -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
} | Select-Object -First 1
$actionMethod = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and -not $_.IsGenericMethod -and $_.GetParameters().Count -eq 1
} | Select-Object -First 1

function Wait-WinRtOp($op, $type) {
    $m = $asTaskGeneric.MakeGenericMethod($type)
    $t = $m.Invoke($null, @($op))
    $t.GetAwaiter().GetResult()
}

$fsIn = [System.IO.File]::OpenRead($renderSourcePath)
$ras = [System.IO.WindowsRuntimeStreamExtensions]::AsRandomAccessStream($fsIn)
$pdf = Wait-WinRtOp ([Windows.Data.Pdf.PdfDocument]::LoadFromStreamAsync($ras)) ([Windows.Data.Pdf.PdfDocument])
Write-Host ("PageCount: {0}" -f $pdf.PageCount)

$pageMeta = @()
for ($i = 0; $i -lt $pdf.PageCount; $i++) {
    $pg = $pdf.GetPage($i)
    $mem = New-Object Windows.Storage.Streams.InMemoryRandomAccessStream
    $opts = New-Object Windows.Data.Pdf.PdfPageRenderOptions
    [uint32]$destW = $Width
    [uint32]$destH = [Math]::Round($Width * $pg.Size.Height / $pg.Size.Width)
    $opts.DestinationWidth = $destW
    $opts.DestinationHeight = $destH
    $act = $actionMethod.Invoke($null, @($pg.RenderToStreamAsync($mem, $opts)))
    $null = $act.GetAwaiter().GetResult()
    $mem.Seek(0)
    $netStream = [System.IO.WindowsRuntimeStreamExtensions]::AsStreamForRead($mem)
    $pNum = $i + 1
    $outPng = Join-Path $OutDir ("page_{0}.png" -f $pNum)
    $fs = [System.IO.File]::Create($outPng)
    $netStream.CopyTo($fs)
    $fs.Dispose(); $netStream.Dispose(); $mem.Dispose(); $pg.Dispose()
    $pageMeta += [PSCustomObject]@{ Page = $pNum; Width = [int]$destW; Height = [int]$destH; Path = $outPng }
    Write-Host ("Rendered page_{0}.png ({1}x{2})" -f $pNum, $destW, $destH)

    if (-not $SkipStrips) {
        $img = [System.Drawing.Image]::FromFile($outPng)
        $ranges = @(@(0.05, 0.42), @(0.35, 0.72), @(0.62, 0.98))
        for ($s = 0; $s -lt 3; $s++) {
            [int]$x0 = $img.Width * 0.05
            [int]$cw = $img.Width * 0.90
            [int]$y0 = $img.Height * $ranges[$s][0]
            [int]$y1 = $img.Height * $ranges[$s][1]
            [int]$ch = $y1 - $y0
            [int]$w2 = $cw * 2
            [int]$h2 = $ch * 2
            $bmp = New-Object System.Drawing.Bitmap($w2, $h2)
            $g = [System.Drawing.Graphics]::FromImage($bmp)
            $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
            $dest = New-Object System.Drawing.Rectangle(0, 0, $w2, $h2)
            $src = New-Object System.Drawing.Rectangle($x0, $y0, $cw, $ch)
            $g.DrawImage($img, $dest, $src, [System.Drawing.GraphicsUnit]::Pixel)
            $stripPath = Join-Path $OutDir ("p{0}_s{1}.png" -f $pNum, ($s + 1))
            $bmp.Save($stripPath, [System.Drawing.Imaging.ImageFormat]::Png)
            $g.Dispose(); $bmp.Dispose()
        }
        $img.Dispose()
    }
}
$ras.Dispose(); $fsIn.Dispose()

$metaPath = Join-Path $OutDir "pages_meta.json"
$pageMeta | ConvertTo-Json -Depth 4 | Set-Content -Path $metaPath -Encoding UTF8
Write-Host "Metadata saved to $metaPath"
