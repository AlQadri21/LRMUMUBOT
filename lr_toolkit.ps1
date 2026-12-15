param(
    [ValidateSet("menu", "backup", "restore", "claim7d", "gacha1x", "capture", "status", "setup2vm", "launchall", "resetguest")]
    [string]$Action = "menu",
    [string]$CharName = "",
    [string]$Device = "",
    [switch]$AllRunning,
    [switch]$Yes
)

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Drawing

# === Configuration ===
$MgrPath    = "C:\Program Files\Netease\MuMuPlayer\nx_main\MuMuManager.exe"
$AdbPath    = "C:\Program Files\Netease\MuMuPlayer\nx_device\12.0\shell\adb.exe"
$BackupRoot = "C:\Users\PERSONAL\Documents\MuMuSharedFolder\Download"
$StudyRoot  = $PSScriptRoot
$ShotDir    = Join-Path $StudyRoot "screenshots"
$PrefSrc    = "/data/data/com.linecorp.LGRGS/shared_prefs/_LINE_COCOS_PREF_KEY.xml"
$GamePkg    = "com.linecorp.LGRGS"
# Data eksternal (aset unduhan game) di Storage. Saat reset, folder ini
# di-rename dulu supaya pm clear tidak ikut menghapus asetnya, lalu
# di-rename balik sebelum game dibuka lagi.
$ExtData    = "/sdcard/Android/data/com.linecorp.LGRGS"
$ExtDataBak = "/sdcard/Android/data/com.linecorp.LGRGS_bak_reset"

New-Item -ItemType Directory -Force -Path $BackupRoot | Out-Null
New-Item -ItemType Directory -Force -Path $ShotDir | Out-Null

# === Discovery Helpers ===
function Get-AllMuMuVMs {
    $list = @()
    if (Test-Path $MgrPath) {
        try {
            $raw = & $MgrPath info -v all 2>$null
            $obj = $raw | ConvertFrom-Json
            foreach ($prop in $obj.PSObject.Properties) {
                $vm = $prop.Value
                $devStr = ""
                if ($vm.adb_host_ip -and $vm.adb_port) {
                    $devStr = "{0}:{1}" -f $vm.adb_host_ip, $vm.adb_port
                }
                $list += [PSCustomObject]@{
                    Index          = [string]$vm.index
                    Name           = [string]$vm.name
                    AndroidVersion = [string]$vm.android_version
                    Running        = ($vm.is_android_started -eq $true)
                    Device         = $devStr
                }
            }
        } catch {}
    }
    return @($list | Sort-Object { [int]$_.Index })
}

function Get-RunningDevices {
    if (-not [string]::IsNullOrWhiteSpace($Device)) {
        return @([PSCustomObject]@{ Index = "?"; Name = "Custom"; AndroidVersion = "12.0"; Running = $true; Device = $Device })
    }
    $running = @(Get-AllMuMuVMs | Where-Object { $_.Running -and -not [string]::IsNullOrWhiteSpace($_.Device) })
    if ($running.Count -eq 0) {
        return @([PSCustomObject]@{ Index = "1"; Name = "Android 12"; AndroidVersion = "12.0"; Running = $false; Device = "127.0.0.1:16416" })
    }
    return $running
}

# MuMuManager tahu VM aktif, tapi adb belum tentu tersambung ke portnya
# ("device '127.0.0.1:16416' not found"). Sambungkan dulu sebelum aksi apa pun.
function Connect-AdbDevice([string]$dev) {
    $ErrorActionPreference = "Continue"
    for ($try = 0; $try -lt 10; $try++) {
        & $AdbPath connect $dev 2>$null | Out-Null
        $state = (& $AdbPath -s $dev get-state 2>$null | Out-String).Trim()
        if ($state -eq "device") { return $true }
        Start-Sleep -Seconds 1
    }
    return $false
}

function Select-TargetVMs([switch]$AllowAll) {
    $running = @(Get-RunningDevices)
    $targets = $null
    if ($running.Count -le 1 -or $AllRunning) {
        $targets = $running
    } else {
        Write-Host "`nEmulator yang sedang aktif:" -ForegroundColor Cyan
        for ($i = 0; $i -lt $running.Count; $i++) {
            Write-Host ("  [{0}] VM {1} - {2} ({3})" -f ($i + 1), $running[$i].Index, $running[$i].Name, $running[$i].Device)
        }
        if ($AllowAll) {
            Write-Host ("  [A] SEMUA ({0} emulator sekaligus secara PARALEL)" -f $running.Count) -ForegroundColor Green
            $pick = Read-Host "Pilih target (1-$($running.Count) atau A untuk semua)"
            if ($pick -eq "A" -or $pick -eq "a" -or [string]::IsNullOrWhiteSpace($pick)) {
                $targets = $running
            }
        } else {
            $pick = Read-Host "Pilih target (1-$($running.Count))"
        }
        if ($null -eq $targets -and $pick -match '^\d+$') {
            $idx = [int]$pick
            if ($idx -ge 1 -and $idx -le $running.Count) {
                $targets = @($running[$idx - 1])
            }
        }
        if ($null -eq $targets) { $targets = @($running[0]) }
    }
    foreach ($vm in $targets) {
        if (-not (Connect-AdbDevice $vm.Device)) {
            Write-Host ("[PERINGATAN] adb tidak bisa menyambung ke VM {0} ({1}). Pastikan emulator selesai booting." -f $vm.Index, $vm.Device) -ForegroundColor Yellow
        }
    }
    return $targets
}

