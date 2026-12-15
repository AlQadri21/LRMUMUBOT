param(
    [ValidateSet("menu", "backup", "restore", "claim7d", "gacha1x", "capture", "status", "setup2vm", "launchall")]
    [string]$Action = "menu",
    [string]$CharName = "",
    [string]$Device = "",
    [switch]$AllRunning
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

function Select-TargetVMs([switch]$AllowAll) {
    $running = @(Get-RunningDevices)
    if ($running.Count -le 1 -or $AllRunning) { return $running }

    Write-Host "`nEmulator yang sedang aktif:" -ForegroundColor Cyan
    for ($i = 0; $i -lt $running.Count; $i++) {
        Write-Host ("  [{0}] VM {1} - {2} ({3})" -f ($i + 1), $running[$i].Index, $running[$i].Name, $running[$i].Device)
    }
    if ($AllowAll) {
        Write-Host ("  [A] SEMUA ({0} emulator sekaligus secara PARALEL)" -f $running.Count) -ForegroundColor Green
        $pick = Read-Host "Pilih target (1-$($running.Count) atau A untuk semua)"
        if ($pick -eq "A" -or $pick -eq "a" -or [string]::IsNullOrWhiteSpace($pick)) {
            return $running
        }
    } else {
        $pick = Read-Host "Pilih target (1-$($running.Count))"
    }
    if ($pick -match '^\d+$') {
        $idx = [int]$pick
        if ($idx -ge 1 -and $idx -le $running.Count) {
            return @($running[$idx - 1])
        }
    }
    return @($running[0])
}

function Invoke-Adb([string]$dev, [string[]]$adbArgs) {
    $allArgs = @("-s", $dev) + $adbArgs
    return & $AdbPath @allArgs
}

function Tap([string]$dev, [int]$x, [int]$y, [int]$waitMs = 1500) {
    Invoke-Adb $dev @("shell", "input", "tap", "$x", "$y") | Out-Null
    if ($waitMs -gt 0) { Start-Sleep -Milliseconds $waitMs }
}

function Save-Screen([string]$dev, [string]$localPath) {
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
        function T($x, $y, $ms) { & $adb -s $dev shell input tap $x $y | Out-Null; Start-Sleep -Milliseconds $ms }

        Write-Output "[VM $vmIdx] 1) Membuka menu 7D..."
        T 2160 315 3000

        $cap = Join-Path $shotDir ("_tmp_7d_vm{0}.png" -f $vmIdx)
        & $adb -s $dev shell screencap -p /sdcard/_lr_7d.png | Out-Null
        & $adb -s $dev pull /sdcard/_lr_7d.png $cap | Out-Null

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
        function T($x, $y, $ms) { & $adb -s $dev shell input tap $x $y | Out-Null; Start-Sleep -Milliseconds $ms }

        Write-Output "[VM $vmIdx] Membuka GACHA -> 1x Tiket -> OK -> Skip animasi..."
        T 1540 210 3000
        T 745 905 2000
        T 1320 815 4000
        T 2100 990 3000

        $outPng = Join-Path $shotDir ("gacha_1x_VM{0}_{1}.png" -f $vmIdx, $stamp)
        & $adb -s $dev shell screencap -p /sdcard/_lr_gacha.png | Out-Null
        & $adb -s $dev pull /sdcard/_lr_gacha.png $outPng | Out-Null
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
            $vpn = (Invoke-Adb $vm.Device @("shell", "ip addr show tun0") 2>&1 | Select-String "inet " | Out-String).Trim()
            $vpnTxt = if ($vpn) { "VPN AKTIF" } else { "VPN MATI" }
            $rootId = (Invoke-Adb $vm.Device @("shell", "su -c id") 2>&1 | Out-String).Trim()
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
    Write-Host "  [0] Keluar"
    Write-Host "======================================================" -ForegroundColor DarkCyan

    $choice = Read-Host "Pilih menu (0-8)"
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
            "0" { Write-Host "Sampai jumpa!" -ForegroundColor Cyan; break }
            default { Write-Host "Pilihan tidak valid." -ForegroundColor Yellow }
        }
    } catch {
        Write-Host "[ERROR] $_" -ForegroundColor Red
    }
    if ($choice -eq "0") { break }
}
