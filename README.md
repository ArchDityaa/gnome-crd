<p align="center">
  <img src="docs/images/banner.svg" alt="RICH LINUX — GNOME 26 Wayland di Chrome Remote Desktop" width="900">
</p>

<p align="center">
  <a href="https://github.com/ArchDityaa/gnome-crd/actions/workflows/lint.yml"><img src="https://github.com/ArchDityaa/gnome-crd/actions/workflows/lint.yml/badge.svg" alt="Lint"></a>
  <a href="https://github.com/ArchDityaa/gnome-crd/blob/main/LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="License: MIT"></a>
  <img src="https://img.shields.io/badge/runner-ubuntu--24.04%20%7C%2026.04-E95420.svg" alt="Runner: Ubuntu 24.04 and 26.04">
  <img src="https://img.shields.io/badge/session-maks%206%20jam-orange.svg" alt="Session: maks 6 jam">
  <img src="https://img.shields.io/badge/desktop-GNOME-4A86CF.svg" alt="Desktop: GNOME">
  <img src="https://img.shields.io/badge/desktop-Cinnamon-7A2ECF.svg" alt="Desktop: Cinnamon">
  <img src="https://img.shields.io/badge/access-Chrome%20Remote%20Desktop-4285F4.svg" alt="Access: Chrome Remote Desktop">
  <img src="https://img.shields.io/badge/PRs-welcome-brightgreen.svg" alt="PRs welcome">
</p>

Jalankan **desktop GNOME lengkap** di cloud, gratis — cukup copy repo ini.
Akses dari browser lewat Chrome Remote Desktop — tanpa install apa pun di komputer Anda.