function Invoke-Adb([string]$dev, [string[]]$adbArgs) {
    # adb dan perintah shell di dalamnya sering menulis info/peringatan ke
    # stderr (mis. ringkasan pull, "Device tun0 does not exist"). Dengan
    # ErrorActionPreference Stop itu jadi error PowerShell yang menghentikan
    # alur, padahal bukan kegagalan. Stderr dibuang di sini; berhasil atau
    # tidaknya perintah tetap diverifikasi pemanggil (cek folder, hash,
    # tulisan Success, file hasil), bukan dari stderr.
    $ErrorActionPreference = "Continue"
    $allArgs = @("-s", $dev) + $adbArgs
    return & $AdbPath @allArgs 2>$null
}

function Tap([string]$dev, [int]$x, [int]$y, [int]$waitMs = 1500) {
    Invoke-Adb $dev @("shell", "input", "tap", "$x", "$y") | Out-Null
    if ($waitMs -gt 0) { Start-Sleep -Milliseconds $waitMs }
}

function Save-Screen([string]$dev, [string]$localPath) {
    # Hapus tangkapan lama dulu: kalau pull gagal, pemanggil tidak boleh
    # membaca screenshot basi seolah itu layar sekarang.
    Remove-Item $localPath -Force -ErrorAction SilentlyContinue
    Invoke-Adb $dev @("shell", "screencap", "-p", "/sdcard/_lr_tool_cap.png") | Out-Null
    Invoke-Adb $dev @("pull", "/sdcard/_lr_tool_cap.png", $localPath) | Out-Null
}

function New-CryptoCode5 {
    $rng = New-Object System.Security.Cryptography.RNGCryptoServiceProvider
    $digits  = "0123456789"
    $letters = "abcdefghjkmnpqrstuvwxyz"
    function Pick([string]$pool) {
        $b = New-Object byte[] 1
        $rng.GetBytes($b)
        return $pool[$b[0] % $pool.Length]
    }
    $c = @(
        (Pick $digits),
        (Pick $letters),
        (Pick $digits),
        (Pick $letters),
        (Pick $digits)
    )
    $rng.Dispose()
    return (-join $c)
}

function Sanitize-Name([string]$name) {
    $clean = $name.Trim() -replace '\s+', '_'
    $clean = $clean -replace '[\\/:*?"<>|]', ''
    if ([string]::IsNullOrWhiteSpace($clean)) { $clean = "Unknown" }
    return $clean
}

# === Action 1: Backup ===
function Invoke-BackupSingle($vm, [string]$charInput) {
    $dev = $vm.Device
    Write-Host ("`n=== BACKUP VM {0} ({1} | {2}) ===" -f $vm.Index, $vm.Name, $dev) -ForegroundColor Cyan
    if ([string]::IsNullOrWhiteSpace($charInput)) {
        $charInput = Read-Host ("Masukkan nama karakter untuk VM {0} (contoh: Izuku)" -f $vm.Index)
    }
    $safeChar = Sanitize-Name $charInput
    $code = New-CryptoCode5
    $folderName = "$code-$safeChar"
    $destFolder = Join-Path $BackupRoot $folderName
    New-Item -ItemType Directory -Force -Path $destFolder | Out-Null
    $destFile = Join-Path $destFolder "_LINE_COCOS_PREF_KEY.xml"
    $tmpRemote = "/sdcard/_tmp_line_cocos_backup.xml"

    Invoke-Adb $dev @("shell", "su -c 'cp $PrefSrc $tmpRemote && chmod 644 $tmpRemote'") | Out-Null
    Invoke-Adb $dev @("pull", $tmpRemote, $destFile) | Out-Null
    Invoke-Adb $dev @("shell", "rm -f $tmpRemote") | Out-Null

    if (-not (Test-Path $destFile)) {
        Write-Host "[GAGAL] File backup tidak terbentuk. Pastikan Root aktif & game sudah login." -ForegroundColor Red
        return
    }

    $srcHashLine = (Invoke-Adb $dev @("shell", "su -c 'sha256sum $PrefSrc'") | Out-String).Trim()
    $srcHash = ($srcHashLine -split '\s+')[0].ToLower()
    $dstHash = (Get-FileHash -Path $destFile -Algorithm SHA256).Hash.ToLower()
    $size = (Get-Item $destFile).Length

    Write-Host "  Kode Crypto : $code" -ForegroundColor Green
    Write-Host "  Folder      : $destFolder" -ForegroundColor Green
    Write-Host "  Ukuran      : $size bytes" -ForegroundColor Green
    if ($srcHash -eq $dstHash) {
        Write-Host "  Verifikasi  : SHA-256 COCOK ($dstHash)" -ForegroundColor Green
    } else {
        Write-Host "  Verifikasi  : PERINGATAN SHA-256 berbeda!" -ForegroundColor Yellow
    }
}

