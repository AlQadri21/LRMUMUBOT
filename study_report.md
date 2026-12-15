# LINE Rangers — Dokumentasi Studi & Peta UI (`2340×1080`)

- **Game**: LINE Rangers (`com.linecorp.LGRGS`) — Versi `12.4.4` (Event: *My Hero Academia* Collab / *Rangers Pass Season 65* / *12th Anniversary*)
- **Emulator**: MuMu Player 15 Engine **Android 12** (`127.0.0.1:16416`), Resolusi `1080×2340` Portrait / `2340×1080` Landscape (`400 DPI`), Root ON
- **Folder Proyek**: `C:\Users\PERSONAL\.gemini\antigravity\scratch\line-rangers-study`
- **Script Auto-Capture**:
  - `run_auto_capture.bat` / `auto_capture.ps1` (langsung jalan di Windows tanpa install Python)
  - `auto_capture.py` (versi Python + Pillow)

---

## 1. Alur Masuk, Login & Tutorial Awal

| Tahap | Screenshot | Catatan Penting |
|---|---|---|
| Popup Storage Terms | `screenshots/00_launch.png` | Klik **OK** `(1780, 612)`. |
| Login tanpa VPN | `screenshots/02_screen.png` | Hanya tampil 4 opsi (LINE, Facebook, Google, Apple) — **Guest Login tersembunyi**. |
| Login dengan Proton VPN | `screenshots/03_lr_vpn_start.png` | Muncul tombol **GUEST Login** di bawah tengah `(1170, 965)`. |
| Konfirmasi Guest | `screenshots/04_guest_click.png` | Klik **Log in** `(1320, 815)`. |
| Terms of Use (Portrait) | `screenshots/05_after_guest_login.png` | Layar otomatis putar ke Portrait `1080×2340`. Centang 3 kotak di `x=1002` (`y=395, 782, 978`), klik **Agree** `(415, 1168)`. |
| Pilih Bahasa | `screenshots/06_after_terms.png` | Mendukung 6 bahasa (JP, EN, TH, KO, ZH-TW, ID). Klik **OK** `(1170, 845)`. |
| Download Data | `screenshots/08_after_dl.png` | `912.6 MB`. Pilih **High-Speed Download & Play** → **OK** `(1660, 930)` agar bisa langsung main tutorial sambil download di latar belakang. |
| Set Nickname | `screenshots/09_tutorial_start.png` | Nickname otomatis (contoh `9120b21c`) → **OK** → Konfirmasi **OK** → Setup complete **OK**. |
| Cutscene / Dialog | `screenshots/12_tut_battle_active.png` | Tombol **SKIP** selalu di kanan atas `(1875, 55)`, konfirmasi **OK** di `(1320, 725)`. |

### Reset Data + Guest Login Otomatis (Menu 9 Toolkit)

Untuk mulai akun guest baru tanpa unduh ulang aset, urutannya:

1. `am force-stop com.linecorp.LGRGS`
2. Rename `Storage/Android/data/com.linecorp.LGRGS` (`/sdcard/Android/data/com.linecorp.LGRGS`) menjadi `com.linecorp.LGRGS_bak_reset` — aset unduhan selamat dari penghapusan data.
3. Hapus data aplikasi: `pm clear com.linecorp.LGRGS` (sesi akun lama hilang, backup dulu lewat menu 1 bila akunnya mau disimpan).
4. Rename folder balik ke `com.linecorp.LGRGS`.
5. Buka game, lalu guest login otomatis: popup storage OK → GUEST Login → Log in → Terms portrait (3 centang + Agree) → bahasa OK → dialog download OK bila muncul → Set Nickname OK. Layar dikenali dari titik warna screenshot referensi, bukan tap buta berurutan; berhenti sesudah nickname (masuk tutorial) dengan screenshot akhir di `screenshots/resetguest_*.png`.

Pengaman: folder asli dan `_bak_reset` sama-sama ada = berhenti tanpa menyentuh apa pun; `_bak_reset` saja yang ada = sisa proses sebelumnya, dipakai sebagai aset tersimpan; folder kosong yang dibuat ulang `pm clear` disingkirkan sebelum rename balik, folder terisi tidak pernah ditimpa. VPN harus aktif agar tombol GUEST Login muncul. CLI: `lr_toolkit.ps1 -Action resetguest` (tambah `-Yes` untuk melewati konfirmasi ketik `RESET`).

---

## 2. Mekanisme Battle (`2340×1080`)

Screenshot referensi: `screenshots/14_after_skip.png`, `24_tut_after_lv3.png`, `25_tut_progress.png`, `39_stage1_result.png`, `75_stage1_run2.png`.

