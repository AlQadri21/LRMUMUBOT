param(
    [string]$AdbPath = "C:\Program Files\Netease\MuMuPlayer\nx_device\12.0\shell\adb.exe",
    [string]$Device = "127.0.0.1:16416",
    [string]$OutDir = "$PSScriptRoot\screenshots\auto",
    [double]$IntervalSec = 1.5,
    [double]$Threshold = 6.0
)

Add-Type -AssemblyName System.Drawing
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$tmpPath = Join-Path $OutDir "_tmp.png"
$remoteTmp = "/sdcard/lr_autocap.png"

function Get-ThumbnailSignature([string]$path) {
    $bytes = [System.IO.File]::ReadAllBytes($path)
    $ms = New-Object System.IO.MemoryStream(,$bytes)
    $img = [System.Drawing.Image]::FromStream($ms)
    $w = 64; $h = 36
    $bmp = New-Object System.Drawing.Bitmap($w, $h)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::Bilinear
    $g.DrawImage($img, 0, 0, $w, $h)
    $g.Dispose()
    $img.Dispose()
    $ms.Dispose()

    $sig = New-Object double[] ($w * $h)
    $idx = 0
    for ($y = 0; $y -lt $h; $y++) {
        for ($x = 0; $x -lt $w; $x++) {
            $c = $bmp.GetPixel($x, $y)
            $sig[$idx] = (0.299 * $c.R + 0.587 * $c.G + 0.114 * $c.B)
            $idx++
        }
    }
    $bmp.Dispose()
    return ,$sig
}

function Get-DiffScore([double[]]$a, [double[]]$b) {
    $sum = 0.0
    for ($i = 0; $i -lt $a.Length; $i++) {
        $sum += [Math]::Abs($a[$i] - $b[$i])
    }
    return $sum / $a.Length
}

Write-Host "[Auto-Capture] Memantau MuMu ($Device) tiap $IntervalSec detik (threshold=$Threshold)" -ForegroundColor Cyan
Write-Host "[Auto-Capture] Folder simpan: $OutDir" -ForegroundColor Cyan
Write-Host "[Auto-Capture] Tekan Ctrl+C untuk berhenti.`n" -ForegroundColor Yellow

$lastSig = $null
$count = 0

try {
    while ($true) {
        & $AdbPath -s $Device shell screencap -p $remoteTmp 2>$null | Out-Null
        & $AdbPath -s $Device pull $remoteTmp $tmpPath 2>$null | Out-Null

        if (Test-Path $tmpPath) {
            try {
                $curSig = Get-ThumbnailSignature $tmpPath
                $save = $false
                $score = 0.0
                if ($null -eq $lastSig) {
                    $save = $true
                } else {
                    $score = Get-DiffScore $lastSig $curSig
                    if ($score -ge $Threshold) { $save = $true }
                }

                if ($save) {
                    $count++
                    $ts = Get-Date -Format "yyyyMMdd_HHmmss"
                    $name = ("cap_{0:D4}_{1}.png" -f $count, $ts)
                    Copy-Item -Path $tmpPath -Destination (Join-Path $OutDir $name) -Force
                    Write-Host ("[SAVED #{0:D4}] {1} (diff={2:N2})" -f $count, $name, $score) -ForegroundColor Green
                    $lastSig = $curSig
                }
            } catch {
                Write-Host "[Warn] $_" -ForegroundColor DarkYellow
            }
        }
        Start-Sleep -Milliseconds ([int]($IntervalSec * 1000))
    }
} finally {
    if (Test-Path $tmpPath) { Remove-Item $tmpPath -Force -ErrorAction SilentlyContinue }
    Write-Host "`n[Auto-Capture] Selesai. Total $count screenshot tersimpan di $OutDir" -ForegroundColor Cyan
}