# === Action 2: Restore ===
function Invoke-RestoreSingle($vm) {
    $dev = $vm.Device
    Write-Host ("`n=== RESTORE KE VM {0} ({1} | {2}) ===" -f $vm.Index, $vm.Name, $dev) -ForegroundColor Cyan
    $folders = @(Get-ChildItem -Path $BackupRoot -Directory | Where-Object {
        Test-Path (Join-Path $_.FullName "_LINE_COCOS_PREF_KEY.xml")
    } | Sort-Object LastWriteTime -Descending)

    if ($folders.Count -eq 0) {
        Write-Host "Belum ada folder backup di $BackupRoot" -ForegroundColor Yellow
        return
    }

    for ($i = 0; $i -lt $folders.Count; $i++) {
        Write-Host ("  [{0}] {1}  ({2})" -f ($i + 1), $folders[$i].Name, $folders[$i].LastWriteTime.ToString("yyyy-MM-dd HH:mm"))
    }
    $pick = Read-Host "`nPilih nomor backup (0 untuk batal)"
    if ($pick -notmatch '^\d+$') { return }
    $idx = [int]$pick
    if ($idx -lt 1 -or $idx -gt $folders.Count) { return }

    $chosen = $folders[$idx - 1]
    $srcWin = Join-Path $chosen.FullName "_LINE_COCOS_PREF_KEY.xml"
    $tmpRemote = "/sdcard/_tmp_line_cocos_restore.xml"

    Invoke-Adb $dev @("shell", "am force-stop $GamePkg") | Out-Null
    Start-Sleep -Seconds 1

    $owner = (Invoke-Adb $dev @("shell", "su -c 'stat -c %u:%g /data/data/$GamePkg/shared_prefs'") | Out-String).Trim()
    if ([string]::IsNullOrWhiteSpace($owner)) { $owner = "u0_a51:u0_a51" }

    Invoke-Adb $dev @("push", $srcWin, $tmpRemote) | Out-Null
    Invoke-Adb $dev @("shell", "su -c 'cp $tmpRemote $PrefSrc && chown $owner $PrefSrc && chmod 660 $PrefSrc'") | Out-Null
    Invoke-Adb $dev @("shell", "rm -f $tmpRemote") | Out-Null

    $srcHash = (Get-FileHash -Path $srcWin -Algorithm SHA256).Hash.ToLower()
    $dstHashLine = (Invoke-Adb $dev @("shell", "su -c 'sha256sum $PrefSrc'") | Out-String).Trim()
    $dstHash = ($dstHashLine -split '\s+')[0].ToLower()

    if ($srcHash -eq $dstHash) {
        Write-Host "[BERHASIL] '$($chosen.Name)' di-restore ke VM $($vm.Index) (SHA-256 cocok)!" -ForegroundColor Green
    } else {
        Write-Host "[PERINGATAN] SHA-256 tidak cocok!" -ForegroundColor Yellow
    }

    $launch = Read-Host "Buka LINE Rangers di VM $($vm.Index) sekarang? (y/n)"
    if ($launch -eq "y" -or $launch -eq "Y") {
        Invoke-Adb $dev @("shell", "monkey -p $GamePkg -c android.intent.category.LAUNCHER 1") | Out-Null
    }
}

# === Action 3: Parallel Claim 7D + Gift Box ===
function Invoke-Claim7DParallel($targets) {
    Write-Host "`n=== AUTO CLAIM 7D ATTENDANCE + GIFT BOX ===" -ForegroundColor Cyan
    Write-Host ("Menjalankan pada {0} emulator secara paralel..." -f $targets.Count) -ForegroundColor Yellow

    $worker = {
        param($adb, $dev, $vmIdx, $shotDir)
        Add-Type -AssemblyName System.Drawing
        function T($x, $y, $ms) { & $adb -s $dev shell input tap $x $y 2>$null | Out-Null; Start-Sleep -Milliseconds $ms }

        Write-Output "[VM $vmIdx] 1) Membuka menu 7D..."
        T 2160 315 3000

        $cap = Join-Path $shotDir ("_tmp_7d_vm{0}.png" -f $vmIdx)
        & $adb -s $dev shell screencap -p /sdcard/_lr_7d.png 2>$null | Out-Null
        & $adb -s $dev pull /sdcard/_lr_7d.png $cap 2>$null | Out-Null

        $img = [System.Drawing.Bitmap]::FromFile($cap)
        $xs = @(830, 990, 1150, 1310, 1470, 1630, 1790)
        $bestDay = -1; $bestScore = -999.0
        for ($i = 0; $i -lt $xs.Length; $i++) {
            $cx = $xs[$i]; $cy = 885; $sR = 0.0; $sB = 0.0; $n = 0
            for ($dx = -25; $dx -le 25; $dx += 5) {
                for ($dy = -25; $dy -le 25; $dy += 5) {
                    $c = $img.GetPixel($cx + $dx, $cy + $dy)
                    $sR += $c.R; $sB += $c.B; $n++
                }
            }
            $score = ($sB - $sR) / $n
            if ($score -gt $bestScore) { $bestScore = $score; $bestDay = $i + 1 }
        }
        $img.Dispose()
        Remove-Item $cap -Force -ErrorAction SilentlyContinue

        if ($bestScore -ge 45.0) {
            $tx = $xs[$bestDay - 1]
            Write-Output ("[VM {0}] 2) Klaim Day {1} (score={2:N1}) di ({3}, 895)..." -f $vmIdx, $bestDay, $bestScore, $tx)
            T $tx 895 2000
            T 1170 815 1500
        } else {
            Write-Output "[VM $vmIdx] 2) Tidak ada Day menyala (sudah diklaim)."
        }

        Write-Output "[VM $vmIdx] 3) Tutup 7D & buka Gift Box -> ACCEPT ALL..."
        T 1890 80 2000
        T 1750 955 3000
        T 1630 930 2000
        T 1170 725 1500
        T 1815 75 1500
        Write-Output "[VM $vmIdx] SELESAI!"
    }

    $jobs = @()
    foreach ($vm in $targets) {
        $jobs += Start-Job -ScriptBlock $worker -ArgumentList $AdbPath, $vm.Device, $vm.Index, $ShotDir
    }
    Wait-Job -Job $jobs | Out-Null
    foreach ($j in $jobs) {
        Receive-Job -Job $j | ForEach-Object { Write-Host $_ -ForegroundColor Green }
        Remove-Job -Job $j
    }
}