### Tata Letak HUD Battle
- **Kiri Atas**: Slot Battle Items aktif (contoh: **Meteor** di `(185, 90)`).
- **Kanan Atas**: Counter Mineral (`current / max`, contoh `1300/1300`) dan tombol **Pause** `(2160, 80)`.
- **Bar Bawah**:
  - **MISSILE**: `(495, 940)` — menembakkan roket ke musuh saat penuh. **Mekanik penting**: mengetuk tombol Missile berulang kali mempercepat pengisian gauge (`26_tut_after_missile.png`).
  - **5 Slot Ranger**: `x = 765, 965, 1170, 1370, 1575` pada `y = 945`. Menampilkan bintang/evolusi, elemen (Fire, Water, Wood, Light, Dark), biaya Mineral, dan cooldown bar.
  - **Upgrade Mineral**: `(1825, 940)` — meningkatkan kecepatan regenerasi & kapasitas maksimum Mineral (Lv.1 → Lv.2 → Lv.3 dst.). Penting saat biaya deploy Ranger 8★ (misal `1380`) melebihi batas awal Mineral Lv.1 (`1300`).
- **Sistem Elemen**: *Light* dan *Dark* saling memberikan ekstra damage besar (`69_post_restart.png`).

### Main Stage & Persiapan Stage
- **Map Main Stage** (`34_main_stage_map.png`, `72_stage_choice.png`): Area 1 adalah **Valley of Wind**. Tab tingkat kesulitan di kiri bawah: **NORMAL**, **HARD**, **EXTREME**.
- **Stage 1 vs Stage 2** (`72_stage_choice.png`): Setelah Stage 1 selesai dan tutorial Gacha beres, **Stage 1** (`1395, 650`) dan **Stage 2** (`1170, 560`) sama-sama terbuka.
- **Layar Prep Stage 1** (`74_stage1_prep2.png`):
  - **Team 1** (5 slot aktif + 5 slot Team B saat terbuka).
  - **4 Battle Items**: Meteor (`1000` Coin), Blizzard (`700` Coin), Tornado (`700` Coin), Invincible (`500` Coin).
  - **START (x1 Feather)**: `(1170, 950)`.

---

## 3. Event 7D (New Players) — Attendance 7 Hari & Gift Box

Screenshot referensi: `screenshots/90_7d_test2.png`, `91_7d_claimed.png`, `92_giftbox.png`, `93_giftbox_accepted.png`.

### Cara Membuka & Alur Klaim Harian
1. Dari **Main Lobby**, klik ikon **7D** di sisi kanan `(2160, 315)`.
2. Di bagian bawah jendela **NEW PLAYERS**, terdapat baris **Attendance (Day 1 – Day 7)** yang terbuka **1 slot per hari** selama 7 hari:

| Hari | Hadiah | Koordinat (`2340×1080`) |
|---|---|---|
| **Day 1** | 5 Gacha Tickets | `(830, 895)` |
| **Day 2** | 5 Gacha Tickets | `(990, 895)` |
| **Day 3** | 10 Gacha Tickets | `(1150, 895)` |
| **Day 4** | 10 Gacha Tickets | `(1310, 895)` |
| **Day 5** | 10 Gacha Tickets | `(1470, 895)` |
| **Day 6** | 10 Gacha Tickets | `(1630, 895)` |
| **Day 7** | 15 Gacha Tickets | `(1790, 895)` |
| **Total 7 Hari** | **65 Gacha Tickets** | Jarak konstan **Δx = 160 px**, semua di `y = 895` |

- **Ciri Visual Slot Siap Klaim**: Ikon tiket berwarna **biru cerah dengan aura cahaya kuning** di belakangnya. Slot hari berikutnya masih pudar/abu-abu.
- **Pop-up Konfirmasi**: Muncul *"You got rewards. Check your Gift Box!"* → klik **OK** `(1170, 815)`.
- **Tutup 7D**: Klik **X** `(1890, 80)`.
- **Ambil di Gift Box**:
  - Klik **GIFTBOX** di bar bawah Lobby `(1750, 955)`.
  - Tab: **GIFT** | **FRIENDSHIP POINTS** (kapasitas `200`, masa simpan 30 hari).
  - Klik **ACCEPT** pada baris hadiah (`(1675, 515)`) atau **ACCEPT ALL** `(1630, 930)` → konfirmasi **OK** `(1170, 725)`.

---

## 4. Ringkasan Seluruh Menu Utama Lobby (`82_lobby_or_popup.png`)