> [!IMPORTANT]
> **Repo private tetap disarankan; repo publik diizinkan dengan konfirmasi
> risiko.** Workflow menampilkan URL form (token di fragmen `#`) dan kunci
> enkripsi E2E di log dan Job Summary. Di repo publik, siapa pun bisa
> membacanya — orang lain bisa mendaftarkan desktop Anda ke akun Google-nya
> dan **membajak sesi**.
> Karena itu:
>
> - Repo **private** → workflow langsung berjalan (aman).
> - Repo **publik** → hanya berjalan setelah Anda mencentang
>   **`confirm_public`** saat *Run workflow*. Window otorisasi dipangkas
>   30 → 15 menit, PIN default ditolak, dan **seluruh risiko Anda tanggung
>   sendiri**.
>
> **Fork dari repo publik tetap publik** dan tidak bisa dijadikan private —
> itu jalur publik yang sah asalkan risikonya dipahami. Untuk jalur aman,
> gunakan **Use this template → Create a new repository → Private**. Lihat
> [Visibilitas repo: private disarankan, publik dengan risiko](#visibilitas-repo-private-disarankan-publik-dengan-risiko).

[English version →](README.en.md)

> ✅ **Terverifikasi 7 November 2026:** **GNOME 26 Wayland** berjalan mulus
> lewat Chrome Remote Desktop — video **AV1 ±60 fps**, audio via PipeWire, dan
> animasi aktif. Detail, bukti, dan batasan:
> [**docs/wayland-crd.md**](docs/wayland-crd.md).

## Daftar Isi

- [Visibilitas repo: private disarankan, publik dengan risiko](#visibilitas-repo-private-disarankan-publik-dengan-risiko)
- [Cocok untuk](#cocok-untuk)
- [Alur singkat](#alur-singkat)
- [Apa yang Anda dapatkan](#apa-yang-anda-dapatkan)
- [Varian desktop](#varian-desktop)
- [GNOME 26 Wayland (terverifikasi)](#gnome-26-wayland-terverifikasi)
- [Persyaratan](#persyaratan)
- [Cara pakai (5 langkah)](#cara-pakai-5-langkah)
- [Setelah terhubung](#setelah-terhubung)
- [Batasan & catatan penting](#batasan--catatan-penting)
- [Troubleshooting singkat](#troubleshooting-singkat)
- [Struktur repo](#struktur-repo)
- [Kontribusi](#kontribusi)
- [Kredit](#kredit)
- [Pengembang](#pengembang)

---

## Visibilitas repo: private disarankan, publik dengan risiko

Saat desktop siap, workflow menjalankan form otorisasi Chrome Remote Desktop
lewat `scripts/lib/tunnel-manager.py`, yang menyalakan beberapa penyedia tunnel
secara paralel: **Cloudflare Named Tunnel** dan **Tailscale Funnel** (bila
secret milik Anda diisi), **localhost.run**, **Pinggy**, dan **Cloudflare quick
tunnel**. Setiap kandidat diverifikasi lewat DNS, HTTPS, dan `/api/health`
dengan **nonce** sebelum URL diumumkan; kandidat dengan prioritas terbaik
menjadi jalur utama, sisanya tetap hangat sebagai cadangan dengan failover
otomatis. Tanpa secret tambahan, workflow tetap jalan tanpa akun pihak ketiga.

URL form memakai **token acak 128-bit di fragmen `#`** (tidak dikirim ke server
tunnel) dan wajib dikirim sebagai header `X-CRD-Token`. Perintah `start-host`
dienkripsi **E2E di browser** (WebCrypto: PBKDF2-SHA256 120.000 iterasi +
AES-256-CBC + HMAC-SHA256) dengan **kunci E2E 16 karakter** yang ditampilkan
bersama URL; server menolak token atau kunci yang salah. Tanpa keduanya, form
mengembalikan 404/400.

URL, token, dan kunci E2E sengaja ditampilkan di **log Actions** dan **Job
Summary** agar Anda bisa membukanya. Di repo publik, semuanya bisa dibaca siapa
saja — termasuk URL bertoken dan kunci E2E. Karena itu:

| | **Repo private (disarankan)** | **Repo publik (dengan konfirmasi)** |
|---|---|---|
| Menit Actions | pakai kuota (gratis: 2.000 mnt/bulan) | **tidak terbatas** (runner publik) |
| Window otorisasi | ±30 menit | **±15 menit** |
| PIN default `123456` | boleh (tak disarankan) | **ditolak** — wajib secret `CRD_PIN` |
| URL form + kunci E2E | hanya Anda (dan collaborator) | **terbaca siapa pun** |
| Risiko pembajakan sesi | kecil | **nyata** — risiko Anda tanggung sendiri |
| Support bila dibajak | didukung | issue ditutup (`won't fix`) |

Kapan repo publik masuk akal? Bila workflow tidak bisa berjalan di repo
private Anda — kuota menit Actions habis, Actions nonaktif karena kebijakan
org, atau Anda terlanjur memakai fork (fork dari repo publik
[tidak bisa dijadikan private](https://docs.github.com/en/pull-requests/collaborating-with-pull-requests/working-with-forks/about-permissions-and-visibility-of-forks)).
Di mode publik, workflow menuntut konfirmasi eksplisit: centang
**`confirm_public`** pada form *Run workflow*, dan mitigasi otomatis aktif
(window 15 menit, PIN non-default wajib, rate-limit submit, banner risiko di
form).

> Log repo private tetap sensitif. Jangan bagikan log, artifact, atau Job
> Summary yang memuat URL form dan kunci E2E. Tutup tab form setelah selesai.

### Tunnel milik sendiri (opsional)

Ingin URL tetap dan tidak bergantung tunnel publik acak? Tambahkan secret di
**Settings → Secrets and variables → Actions**:

- **Cloudflare Named Tunnel:** `CLOUDFLARE_TUNNEL_TOKEN` dan
  `CLOUDFLARE_TUNNEL_HOSTNAME` (mis. `crd.example.com`). Buat remote-managed
  tunnel di dashboard Cloudflare dengan public hostname tersebut dan ingress
  service `http://localhost:8787`, lalu salin token tunnel-nya. DNS record
  dikelola Cloudflare; workflow mengunduh `cloudflared` dan menjalankannya
  dengan token tersebut.
- **Tailscale Funnel:** `TS_AUTHKEY`. Aktifkan HTTPS dan Funnel di tailnet
  (termasuk node attribute `funnel` di ACL), lalu isi auth key. Workflow
  memasang Tailscale bila secret ada; manager menjalankan `tailscale up`
  (`--authkey`, `--hostname`, tanpa accept-routes/DNS) + `tailscale funnel --bg
  8787`. Hostname default `crd-auth-NNNN`; set variable repo `CRD_TS_HOSTNAME`
  (label hostname, tanpa domain) untuk nama tetap. URL yang diverifikasi adalah
  `https://<hostname>.<tailnet>.ts.net`.

Opsional, variable repo `CRD_TUNNEL_PROVIDERS` mengatur provider dan urutannya,
mis. `owned,tailscale,localhost.run,pinggy,cloudflare` (alias `owned` =
Cloudflare Named). Bila secret tidak diisi, provider tersebut dilewati dan
default tetap memakai localhost.run, Pinggy, dan Cloudflare quick. Kredensial
provider tetap tidak pernah dicetak ke log manager.

### Lanjut sesi OpenCode antar-run (opsional, Cinnamon 26)

Workflow Cinnamon 26 menginstal `@opencode/cli` lewat `npm install -g` dan
dapat menyimpan state OpenCode ke repo GitHub privat
`ArchDityaa/gnome-crd-session-backup` (branch `state`) agar sesi, config,
credential provider, `~/.9router`, dan perubahan repo yang belum di-commit
tidak hilang saat runner berganti. Aktifkan dengan secret di
**Settings → Secrets and variables → Actions**:

- `SESSION_BACKUP_TOKEN` — token dengan akses baca/tulis ke repo backup privat.
- `SESSION_STATE_PASSPHRASE` — passphrase enkripsi snapshot (AES-256-CBC +
  PBKDF2 200.000 iterasi). Simpan salinan aman; tanpa passphrase ini snapshot
  tidak bisa dipulihkan.

Opsional: variable `OPENCODE_STATE_REPO` (default
`ArchDityaa/gnome-crd-session-backup`), `OPENCODE_CLI_VERSION` (pin versi npm),
`OPENCODE_SYNC_INTERVAL` (detik, default 300), `OPENCODE_SYNC_INITIAL_DELAY`
(jeda sebelum sync pertama, default 60 detik), dan `OPENCODE_SYNC_RETRY_DELAY`
(jeda retry setelah sync gagal, default 30 detik). Snapshot dibuat otomatis
tiap 5 menit + checkpoint akhir sebelum job berakhir (dengan timeout pengaman),
lalu dipulihkan sebelum desktop dimulai. `~/.config/gh` tidak disertakan; file
runtime/log juga tidak ikut di-backup: `~/.9router/runtime`, `~/.9router/logs`,
`~/.9router/model-catalog*.json`, `~/.9router/launcher.pid`,
`~/.9router/db/backups`, log/service/pty OpenCode, serta WAL/SHM SQLite
(dibuat ulang lewat backup SQLite online). Perubahan repo yang belum di-commit
diekstrak terpisah ke `~/restore/repo-wip-<snapshot>` (tidak diterapkan
otomatis). Tanpa secret di atas, workflow tetap berjalan normal seperti
sebelumnya.

---

## Cocok untuk

- Eksperimen desktop environment GNOME (extensions, theme, tata letak)
- Menguji / menjalankan tools GUI (VS Code, Chrome, virt-manager, GNOME Boxes)
- Uji coba aplikasi Linux di lingkungan bersih, sekali pakai
- Belajar terminal & Linux tanpa mengorbankan mesin sendiri

## Alur singkat

<p align="center">
  <img src="docs/images/workflow-id.svg" alt="Alur workflow: fork repo, aktifkan Actions, run workflow, runner, form URL, authorize, paste perintah, device terdaftar, connect, desktop aktif" width="900">
</p>

> **Penting:** kode auth Chrome Remote Desktop **tidak lagi diambil di awal**.
> Workflow menunggu desktop siap, baru menampilkan form web. Kode yang Anda buat
> setelah itu langsung dipakai, jadi tidak kedaluwarsa selama instalasi.

---

## Apa yang Anda dapatkan

Satu virtual machine **Ubuntu** (4 vCPU / 16 GB RAM) dengan desktop
**GNOME** atau **Cinnamon** yang sudah dikonfigurasi, hidup sampai **6 jam**,
lalu otomatis mati. Setiap run adalah lingkungan bersih — selesai, hilang.
Runner `ubuntu-24.04` untuk GNOME 24.04; `ubuntu-26.04` untuk Cinnamon 26 dan
GNOME 26 + CRD (Wayland BETA). Cinnamon memakai 26.04 agar dependensi
Chrome Remote Desktop versi terbaru tersedia.

| Sudah Terpasang | Keterangan |
|---|---|
| **GNOME Desktop** | Sesi penuh (`ubuntu` GNOME session), bukan XFCE — workflow `GNOME 24.04` |
| **Cinnamon Desktop** | Cinnamon 6.4 X11 + Nemo + Muffin — workflow `Cinnamon 26` |
| **GNOME 26 Wayland (terverifikasi)** | GNOME Shell 50 headless di Ubuntu 26.04, virtual monitor 1280x720, video AV1/±60 fps, audio PipeWire, animasi aktif — [detail](docs/wayland-crd.md) |
| **Google Chrome** | Bisa langsung dipakai login akun Google |
| **VS Code** | `code` |
| **Chrome Remote Desktop** | Jalur akses utamanya |
| **virt-manager + libvirt/QEMU** | Untuk menjalankan VM di dalamnya (nested). GNOME juga menyertakan GNOME Boxes |
| **Catppuccin Macchiato + Mauve** | Theme GTK/Cinnamon Shell, ikon Zafiro Nord Dark Black (Cinnamon 26) & Papirus (GNOME 24.04), kursor, font JetBrainsMono Nerd Font — workflow Wayland BETA memakai tema default GNOME/Ubuntu dengan **dark mode otomatis** |
| **safe-upgrade** | Pengganti `apt upgrade` yang tidak memutus sesi |

Plus: timezone **WIB (Asia/Jakarta)**, auto-lock/screensaver dimatikan; pada Cinnamon, shortcut keyboard Lock Screen (`Ctrl+Alt+L`) juga dikosongkan. Workflow
Cinnamon 26 memakai wallpaper Catppuccin + tema lengkap dengan **Desktop bersih
tanpa shortcut aplikasi**; GNOME 24.04 memakai wallpaper Catppuccin, tema
lengkap, dan shortcut Safe Upgrade di Desktop. Hanya `GNOME 26 + CRD (Wayland
BETA)` yang sengaja **vanilla** — default GNOME/Ubuntu: tanpa tema pihak ketiga,
Desktop kosong tanpa shortcut, dengan **dark mode otomatis**
(`color-scheme='prefer-dark'` + `gtk-theme='Yaru-dark'` untuk app legacy GTK3).
Wallpaper dan tampilan Ubuntu (Yaru + Ubuntu Sans) di-set **eksplisit lewat
dconf** dengan varian gelap `ubuntu-wallpaper-d.png`; ini perlu karena CRD
memaksa sesi Wayland ke mode `GNOME`, sehingga override `[schema:ubuntu]`
tidak dipakai.

### Varian desktop

| | **GNOME 24.04** | **Cinnamon 26** |
|---|---|---|
| Workflow | `.github/workflows/gnome24.yml` | `.github/workflows/cinnamon.yml` |
| Desktop | GNOME (sesi `ubuntu`, X11) | Cinnamon 6.4 (sesi `cinnamon`, X11) |
| Device CRD | `gnome` | `cinnamon` |
| File manager | Nautilus | Nemo |
| Catatan | Animasi dipaksa hidup lewat ekstensi | Animasi bisa off saat software rendering (llvmpipe); saat aktif, animasi diperlambat 2x via `CINNAMON_SLOWDOWN_FACTOR=2`; Desktop bersih tanpa shortcut aplikasi |

### GNOME 26 Wayland (terverifikasi)

[`gnome26-wayland-beta.yml`](.github/workflows/gnome26-wayland-beta.yml)
menjalankan **GNOME Shell 50 Wayland headless** di runner `ubuntu-26.04`,
dengan virtual monitor `1280x720` dan desktop vanilla (tanpa tema pihak
ketiga). Diuji **7 November 2026**
([run 42378799566](https://github.com/ArchDityaa/gnome-crd/actions/runs/42378799566)):

- video **AV1 ±60 fps** (adaptif terhadap klien/jaringan),
- **audio** lewat PipeWire CRD,
- **animasi** aktif walau software rendering,
- input keyboard/mouse via Mutter RemoteDesktop/EI,
- **tuning performa** di awal job: sysctl (swappiness=10, cache pressure=50,
  dirty ratios diturunkan, netdev_max_backlog=2000) dan `irqbalance` aktif
  untuk distribusi interupsi ke 4 core CPU — tanpa restart, aman untuk proses
  CRD. Detail & cara revert: **[docs/performance.md](docs/performance.md)**.

Mode Wayland CRD tetap **eksperimental di upstream**. Jika layar sempat blank,
tunggu 1–2 menit lalu reconnect — watchdog me-restart host otomatis. Panduan
lengkap, arsitektur, dan troubleshooting:
**[docs/wayland-crd.md](docs/wayland-crd.md)**.

GNOME 24.04 memakai runner `ubuntu-24.04`; Cinnamon 26 dan GNOME 26 Wayland
memakai `ubuntu-26.04`. User `runner` dan alur otorisasi web sama. Pilih salah
satu workflow saat menjalankan Actions.

---

<!-- SCREENSHOTS: blok ini sengaja dikomentari sampai gambar asli tersedia.
     Cara mengambil dan mengunggah gambar: docs/adding-screenshots.md
     Setelah file tersedia di docs/images/, hapus baris pembuka komentar ini
     beserta baris penutupnya, lalu uncomment masing-masing baris .

     Gambar yang dibutuhkan:
       - docs/images/desktop.png   — Desktop GNOME/Cinnamon dengan tema Catppuccin
       - docs/images/overview.png  — GNOME overview / Activities
       - docs/images/apps.png      — VS Code dan Chrome di sesi CRD
       - docs/images/safe-upgrade.png — Menjalankan sudo safe-upgrade
-->

## Persyaratan

- Akun **GitHub** (gratis). Runner publik = menit Actions tidak terbatas.
- Akun **Google** (untuk Chrome Remote Desktop).
- Browser Chrome/Chromium (untuk membuka halaman Remote Access).
- Tidak perlu akun Cloudflare/Tailscale — default memakai localhost.run, Pinggy, dan Cloudflare quick. Secret tunnel milik sendiri bersifat opsional.

Tidak perlu kartu kredit, tidak perlu server, tidak perlu self-hosted runner.

---

## Cara pakai (5 langkah)

### 1. Siapkan repo — private (disarankan) atau publik (dengan risiko)

**Jalur aman:** klik **Use this template** → **Create a new repository** →
pilih **Private**. Atau buat repo private kosong, lalu push/import kode repo
ini ke sana.

**Jalur publik:** fork atau repo publik juga bisa dipakai — tapi Anda harus
mencentang **`confirm_public`** saat menjalankan workflow dan menanggung
risikonya sendiri (lihat
[Visibilitas repo](#visibilitas-repo-private-disarankan-publik-dengan-risiko)).

### 2. Aktifkan Actions di repo Anda

**Ini langkah yang paling sering terlewat.** GitHub bisa menonaktifkan workflow
pada repo baru.

> **Settings** → **Actions** → **General** → pilih **Allow all actions and reusable
> workflows** → **Save**.

### 3. Jalankan workflow (tanpa input auth)

**Repo publik — buat secret `CRD_PIN` DULU sebelum Run.** Workflow memvalidasi
PIN di awal job dan berhenti dalam hitungan detik bila secret belum ada
(menolak PIN default `123456`). Bila Anda skip ini, run gagal cepat — tidak
usah menunggu instalasi.

1. Buka tab **Actions** di repo Anda.
2. Pilih **GNOME 24.04** (atau **GNOME 26 + CRD (Wayland BETA)**) atau **Cinnamon 26** di sidebar kiri.
3. Klik **Run workflow** (kanan atas). **Repo publik:** centang dulu
   **`confirm_public`** — tanpa itu workflow berhenti dengan pesan konfirmasi.
4. Klik **Run workflow** (hijau).

**Ganti PIN:** buat secret `CRD_PIN` di
**Settings → Secrets and variables → Actions → New repository secret**
(nilai: minimal 6 digit). Kalau tidak diisi, PIN default `123456`.
**Di repo publik, `CRD_PIN` non-default wajib** — workflow menolak start
dengan PIN default (validasi fail-fast di awal job).

### 4. Buka form otorisasi & authorize

Setelah instalasi selesai (**±20–40 menit**), log akan menampilkan:

```
[OK] FORM OTORISASI SIAP
```

URL utama, URL cadangan, dan **kunci E2E** juga muncul di **Job Summary** run
tersebut. URL baru diumumkan setelah DNS, HTTPS, dan `/api/health` ber-nonce
lolos verifikasi (maks ±15 menit), jadi bisa dibuka dari HP atau jaringan
lain. Salin **kunci E2E** (format `XXXX-XXXX-XXXX-XXXX`) dari log/Summary; kunci
itu wajib dimasukkan di form sebelum submit. Bila jalur utama bermasalah, form
menampilkan jalur cadangan yang sehat dan URL baru diumumkan ulang.

Lalu:

1. Di tab lain, buka <https://remotedesktop.google.com/headless> dan login akun
   Google Anda.
2. Klik **Begin** → **Next** → **Authorize**.
3. Di bagian **"Set up another computer" / "Debian Linux"**, copy **SELURUH**
   perintah yang muncul. Bentuknya seperti:

   ```bash
   DISPLAY= /opt/google/chrome-remote-desktop/start-host --code="4/0Ab..." --redirect-url="https://remotedesktop.google.com/_/oauthredirect" --name=$(hostname)
   ```

4. Paste perintah itu ke form, masukkan **kunci E2E**, lalu submit.

Form menampilkan status secara live, termasuk jalur tunnel yang sehat. Kalau registrasi gagal (kode salah,
kedaluwarsa, atau sudah terpakai), **ambil kode BARU** di halaman headless lalu
submit lagi ke form yang sama — **tidak perlu re-run workflow** selama window
otorisasi masih berjalan (±30 menit di repo private, ±15 menit di repo publik;
di repo publik submit dibatasi maksimal 3x per run).

Tampilan form sudah diperbarui: layout dua kolom yang responsif, tema
**grayscale monokrom** dengan mode **Auto / Light / Dark** (tombol di kanan
atas), dan toggle bahasa **ID / EN**.
Panduan 4 langkah, status, hitung mundur, progress bar, serta validasi format
perintah tampil langsung. Gunakan **Paste**, **Clear**, atau **Copy device name**
untuk mempercepat pengisian, dan <kbd>Ctrl</kbd>/<kbd>Cmd</kbd>+<kbd>Enter</kbd>
untuk submit. Perintah dan kode OAuth **tidak** disimpan di browser; hanya
preferensi bahasa/tema (`crd.lang`, `crd.theme`) yang disimpan di `localStorage`.

> **Jangan bagikan URL form maupun kunci E2E.** Token ada di fragmen `#` dan
> kunci E2E melindungi perintah; keduanya berlaku selama window otorisasi
> (±30 menit di repo private, ±15 menit di repo publik).

### 5. Tunggu & connect

Setelah log menunjukkan:

```
[OK] CHROME REMOTE DESKTOP READY
```

buka <https://remotedesktop.google.com/access>, pilih device bernama **gnome**
(workflow GNOME) atau **cinnamon** (workflow Cinnamon), lalu masukkan PIN.

| | |
|---|---|
| **User** | `runner` (sudo tanpa password; password OS acak per run) |
| **PIN** | `123456` (atau secret `CRD_PIN` Anda) |
| **Device** | `gnome` / `cinnamon` (sesuai workflow) |
| **Durasi** | sampai ±6 jam, lalu VM dimatikan otomatis |

> Workflow lama **`gnome.yml`** sudah **dihapus** dari repo. Semua workflow
> aktif (`gnome24.yml`, `cinnamon.yml`, `gnome26-wayland-beta.yml`) memakai alur
> otorisasi web: ambil perintah CRD **setelah** desktop siap, lalu paste ke form.

---

## Setelah terhubung

- **Terminal:** tekan <kbd>Super</kbd> → cari *Terminal*, atau icon di panel/dash.
- **File manager:** Nautilus di GNOME, **Nemo** di Cinnamon.
- **Upgrade paket dengan aman:**

  ```bash
  sudo safe-upgrade
  ```

  Shortcut **Safe Upgrade** di Desktop hanya ada di workflow GNOME 24.04;
  Cinnamon 26 dan Wayland BETA sengaja bersih tanpa shortcut. **Jangan** pakai
  `sudo apt upgrade -y` polos — itu bisa me-restart Chrome Remote Desktop dan
  memutus sesi Anda.
- **Menjalankan VM (KVM):** `virt-manager` (kedua varian), atau **GNOME Boxes**
  di varian GNOME. Runner x86 punya KVM, jadi VM berjalan dengan akselerasi hardware.
- **Theme:** Catppuccin Macchiato (Mauve) sudah aktif di workflow GNOME 24.04 &
  Cinnamon 26 (Wayland BETA memakai tema default GNOME/Ubuntu dengan **dark
  mode otomatis** — `prefer-dark` + `Yaru-dark`, diadministrasi lewat dconf
  `/etc/dconf/db/local.d/97-crd-dark-mode`). Di Cinnamon, ganti
  lewat **Themes** → *Desktop*; kalau `cinnamon.css` bermasalah, kembalikan
  tema bawaan dengan `gsettings set org.cinnamon.theme name ''`.

---

> ⚠ **Peringatan Keamanan Penting**
>
> URL form memakai **token acak 128-bit** (di fragmen `#`) dan **kunci E2E 16
> karakter**; keduanya berlaku sebagai kredensial sementara (±30 menit di repo
> private, ±15 menit di repo publik). Siapa pun yang mengetahui URL dan kunci
> E2E dapat mengirim perintah registrasi ke desktop Anda. **Jangan bagikan URL
> maupun kunci E2E** kepada siapa pun, dan tutup tab form setelah selesai.
>
> **Repo private tetap disarankan.** Repo publik diizinkan hanya setelah
> konfirmasi risiko (centang `confirm_public` saat *Run workflow*); di repo
> publik URL di log/Job Summary terbaca siapa saja dan sesi bisa dibajak —
> **risiko ditanggung sendiri**.

## Batasan & catatan penting

- **Maksimal 6 jam per run.** Ini batas job GitHub-hosted. Rencanakan pekerjaan
  Anda; simpan hasil ke GitHub/cloud, karena VM akan hilang setelahnya.
- **Instance sekali pakai.** Tidak ada penyimpanan permanen antar-run, kecuali
  state OpenCode di workflow Cinnamon 26 yang diaktifkan lewat secret backup
  (lihat *Lanjut sesi OpenCode antar-run*).
- **GNOME 26 Wayland masih eksperimental di sisi CRD.** Host bisa crash saat
  EI reconnect; workflow me-restart otomatis. Jika layar blank, tunggu 1–2
  menit lalu reconnect — jangan langsung cancel.
- **Audio Wayland** lewat PipeWire CRD; aktifkan audio di klien dan pastikan
  volume tidak mute.
- **Window otorisasi terbatas.** Setelah desktop siap, form web hanya menerima
  perintah selama ±30 menit (repo private) atau ±15 menit (repo publik). Timer
  dihitung ulang saat URL utama berganti setelah failover atau tunnel direstart,
  agar Anda sempat membuka URL pengganti yang baru diverifikasi. Kalau habis,
  workflow berhenti dan perlu dijalankan ulang (cache `.deb` membuat re-run
  lebih cepat).
- **Tunnel publik memakai beberapa provider (localhost.run, Pinggy, Cloudflare
  quick; opsional Cloudflare Named/Tailscale).** Semua kandidat diverifikasi
  DNS + HTTPS + `/api/health` ber-nonce; jalur utama dipilih berdasarkan
  prioritas dan failover ke cadangan yang tetap hangat. Tidak ada SLA untuk
  provider gratis. Jika manager mati, workflow mencoba restart hingga 3 kali dan
  mengumumkan URL baru yang sudah terverifikasi.
- **Gunakan sesuai ToS GitHub Actions.** GitHub mengizinkan Actions untuk
  *production, testing, deployment, atau publication* software. Repo ini
  ditujukan untuk **eksperimen dan pengujian tools**; jangan dipakai sebagai
  hosting/komputasi umum atau untuk penambangan kripto.
- **Keamanan kredensial:**
  - URL form memakai **token acak 128-bit** di fragmen `#` + header
    `X-CRD-Token`; perintah dienkripsi **E2E** dengan kunci 16 karakter. Siapa
    pun yang mengetahui URL dan kunci E2E selama window otorisasi bisa
    mengirim perintah registrasi. **Jangan bagikan URL/kunci E2E**, dan tutup
    tab form setelah selesai.
  - **Repo private disarankan; repo publik = risiko sendiri.** Di repo publik,
    log dan **Job Summary** (termasuk URL, token fragmen, dan kunci E2E)
    terbaca siapa saja — sesi bisa dibajak. Mode publik memaksa konfirmasi
    (`confirm_public`), window 15 menit, PIN non-default wajib, dan submit
    dibatasi; tetap saja risikonya tidak bisa dihilangkan dan **tidak
    didukung** bila sesi dibajak.
  - Kode OAuth (`--code=...`) tetap **sekali pakai**. Kode dibuat setelah desktop
    siap, jadi tidak kedaluwarsa selama instalasi.
  - Ganti PIN default `123456`. Akses CRD tetap butuh login akun Google Anda,
    tapi PIN kuat tetap disarankan — dan **wajib** di repo publik.
- **Hemat:** private copy tidak menerima update otomatis. Tarik perubahan dari
  repo sumber secara manual (`git pull` / import ulang) untuk mengambil
  perbaikan terbaru.

---

## Troubleshooting singkat

| Masalah | Penyebab & solusi |
|---|---|
| Workflow tidak muncul di tab Actions | Actions belum di-*enable* → **Settings → Actions → General → Allow all actions**. |
| Workflow berhenti dengan "Konfirmasi diperlukan" | Repo publik tanpa konfirmasi risiko. Centang **`confirm_public`** di form *Run workflow* (risiko ditanggung sendiri), atau pakai private copy (**Use this template → Private**). |
| URL form tidak muncul | Cek log step **Authorize & Register Chrome Remote Desktop (Web UI)**. Kalau ada `[FAIL] Tunnel publik tidak lolos verifikasi`, jalankan ulang workflow (cache `.deb` terpakai). |
| Halaman form menampilkan error 502/1033 atau gagal dimuat | Coba URL cadangan yang tampil di log/form (jalur utama mungkin sedang failover). Jika belum ada URL, manager masih menunggu verifikasi DNS + HTTPS + nonce. |
| Form menolak submit: "Kunci E2E salah" | Salin ulang kunci format `XXXX-XXXX-XXXX-XXXX` dari log/Job Summary (bukan URL token). Kunci berganti tiap run. |
| Registrasi via form gagal | Kode OAuth sudah kedaluwarsa/terpakai. Ambil perintah **baru** di <https://remotedesktop.google.com/headless>, lalu submit lagi ke form yang sama. Tidak perlu re-run selama window otorisasi. |
| Submit ditolak "Terlalu banyak percobaan"/"Batas percobaan" | Anda di repo publik: submit di-rate-limit (10/menit) dan dibatasi 3x per run. Tunggu ±1 menit, atau re-run workflow. |
| Workflow berhenti "Mode publik menuntut CRD_PIN non-default" | Repo publik menolak PIN `123456`. Buat secret **`CRD_PIN`** (min. 6 digit, bukan 123456) di **Settings → Secrets and variables → Actions**, lalu re-run. |
| Window otorisasi habis | Workflow berhenti. Jalankan ulang; cache `.deb` membuat instalasi jauh lebih cepat. |
| GNOME 26 Wayland: layar blank setelah connect | Host CRD bisa crash saat EI reconnect (`gnome_remote_desktop_session.cc:319`). Tunggu 1–2 menit lalu reconnect; watchdog me-restart host otomatis. Kalau persisten, lihat [troubleshooting #15](docs/troubleshooting.md#15-wayland-layar-hitamblank-setelah-connect) atau pakai GNOME 24.04. |
| GNOME 26 Wayland: audio tidak terdengar | Aktifkan audio di klien CRD dan cek volume; lihat [troubleshooting #16](docs/troubleshooting.md#16-audio-tidak-terdengar-di-wayland). |
| Device tidak muncul di daftar Remote Access | Tunggu sampai log `[OK] CHROME REMOTE DESKTOP READY` muncul. Kalau masih tidak ada, refresh halaman dan cek service: `systemctl status chrome-remote-desktop@runner`. |
| Sesi terputus saat update paket | Anda memakai `apt upgrade` polos. Pakai `sudo safe-upgrade`. |
| Resolusi aneh / layar kecil | Cinnamon 26 memakai `1024x768` (4:3, mengikuti lingkungan pengguna); GNOME 24.04 & GNOME 26 Wayland memakai `1280x720` (16:9). Varian X11 mendaftarkan mode lewat `xrandr`/RandR, Wayland memakai virtual monitor. Ubah lewat *Settings → Displays* bila perlu. |
| `virt-manager`: "Permission denied" pada libvirt | Log-out lalu log-in ulang di sesi desktop, atau jalankan VM lewat GNOME Boxes (varian GNOME). |
| GNOME Boxes: **"No KVM!"** saat membuat VM | Ubuntu 26.04 mem-patch default URI libvirt ke `qemu:///system` (LP #2027838), sedangkan Boxes memanggil `virsh capabilities` tanpa `-c`. Workflow menulis `~/.config/libvirt/libvirt.conf` (`uri_default = "qemu:///session"`); lihat [troubleshooting #9](docs/troubleshooting.md#9-virt-manager--gnome-boxes-bermasalah). |
| Cinnamon: layar hitam setelah connect | Coba fallback `cinnamon2d`: ubah baris `exec` di `~/.chrome-remote-desktop-session` menjadi `exec /usr/bin/cinnamon-session --session cinnamon2d`, lalu restart `chrome-remote-desktop@runner`. |
| Cinnamon: animasi tidak jalan | Bisa terjadi saat Cinnamon mendeteksi software rendering (llvmpipe) dan mematikan efek. Saat animasi aktif, workflow memperlambatnya 2x lewat `CINNAMON_SLOWDOWN_FACTOR=2`. |
| `Cannot access KVM` | KVM tersedia di runner x86. Cek `ls -l /dev/kvm`; jika ada tapi tetap gagal, tulis issue dengan log run. |

Panduan lengkap: [`docs/troubleshooting.md`](docs/troubleshooting.md) ·
Pertanyaan umum: [`docs/faq.md`](docs/faq.md) ·
Dokumentasi Wayland: [`docs/wayland-crd.md`](docs/wayland-crd.md) ·
Cara menambah screenshot: [`docs/adding-screenshots.md`](docs/adding-screenshots.md) ·
Panduan pengembangan: [**Wiki**](https://github.com/ArchDityaa/gnome-crd/wiki)

---

## Struktur repo

```
.
├── .github/
│   ├── workflows/
│   │   ├── gnome24.yml             # workflow utama GNOME (Ubuntu 24.04, X11)
│   │   ├── cinnamon.yml            # workflow Cinnamon 26 (X11, device 'cinnamon')
│   │   ├── gnome26-wayland-beta.yml # GNOME 26 Wayland (terverifikasi; BETA upstream)
│   │   └── lint.yml                # CI: actionlint + yamllint + shellcheck
│   ├── ISSUE_TEMPLATE/
│   └── dependabot.yml
├── scripts/
│   ├── gnome24/                 # 1 skrip per step workflow GNOME 24.04
│   ├── cinnamon/                # 1 skrip per step workflow Cinnamon 26
│   ├── wayland/                 # 1 skrip per step workflow GNOME 26 Wayland
│   │   └── lib/logging.sh       # helper log untuk seluruh step Wayland
│   ├── crd-web-auth.py          # server form otorisasi (header token + E2E + status)
│   ├── lib/
│   │   ├── crd-tunnel.sh        # wrapper bash untuk tunnel-manager
│   │   ├── opencode-state.sh    # helper enkripsi/API backup state OpenCode
│   │   ├── tunnel-manager.py    # orkestrasi multi-provider + failover
│   │   └── tunnel_verify.py     # DNS + HTTPS + verifikasi health ber-nonce
│   └── safe-upgrade.sh          # helper anti-putus-sesi
├── assets/
│   ├── gnome24/                 # apt pin, dconf, .desktop, session, ekstensi
│   ├── cinnamon/                # apt pin, dconf, .desktop, session, autostart
│   └── wayland/                 # apt pin, dconf, unit systemd, ekstensi
├── docs/
│   ├── images/banner.svg
│   ├── images/archdityaa.png
│   ├── images/badges/            # ikon sosial (Simple Icons, CC0)
│   ├── images/workflow-id.svg
│   ├── images/workflow-en.svg
│   ├── images/wayland-proof-2026-11-07.png
│   ├── wayland-crd.md
│   ├── adding-screenshots.md
│   ├── troubleshooting.md
│   └── faq.md
├── .yamllint.yml                # konfigurasi linter YAML
├── README.md                    # dokumen ini (ID)
├── README.en.md                 # English
├── CHANGELOG.md
└── LICENSE
```

Setiap blok `run:` substantif di workflow hanya memanggil satu skrip di `scripts/<workflow>/`
(ekstraksi 1:1, tanpa skrip bersama antar-varian). Isi statis seperti pin apt,
dconf, `.desktop`, template sesi, unit systemd, dan ekstensi GNOME Shell
disimpan di `assets/<workflow>/` supaya YAML tetap ringkas dan mudah dibaca.

---

## Kontribusi

Pull request sangat diterima. Semua YAML, workflow, dan skrip divalidasi otomatis
oleh CI **Lint** pada setiap push ke `main` dan setiap pull request.

Jalankan linter yang sama secara lokal sebelum push:

```bash
pip install yamllint
yamllint .
# shellcheck membaca aturan repo dari .shellcheckrc (SC2016/SC2034/SC2012
# memang disengaja); -x mengikuti file yang di-source.
find scripts assets -name '*.sh' -print0 | xargs -0 shellcheck -x
python3 -m py_compile scripts/crd-web-auth.py scripts/lib/*.py scripts/wayland/*.py
python3 -m unittest discover -s tests -v
# actionlint: https://github.com/rhysd/actionlint
actionlint -ignore SC2016 -ignore SC2034 -ignore SC2012 \
  -ignore 'label "ubuntu-26.04" is unknown'
```

---

## Kredit

- [Catppuccin](https://github.com/catppuccin) — theme GTK, kursor, terminal, wallpaper
- [Zafiro Nord Dark](https://github.com/zayronxio/Zafiro-Nord-Dark) — icon theme Cinnamon 26
- [Papirus](https://github.com/PapirusDevelopmentTeam/papirus-icon-theme) — icon theme GNOME 24.04
- [Nerd Fonts](https://github.com/ryanoasis/nerd-fonts) — JetBrainsMono
- Google Chrome Remote Desktop
- [Simple Icons](https://simpleicons.org/) — ikon sosial (CC0)

---

## Pengembang

<div align="center">
  <a href="https://github.com/ArchDityaa" title="GitHub: ArchDityaa"><img src="docs/images/archdityaa.png" width="96" height="96" alt="ArchDityaa"></a>
  <h3>ArchDityaa</h3>
  <p><sub>Developer &amp; maintainer · <a href="https://masadityaaa.vercel.app" title="Portfolio: masadityaaa.vercel.app">masadityaaa.vercel.app</a></sub></p>
  <p>
    <a href="https://github.com/ArchDityaa" title="GitHub: ArchDityaa"><img src="docs/images/badges/github.svg" height="34" alt="GitHub: ArchDityaa"></a>
    <a href="https://www.instagram.com/aaaditz_/" title="Instagram: aaaditz_"><img src="docs/images/badges/instagram.svg" height="34" alt="Instagram: aaaditz_"></a>
    <a href="https://www.tiktok.com/@kiraadityaa" title="TikTok: kiraadityaa"><img src="docs/images/badges/tiktok.svg" height="34" alt="TikTok: kiraadityaa"></a>
    <a href="https://wa.me/6281553362795" title="WhatsApp: 0815-5336-2795"><img src="docs/images/badges/whatsapp.svg" height="34" alt="WhatsApp: 0815-5336-2795"></a>
  </p>
  <p><sub>© ArchDityaa · <a href="LICENSE">MIT License</a> · <a href="#daftar-isi">Kembali ke atas ↑</a></sub></p>
</div>