# === Action 4: Parallel Gacha 1x Tiket ===
function Invoke-Gacha1xParallel($targets) {
    Write-Host "`n=== AUTO GACHA 1X TIKET (PARALEL) ===" -ForegroundColor Cyan
    Write-Host ("Menjalankan Gacha 1x pada {0} emulator..." -f $targets.Count) -ForegroundColor Yellow

    $ts = Get-Date -Format "yyyyMMdd_HHmmss"
    $worker = {
        param($adb, $dev, $vmIdx, $shotDir, $stamp)
        function T($x, $y, $ms) { & $adb -s $dev shell input tap $x $y 2>$null | Out-Null; Start-Sleep -Milliseconds $ms }

        Write-Output "[VM $vmIdx] Membuka GACHA -> 1x Tiket -> OK -> Skip animasi..."
        T 1540 210 3000
        T 745 905 2000
        T 1320 815 4000
        T 2100 990 3000

        $outPng = Join-Path $shotDir ("gacha_1x_VM{0}_{1}.png" -f $vmIdx, $stamp)
        & $adb -s $dev shell screencap -p /sdcard/_lr_gacha.png 2>$null | Out-Null
        & $adb -s $dev pull /sdcard/_lr_gacha.png $outPng 2>$null | Out-Null
        Write-Output "[VM $vmIdx] Hasil tersimpan: $outPng"
    }

    $jobs = @()
    foreach ($vm in $targets) {
        $jobs += Start-Job -ScriptBlock $worker -ArgumentList $AdbPath, $vm.Device, $vm.Index, $ShotDir, $ts
    }
    Wait-Job -Job $jobs | Out-Null
    $savedFiles = @()
    foreach ($j in $jobs) {
        Receive-Job -Job $j | ForEach-Object {
            Write-Host $_ -ForegroundColor Green
            if ($_ -match 'Hasil tersimpan:\s*(.+)$') { $savedFiles += $Matches[1].Trim() }
        }
        Remove-Job -Job $j
    }

    if ($savedFiles.Count -gt 0) {
        $openImg = Read-Host "Buka semua gambar hasil Gacha sekarang? (y/n)"
        if ($openImg -eq "y" -or $openImg -eq "Y") {
            foreach ($f in $savedFiles) { Start-Process $f }
        }
        $doBackup = Read-Host "Langsung backup _LINE_COCOS_PREF_KEY.xml sekarang? (y/n)"
        if ($doBackup -eq "y" -or $doBackup -eq "Y") {
            foreach ($vm in $targets) { Invoke-BackupSingle $vm "" }
        }
    }
}

# === Action 6: Status ===
function Show-Status {
    Write-Host "`n=== STATUS SEMUA EMULATOR MUMU ===" -ForegroundColor Cyan
    $allVMs = @(Get-AllMuMuVMs)
    foreach ($vm in $allVMs) {
        $stateText = if ($vm.Running) { "AKTIF ($($vm.Device))" } else { "MATI" }
        $color = if ($vm.Running) { "Green" } else { "DarkGray" }
        Write-Host ("  VM {0} | {1,-16} | Android {2,-4} | {3}" -f $vm.Index, $vm.Name, $vm.AndroidVersion, $stateText) -ForegroundColor $color
        if ($vm.Running -and $vm.Device) {
            if (-not (Connect-AdbDevice $vm.Device)) {
                Write-Host "         -> ADB TIDAK TERSAMBUNG (emulator belum selesai booting?)" -ForegroundColor Yellow
                continue
            }
            $vpn = (Invoke-Adb $vm.Device @("shell", "ip addr show tun0 2>/dev/null") | Select-String "inet " | Out-String).Trim()
            $vpnTxt = if ($vpn) { "VPN AKTIF" } else { "VPN MATI" }
            $rootId = (Invoke-Adb $vm.Device @("shell", "su -c id 2>/dev/null") | Out-String).Trim()
            $rootTxt = if ($rootId -match "uid=0") { "ROOT ON" } else { "ROOT OFF" }
            Write-Host ("         -> {0} | {1}" -f $vpnTxt, $rootTxt) -ForegroundColor Gray
        }
    }
    $bCount = @(Get-ChildItem -Path $BackupRoot -Directory -ErrorAction SilentlyContinue | Where-Object { Test-Path (Join-Path $_.FullName "_LINE_COCOS_PREF_KEY.xml") }).Count
    Write-Host "`nTotal Backup di MuMuSharedFolder\Download: $bCount" -ForegroundColor Cyan
}