### Bar Atas
- **Profile / Level** `(250, 95)` (`112_profile.png`): Menampilkan EXP & 6 jenjang level: `Level 1-99` → `Master` → `Super Master` → `Ultra Master` → `Legend` → `Super Legend`.
- **NEWS** `(455, 95)`, **BUFF** `(575, 95)` (`81_buff_event.png` — *Beginner's Bonus* mengaktifkan semua buff harian: 1.5x Gear Enhancing, 2x EXP, 2x Coins, 1.5x Treasure, 2x Ranger Combining hingga Master Level + buff Regen/Mineral -30% untuk Ranger collab), **BOOSTER** `(685, 95)`.
- **Resources (Kanan Atas)**: Feathers (`10/5`), Rubies, Coins.
- **QUEST** `(2160, 175)`: Tracker misi pemula (*Clear Main Stage*).

### Tengah Lobby
- **MAIN STAGE**: `(1170, 315)`.
- **GACHA** `(1540, 210)` (`51_gacha_screen.png`, `52_gacha_tut2.png`, `56_gacha_box.png`, `58_mileage_shop.png`):
  - Tab **RANGERS** & **GEAR**.
  - Banner: **Classic** (`1x=4 Ruby`, `5+1=20 Ruby`), **Ultra Rare** (`1x=50 Ruby`, `6+1=300 Ruby`), **Selection**.
  - **Pity / Ceiling Gauge**: 100 tarikan → *Rangers Random Box*, 200 tarikan → *Mini Gacha Selection*.
  - **Mileage Shop** `(1860, 60)`: Tukar poin Mileage untuk `★8 Leonard Box (2,000 M)`, Gacha Tickets (`1,000 M`), dll.
- **Event Collab Boss**: Kiri tengah (terbuka di `Lv.50`).

### Bar Bawah
- **MY TEAM** `(585, 955)` (`43_my_team.png`, `110_ranger_detail.png`):
  - Atur 5 Ranger via drag & drop, kapasitas `2000` Ranger, fitur `Group`, `Sort By`, `Filter`, `Sell`.
  - **Detail Ranger** (ikon `i` pada kartu, contoh `Vocalist Brown` 8★ Light Intelligence): menampilkan ATK, HP, DEF, ATK Speed, Move Speed, 2 Skill, 3 Ability, **3 Slot Gear** (Weapon, Armor, Accessory), **LEVEL UP**, **POTENTIAL UP**, dan **HYPER EVOLVE**.
- **UPGRADE** `(780, 955)` (`85_upgrade.png`): Upgrade permanen (`Lv.1/99`, biaya awal `1,000` Coin): **Production Rate**, **Max Limit**, **Missile Power** (dan lainnya saat digeser).
- **COLLECT** `(975, 955)` (`94_collect.png`): Buku koleksi (`RANGERS 13/2273`, `TOWER`, `SPECIAL`, `RECORD`) dengan bonus Ruby (`ACCEPT ALL`), `FILTER`, dan `SEARCH`.
- **SHOP** `(1170, 955)` (`95_shop.png`): Tab `RUBY`, `FEATHER`, `COIN`, `PACKAGE` (termasuk paket `FREE` harian).
- **FRIENDS** `(1365, 955)` (`96_friends.png`): Tab `FRIENDS`, `ADD`, `INVITE`. Kirim `HELP` hingga `50x/hari` untuk mengumpulkan Friend Points (`0/3,000`).
- **MISSION & PASS** `(1560, 955)` (`97_mission.png`, `99_mission_list.png`, `106_daily_mission.png`): Tab `DAILY MISSION`, `WEEKLY MISSION` (beberapa butuh `Lv.50`), `SPECIAL MISSION`, dan `PASS` (*Rangers Pass Season 65*, Lv.1–30 + Bonus Random Chests).
- **GIFTBOX** `(1750, 955)` (`92_giftbox.png`): Klaim hadiah harian & event.
- **SETTINGS** `(1905, 995)` (`109_settings.png`, `111_settings_game.png`): Tab `NOTICE`, `GAME`, `ALERT`, `ACCOUNT`.
  - Di tab **GAME**: terdapat opsi **Animation Quality (`LOW / MEDIUM / HIGH`)** — menurunkan ke `LOW` akan membuat emulator terasa jauh lebih ringan saat farming/auto.

---

## 5. Catatan Hasil Gacha Tiket 1x

- **Banner**: *My Hero Academia Anime — Izuku, Katsuki Odds UP!* (`ULTRA RARE ★7~★8`)
- **Biaya**: `5` Gacha Tickets (dari klaim Attendance Day 1)
- **Karakter yang Didapat**: **Native American JESSICA**
- **Grade**: `★7` (2 bintang bersayap)
- **Level**: `1/100`
- **Elemen**: `None`
- **Biaya Mineral**: `1040`
- **Bonus**: `+100` Mileage Points
- **Screenshot**: `screenshots/115_gacha_1x_result.png`