# === Action 7: Setup Dual-VM (Clone VM 1 -> VM 2 + Optimize for 2-VM) ===
function Setup-DualVM {
    Write-Host "`n=== SIAPKAN 2 EMULATOR ANDROID 12 (MODE DUAL-VM RINGAN) ===" -ForegroundColor Cyan
    $a12 = @(Get-AllMuMuVMs | Where-Object { $_.AndroidVersion -like "12*" })
    if ($a12.Count -eq 0) {
        Write-Host "[ERROR] Tidak ditemukan instance Android 12." -ForegroundColor Red
        return
    }
    $srcVm = $a12[0]
    if ($a12.Count -lt 2) {
        Write-Host ("Meng-clone VM {0} ({1}) agar tidak perlu download ulang LINE Rangers..." -f $srcVm.Index, $srcVm.Name) -ForegroundColor Yellow
        if ($srcVm.Running) {
            Write-Host "Mematikan VM $($srcVm.Index) sebentar agar clone bersih..." -ForegroundColor Gray
            & $MgrPath control -v $srcVm.Index shutdown | Out-Null
            Start-Sleep -Seconds 5
        }
        & $MgrPath clone -v $srcVm.Index -n 1 | Out-Null
        Start-Sleep -Seconds 3
        $a12 = @(Get-AllMuMuVMs | Where-Object { $_.AndroidVersion -like "12*" })
        if ($a12.Count -ge 2) {
            & $MgrPath rename -v $a12[1].Index -n "Android 12 #2" | Out-Null
        }
    }

    $pair = @($a12 | Select-Object -First 2)
    Write-Host "Menerapkan profil Dual-VM Ringan (2 Core, 4 GB RAM, 30 FPS, VRAM dis) ke 2 emulator..." -ForegroundColor Gray
    foreach ($vm in $pair) {
        & $MgrPath setting -v $vm.Index `
            -k performance_mode -val custom `
            -k performance_cpu.custom -val 2 `
            -k performance_mem.custom -val 4 `
            -k renderer_mode -val vk `
            -k renderer_strategy -val dis `
            -k force_discrete_graphics -val true `
            -k max_frame_rate -val 30 `
            -k dynamic_adjust_frame_rate -val true `
            -k dynamic_low_frame_rate_limit -val 15 `
            -k root_permission -val true | Out-Null
        Write-Host ("  VM {0} ({1}) -> 2 Core / 4 GB / 30 FPS / VRAM hemat" -f $vm.Index, $vm.Name) -ForegroundColor Green
    }

    $idxList = ($pair | ForEach-Object { $_.Index }) -join ","
    Write-Host "Menyalakan kedua emulator ($idxList)..." -ForegroundColor Cyan
    & $MgrPath control -v $idxList launch | Out-Null
    Write-Host "[SELESAI] Kedua emulator sedang dinyalakan! Tunggu ~15 detik lalu cek Status [6]." -ForegroundColor Green
}

# === Action 8: Launch All Android 12 ===
function Launch-AllAndroid12 {
    $a12 = @(Get-AllMuMuVMs | Where-Object { $_.AndroidVersion -like "12*" })
    if ($a12.Count -eq 0) { Write-Host "Tidak ada VM Android 12." -ForegroundColor Yellow; return }
    $idxList = ($a12 | ForEach-Object { $_.Index }) -join ","
    Write-Host "Menyalakan semua emulator Android 12 (VM: $idxList)..." -ForegroundColor Cyan
    & $MgrPath control -v $idxList launch | Out-Null
}

# === Action 9: Reset Data + Guest Login ===
# Urutan resetnya persis cara manual: folder Storage/Android/data/<pkg>
# di-rename dulu (aset unduhan selamat), data aplikasi dihapus (pm clear),
# folder di-rename balik, baru game dibuka dan guest login otomatis.
function Test-RemoteDir([string]$dev, [string]$path) {
    $out = (Invoke-Adb $dev @("shell", "su -c '[ -d $path ] && echo YES || echo NO'") | Out-String).Trim()
    return ($out -match "YES")
}

function Move-RemoteDir([string]$dev, [string]$src, [string]$dst) {
    Invoke-Adb $dev @("shell", "su -c 'mv $src $dst'") | Out-Null
    Start-Sleep -Milliseconds 500
    return ((Test-RemoteDir $dev $dst) -and (-not (Test-RemoteDir $dev $src)))
}

function Get-PixelSafe($img, [int]$x, [int]$y) {
    if ($x -lt 0 -or $y -lt 0 -or $x -ge $img.Width -or $y -ge $img.Height) { return $null }
    return $img.GetPixel($x, $y)
}

function Test-GreenBtn($c) { return ($null -ne $c -and $c.G -gt 150 -and $c.R -lt 80 -and $c.B -lt 120) }
function Test-CyanBtn($c)  { return ($null -ne $c -and $c.G -gt 140 -and $c.B -gt 140 -and $c.R -lt 80) }
function Test-BlueBtn($c)  { return ($null -ne $c -and $c.B -gt 180 -and $c.R -lt 80) }

# Kenali layar dari titik warna yang diukur di screenshot repo (2340x1080,
# Terms portrait 1080x2340). Urutan cek penting: tombol OK hijau bahasa,
# nickname, dan download posisinya berdekatan, dibedakan titik probenya.
function Get-ScreenState($img) {
    if ($img.Width -lt $img.Height) {
        if (Test-GreenBtn (Get-PixelSafe $img 100 100)) { return "terms" }
        return "unknown"
    }
    if ((Test-GreenBtn (Get-PixelSafe $img 1540 930)) -and (Test-CyanBtn (Get-PixelSafe $img 1280 930))) { return "download" }
    if (Test-GreenBtn (Get-PixelSafe $img 1050 885)) { return "language" }
    if ((Test-GreenBtn (Get-PixelSafe $img 1210 785)) -and (Test-CyanBtn (Get-PixelSafe $img 900 815))) { return "guestconfirm" }
    if (Test-GreenBtn (Get-PixelSafe $img 1050 785)) { return "nickname" }
    if ((Test-GreenBtn (Get-PixelSafe $img 700 720)) -and (Test-BlueBtn (Get-PixelSafe $img 1600 720))) { return "login" }
    $dlg = Get-PixelSafe $img 500 612
    $bg  = Get-PixelSafe $img 200 200
    if ($null -ne $dlg -and $null -ne $bg -and
        $dlg.R -ge 40 -and $dlg.R -le 90 -and
        [Math]::Abs($dlg.R - $dlg.G) -lt 12 -and [Math]::Abs($dlg.R - $dlg.B) -lt 12 -and
        $bg.R -lt 20 -and $bg.G -lt 20 -and $bg.B -lt 20) { return "storage" }
    return "unknown"
}

function Invoke-GuestLoginFlow($vm) {
    $dev = $vm.Device
    $tmpShot = Join-Path $ShotDir ("_tmp_reset_vm{0}.png" -f $vm.Index)
    $stamp = Get-Date -Format "yyyyMMdd_HHmmss"
    $attempts = @{}
    $maxAttempts = @{ storage = 3; login = 3; guestconfirm = 3; terms = 2; language = 3; download = 3; nickname = 4 }
    $nicknameDone = $false
    $unknownStreak = 0
    $lastState = "unknown"
    $deadline = (Get-Date).AddSeconds(240)

    Write-Host "  Guest login otomatis (pantau layar, maks 4 menit)..." -ForegroundColor Cyan
    while ((Get-Date) -lt $deadline) {
        Save-Screen $dev $tmpShot
        if (-not (Test-Path $tmpShot)) { Start-Sleep -Seconds 3; continue }
        try {
            $img = [System.Drawing.Bitmap]::FromFile($tmpShot)
            try { $state = Get-ScreenState $img } finally { $img.Dispose() }
        } catch {
            # Screenshot rusak/terpotong bukan alasan menghentikan alur,
            # tunggu sebentar lalu tangkap ulang.
            Start-Sleep -Seconds 2
            continue
        }

        if ($state -eq "unknown") {
            $unknownStreak++
            # Sesudah nickname, layar berikutnya tutorial: tidak dikenal
            # beberapa kali berturut-turut berarti alur login selesai.
            if ($nicknameDone -and $unknownStreak -ge 6) {
                $finalShot = Join-Path $ShotDir ("resetguest_VM{0}_{1}_final.png" -f $vm.Index, $stamp)
                Copy-Item $tmpShot $finalShot -Force
                Write-Host "[BERHASIL] Guest login selesai, game sudah masuk layar sesudah nickname." -ForegroundColor Green
                Write-Host "  Screenshot akhir: $finalShot" -ForegroundColor Green
                return $true
            }
            Start-Sleep -Milliseconds 2500
            continue
        }
        $unknownStreak = 0
        $lastState = $state
        if (-not $attempts.ContainsKey($state)) { $attempts[$state] = 0 }
        $attempts[$state]++
        if ($attempts[$state] -gt $maxAttempts[$state]) { break }

        switch ($state) {
            "storage" {
                Write-Host "  Layar popup storage terms -> OK" -ForegroundColor Gray
                Tap $dev 1780 612 3000
            }
            "login" {
                Write-Host "  Layar login -> GUEST Login" -ForegroundColor Gray
                Tap $dev 1170 965 2500
            }
            "guestconfirm" {
                Write-Host "  Konfirmasi guest -> Log in" -ForegroundColor Gray
                Tap $dev 1320 815 4000
            }
            "terms" {
                Write-Host "  Terms portrait -> centang 3 kotak -> Agree" -ForegroundColor Gray
                Tap $dev 1002 395 900
                Tap $dev 1002 782 900
                Tap $dev 1002 978 900
                Tap $dev 415 1168 4000
            }
            "language" {
                Write-Host "  Pilih bahasa (English) -> OK" -ForegroundColor Gray
                Tap $dev 1170 845 4000
            }
            "download" {
                Write-Host "  Dialog Download New Data -> OK (High-Speed Download & Play)" -ForegroundColor Gray
                Tap $dev 1660 930 5000
            }
            "nickname" {
                Write-Host "  Set Nickname / konfirmasi -> OK" -ForegroundColor Gray
                Tap $dev 1170 815 3000
                $nicknameDone = $true
            }
        }
    }

    $failShot = Join-Path $ShotDir ("resetguest_VM{0}_{1}_gagal_{2}.png" -f $vm.Index, $stamp, $lastState)
    if (Test-Path $tmpShot) { Copy-Item $tmpShot $failShot -Force }
    Write-Host "[GAGAL] Guest login berhenti di layar '$lastState'. Screenshot: $failShot" -ForegroundColor Red
    if ($lastState -eq "login") {
        Write-Host "  Tombol GUEST tidak muncul biasanya karena VPN mati. Nyalakan VPN lalu jalankan menu 9 lagi (resetnya aman diulang)." -ForegroundColor Yellow
    }
    return $false
}

function Invoke-ResetGuestSingle($vm) {
    $dev = $vm.Device
    Write-Host ("`n=== RESET DATA + GUEST LOGIN VM {0} ({1} | {2}) ===" -f $vm.Index, $vm.Name, $dev) -ForegroundColor Cyan
    Write-Host "  1) Rename $ExtData -> ..._bak_reset (aset unduhan disimpan)" -ForegroundColor Gray
    Write-Host "  2) Hapus data aplikasi (pm clear $GamePkg)" -ForegroundColor Gray
    Write-Host "  3) Rename folder balik, buka game, guest login otomatis" -ForegroundColor Gray
    Write-Host "  PERINGATAN: akun yang sedang login di VM ini hilang kalau belum dibackup (menu 1)." -ForegroundColor Yellow
    if (-not (Connect-AdbDevice $dev)) {
        Write-Host "[GAGAL] adb tidak bisa menyambung ke $dev, reset tidak dijalankan. Pastikan emulator selesai booting." -ForegroundColor Red
        return
    }
    $vpn = (Invoke-Adb $dev @("shell", "ip addr show tun0 2>/dev/null") | Select-String "inet " | Out-String).Trim()
    if (-not $vpn) {
        Write-Host "  VPN MATI: tombol GUEST Login kemungkinan tidak muncul di layar login." -ForegroundColor Yellow
    }
    if (-not $Yes) {
        $confirm = Read-Host "Ketik RESET untuk lanjut (selain itu batal)"
        if ($confirm -ne "RESET") { Write-Host "Dibatalkan." -ForegroundColor Yellow; return }
    }

    Invoke-Adb $dev @("shell", "am force-stop $GamePkg") | Out-Null
    Start-Sleep -Seconds 1

    $extExists = Test-RemoteDir $dev $ExtData
    $bakExists = Test-RemoteDir $dev $ExtDataBak
    if ($extExists -and $bakExists) {
        Write-Host "[GAGAL] Folder asli DAN folder _bak_reset sama-sama ada. Tidak disentuh, cek manual dulu mana aset yang benar." -ForegroundColor Red
        return
    }

    $preserved = $false
    if ($extExists) {
        Write-Host "  Rename folder data eksternal..." -ForegroundColor Gray
        if (-not (Move-RemoteDir $dev $ExtData $ExtDataBak)) {
            Write-Host "[GAGAL] Rename folder eksternal gagal, data aplikasi TIDAK dihapus." -ForegroundColor Red
            return
        }
        $preserved = $true
    } elseif ($bakExists) {
        Write-Host "  Folder _bak_reset sudah ada (sisa proses sebelumnya), dipakai sebagai aset tersimpan." -ForegroundColor Yellow
        $preserved = $true
    } else {
        Write-Host "  Folder data eksternal tidak ada, aset akan diunduh ulang oleh game." -ForegroundColor Yellow
    }

    $clearOk = $false
    try {
        Write-Host "  Hapus data aplikasi (pm clear)..." -ForegroundColor Gray
        $clearOut = (Invoke-Adb $dev @("shell", "pm clear $GamePkg") | Out-String).Trim()
        $clearOk = ($clearOut -match "Success")
        Write-Host "  Hasil pm clear: $clearOut" -ForegroundColor Gray
    } catch {
        Write-Host "[ERROR] pm clear: $_" -ForegroundColor Red
    }

    if ($preserved) {
        Write-Host "  Rename folder data eksternal balik..." -ForegroundColor Gray
        if (Test-RemoteDir $dev $ExtData) {
            # pm clear kadang membuat ulang folder kosong. Hanya folder
            # kosong yang boleh disingkirkan, isi tidak pernah ditimpa.
            $extContents = (Invoke-Adb $dev @("shell", "su -c 'ls -A $ExtData'") | Out-String).Trim()
            if ([string]::IsNullOrWhiteSpace($extContents)) {
                Invoke-Adb $dev @("shell", "su -c 'rmdir $ExtData'") | Out-Null
            } else {
                Write-Host "[GAGAL] Folder eksternal baru terisi lagi sesudah pm clear, folder _bak_reset TIDAK ditimpa. Gabungkan manual." -ForegroundColor Red
                return
            }
        }
        if (-not (Move-RemoteDir $dev $ExtDataBak $ExtData)) {
            Write-Host "[GAGAL] Rename balik gagal. Aset masih aman di $ExtDataBak, rename manual ke nama aslinya." -ForegroundColor Red
            return
        }
    }

    if (-not $clearOk) {
        Write-Host "[GAGAL] Data aplikasi tidak terhapus, guest login tidak dilanjutkan." -ForegroundColor Red
        return
    }

    $prefGone = (Invoke-Adb $dev @("shell", "su -c '[ -e $PrefSrc ] && echo ADA || echo HILANG'") | Out-String).Trim()
    if ($prefGone -match "ADA") {
        Write-Host "[PERINGATAN] File sesi akun lama masih ada sesudah pm clear, cek manual sebelum lanjut." -ForegroundColor Yellow
        return
    }
    Write-Host "[BERHASIL] Data aplikasi bersih, aset eksternal utuh. Membuka game..." -ForegroundColor Green
    Invoke-Adb $dev @("shell", "monkey -p $GamePkg -c android.intent.category.LAUNCHER 1") | Out-Null
    Start-Sleep -Seconds 8
    Invoke-GuestLoginFlow $vm | Out-Null
}

# === Entry Point ===
if ($Action -ne "menu") {
    switch ($Action) {
        "backup"    { foreach ($vm in (Select-TargetVMs -AllowAll)) { Invoke-BackupSingle $vm $CharName } }
        "restore"   { $t = Select-TargetVMs; Invoke-RestoreSingle $t[0] }
        "claim7d"   { Invoke-Claim7DParallel (Select-TargetVMs -AllowAll) }
        "gacha1x"   { Invoke-Gacha1xParallel (Select-TargetVMs -AllowAll) }
        "capture"   { $t = Select-TargetVMs; & (Join-Path $StudyRoot "auto_capture.ps1") -Device $t[0].Device }
        "status"    { Show-Status }
        "setup2vm"  { Setup-DualVM }
        "launchall" { Launch-AllAndroid12 }
        "resetguest" { foreach ($vm in (Select-TargetVMs -AllowAll)) { Invoke-ResetGuestSingle $vm } }
    }
    exit 0
}

while ($true) {
    $runningNow = @(Get-AllMuMuVMs | Where-Object { $_.Running })
    Write-Host "`n======================================================" -ForegroundColor DarkCyan
    Write-Host "   LINE RANGERS TOOLKIT (Single & Dual-VM Paralel)"    -ForegroundColor Cyan
    Write-Host ("   Emulator Aktif: {0}" -f $runningNow.Count)            -ForegroundColor Gray
    Write-Host "======================================================" -ForegroundColor DarkCyan
    Write-Host "  [1] Backup Akun (_LINE_COCOS_PREF_KEY.xml -> 5-char Crypto)"
    Write-Host "  [2] Restore Akun dari Backup"
    Write-Host "  [3] Auto Claim 7D Attendance + Gift Box (1 atau 2+ VM Paralel)"
    Write-Host "  [4] Auto Gacha 1x Tiket + Screenshot (1 atau 2+ VM Paralel)"
    Write-Host "  [5] Auto-Capture Screenshot (Rekam Anti-Duplikat)"
    Write-Host "  [6] Cek Status Semua Emulator, VPN & Root"
    Write-Host "  [7] Siapkan / Clone Emulator ke-2 (Profil Dual-VM Ringan)"
    Write-Host "  [8] Nyalakan Semua Emulator Android 12 Sekaligus"
    Write-Host "  [9] Reset Data + Guest Login (rename Android/data, hapus data, rename balik)"
    Write-Host "  [0] Keluar"
    Write-Host "======================================================" -ForegroundColor DarkCyan

    $choice = Read-Host "Pilih menu (0-9)"
    try {
        switch ($choice) {
            "1" { foreach ($vm in (Select-TargetVMs -AllowAll)) { Invoke-BackupSingle $vm "" } }
            "2" { $t = Select-TargetVMs; Invoke-RestoreSingle $t[0] }
            "3" { Invoke-Claim7DParallel (Select-TargetVMs -AllowAll) }
            "4" { Invoke-Gacha1xParallel (Select-TargetVMs -AllowAll) }
            "5" { $t = Select-TargetVMs; & (Join-Path $StudyRoot "auto_capture.ps1") -Device $t[0].Device }
            "6" { Show-Status }
            "7" { Setup-DualVM }
            "8" { Launch-AllAndroid12 }
            "9" { foreach ($vm in (Select-TargetVMs -AllowAll)) { Invoke-ResetGuestSingle $vm } }
            "0" { Write-Host "Sampai jumpa!" -ForegroundColor Cyan; break }
            default { Write-Host "Pilihan tidak valid." -ForegroundColor Yellow }
        }
    } catch {
        Write-Host "[ERROR] $_" -ForegroundColor Red
    }
    if ($choice -eq "0") { break }
}
