# Changelog

Semua perubahan penting pada repo ini didokumentasikan di sini.
Format mengikuti [Keep a Changelog](https://keepachangelog.com/id/1.1.0/).

## [Unreleased]

### Added

- **Cinnamon 26: persistensi sesi OpenCode antar-run (opsional, terenkripsi).**
  Workflow Cinnamon kini menginstal `@opencode/cli` via
  `scripts/cinnamon/06-install-opencode-cli.sh` dan dapat menyimpan state
  OpenCode ke repo privat `ArchDityaa/gnome-crd-session-backup` branch `state`:
  - `scripts/cinnamon/07-restore-opencode-state.sh` memulihkan snapshot sebelum
    desktop dimulai (fallback ke generation `previous` bila `latest` rusak,
    verifikasi SHA-256 + dekripsi OpenSSL, `chmod 600` untuk credential, dan
    mengekstrak WIP repo ke `~/restore/repo-wip-<snapshot>` tanpa auto-apply).
  - `scripts/cinnamon/21-sync-opencode-state.sh` membuat backup SQLite online
    (`opencode.db` dan `~/.9router/db/data.sqlite`), menyertakan config/credential
    OpenCode (`~/.config/opencode`, `~/.local/state/opencode`) dan WIP repo,
    enkripsi AES-256-CBC + PBKDF2 200.000 iterasi, lalu force-push satu commit
    orphan ke branch `state` (menyimpan `latest` + `previous`). Upload dilewati
    bila state tidak berubah. File runtime/log tidak ikut di-backup:
    `~/.9router/runtime`, `logs`, `model-catalog*.json`, `launcher.pid`,
    `db/backups`, log/service/pty OpenCode, dan WAL/SHM SQLite (SQLite backup
    online dengan retry singkat). Mode `--loop` memakai delay awal 60 detik
    (`OPENCODE_SYNC_INITIAL_DELAY`) dan retry 30 detik setelah gagal
    (`OPENCODE_SYNC_RETRY_DELAY`) agar tidak menunggu interval penuh 5 menit.
  - `scripts/cinnamon/20-keep-alive.sh` menjalankan sync periodik tiap 5 menit
    (dapat diatur via `OPENCODE_SYNC_INTERVAL`) + final sync sebelum batas job
    dengan timeout pengaman (`GRACE` 120 detik). Unit test baru mencakup
    fallback restore `latest` → `previous`, checksum/passphrase mismatch,
    retry loop, mode `--final`, dan daftar file yang dikecualikan.
  - `scripts/cinnamon/19-verify-installation.sh` memeriksa ketersediaan OpenCode
    CLI. Secret baru: `SESSION_BACKUP_TOKEN` dan `SESSION_STATE_PASSPHRASE`;
    variable opsional: `OPENCODE_STATE_REPO`, `OPENCODE_CLI_VERSION`,
    `OPENCODE_SYNC_INTERVAL`, `OPENCODE_SYNC_INITIAL_DELAY`,
    `OPENCODE_SYNC_RETRY_DELAY`. Tanpa secret, fitur dilewati dan workflow tetap
    berjalan normal. Dokumentasi ditambahkan di `README.md` dan `README.en.md`.
- **Keep-alive Cinnamon 26 kini monitor loop penuh dengan auto-recovery.**
  Sebelumnya `scripts/cinnamon/20-keep-alive.sh` hanya `sleep` sampai batas
  job, sehingga crash host/daemon CRD atau sesi Cinnamon di tengah sesi tidak
  pernah pulih. Sekarang script memeriksa tiap 5 menit dan mencatat heartbeat
  (waktu aktif, sisa waktu, PID `cinnamon`/`cinnamon-session-binary`, jumlah
  restart):
  - restart `chrome-remote-desktop@runner` bila service tidak aktif;
  - deteksi sesi Cinnamon mati (proses `cinnamon` atau
    `cinnamon-session-binary` hilang 2 cek berturut-turut) lalu restart
    service, plus peringatan bila PID `cinnamon` berubah (crash + respawn);
  - deteksi crash host CRD lewat crashpad (`crd_crashpad/completed`), karena
    host bisa crash sementara service tetap `active` dan client melihat layar
    hitam;
  - anti tight-loop: restart dibatasi minimal 2 menit sekali, dan sisa waktu
    dihitung dari `JOB_START_EPOCH` agar tidak menabrak timeout job 360 menit.
- **Animasi Cinnamon 26 diperlambat 2x (`CINNAMON_SLOWDOWN_FACTOR=2`).**
  Workflow Cinnamon menulis environment slowdown system/user
  (`/etc/environment.d/99-cinnamon-animation-slow.conf`, `/etc/environment`,
  `~/.config/environment.d/`), mengekspornya di sesi CRD, dan memasang wrapper
  `/usr/local/bin/cinnamon` agar restart Cinnamon tetap membawa faktor yang
  sama. Cinnamon membaca variabel ini di `environment.js` untuk menyetel
  `St.Settings.slow_down_factor`, sehingga semua easing St dan timeline Tweener
  (jendela, menu, workspace, overview) berjalan 2x lebih lambat dan halus saat
  animasi aktif. Verifikasi instalasi ikut mengecek konfigurasi ini.
- **Form otorisasi CRD: token pindah ke fragmen URL, enkripsi E2E di browser,
  dan tunneling multi-provider dengan failover otomatis.**
  - `scripts/lib/tunnel-manager.py` menjalankan provider secara paralel:
    Cloudflare Named Tunnel (secret `CLOUDFLARE_TUNNEL_TOKEN` +
    `CLOUDFLARE_TUNNEL_HOSTNAME`), Tailscale Funnel (secret `TS_AUTHKEY`),
    localhost.run, Pinggy, dan Cloudflare quick. Prioritas, failover ke
    cadangan hangat, restart dengan backoff, cleanup process-group, dan
    redaksi token di log.
  - `scripts/lib/tunnel_verify.py` memverifikasi kandidat lewat DNS (nameserver
    otoritatif Cloudflare untuk `trycloudflare.com`), HTTPS (`curl --resolve`),
    dan `/api/health` dengan nonce per-run; halaman perantara provider tidak
    dianggap sehat. URL baru diumumkan setelah lolos verifikasi.
  - `scripts/lib/crd-tunnel.sh` menjadi wrapper manager (`wait-ready`,
    `primary-url`, `tunnel-signature`, `cleanup`) dan tetap mengisi array
    tunnel untuk ketiga skrip authorize. Variable `CRD_TUNNEL_PROVIDERS`
    memilih/mengurutkan provider (alias `owned` = Cloudflare Named).
  - `scripts/crd-web-auth.py`: token 128-bit hanya di fragmen `#` dan wajib
    header `X-CRD-Token` untuk `/api/health`, `/api/status`, `/api/submit`
    (path `/<token>/...` dan akses tanpa header 404); halaman `/` tidak lagi
    memuat token. Perintah dienkripsi WebCrypto (PBKDF2-SHA256 120.000 iterasi,
    AES-256-CBC, HMAC-SHA256) dengan kunci E2E 16 karakter; server menolak
    payload tanpa kunci benar (400). UI menampilkan daftar tunnel sehat
    (utama/cadangan) dan input kunci E2E.
  - Skrip Cinnamon, GNOME 24, dan Wayland membuat kunci E2E + nonce per-run,
    mengumumkan `https://<tunnel>/#TOKEN` beserta kunci E2E, memantau perubahan
    `tunnel-signature`/`primary-url` untuk announce ulang/failover, dan
    melakukan cleanup manager.
  - Workflow ketiga varian meneruskan secret tunnel opsional, variable
    `CRD_TS_HOSTNAME` dan `CRD_TUNNEL_PROVIDERS`, serta memasang Tailscale bila
    `TS_AUTHKEY` diisi.
  - Test baru untuk crypto E2E, handler header/health/status/submit,
    verifikasi DNS/HTTPS/nonce, pemilihan provider, failover, redaksi rahasia,
    serta cleanup process-group.

### Fixed

- **Instalasi Chrome Remote Desktop di Ubuntu 24.04 (noble) kini berhasil
  dengan `libxtst6` dari Ubuntu 26.04 (issue #18).** CRD 159 mensyaratkan
  `libxtst6 >= 2:1.2.5`, sedangkan noble hanya menyediakan `2:1.2.3`.
  `scripts/gnome24/08-install-chrome-remote-desktop.sh` sekarang mencoba
  `apt-get install` normal lebih dulu; bila gagal, mencari `.deb` `libxtst6`
  secara dinamis di indeks Packages Ubuntu 26.04 (`resolute`, fallback
  `questing`; mirror Azure/`archive.ubuntu.com`), memasangnya dengan
  `dpkg -i`, lalu mengulang instalasi CRD. Bila Recommends masih menghalangi,
  instalasi diulang dengan `--no-install-recommends`. Script fail-fast
  memastikan binary ada di `/opt/google/chrome-remote-desktop/`
  (`chrome-remote-desktop` + `start-host`), bukan `/usr/bin`, dan verifikasi
  instalasi GNOME 24.04 ikut mengecek path tersebut.
- **Pencegahan penguncian tak sengaja di Cinnamon (`Ctrl+Alt+L`).** Pengaturan
  auto-lock/screensaver tidak menonaktifkan lock manual, sehingga pintasan
  tersebut dapat membuat pengguna terjebak di layar yang meminta kata sandi
  `runner`. Konfigurasi baru ditujukan untuk mengosongkan keybinding
  `org.cinnamon.desktop.keybindings.media-keys` `screensaver` pada run baru;
  pengujian interaktif di runner Cinnamon masih diperlukan. Ini tidak mencegah
  lock melalui menu atau perintah. Tanpa secret `RUNNER_PASSWORD`, kata sandi
  OS diacak per-run dan tidak ditampilkan; PIN CRD bukan kata sandi OS. Sesi
  lama tidak menerima perubahan secara otomatis.
- **URL tunnel form otorisasi tidak lagi diumumkan sebelum benar-benar siap.**
  Sejak pertengahan Desember 2026 Cloudflare menunda penerbitan record DNS
  quick tunnel (bisa 8–12+ menit), sehingga pengecekan HTTPS singkat di runner
  gagal dan URL yang diumumkan terlalu dini membuat browser menerima `NXDOMAIN`
  yang ter-cache lama. Sekarang:
  - manager menjalankan provider secara paralel (Cloudflare Named/Tailscale bila
    secret diisi, localhost.run, Pinggy, Cloudflare quick) dan memverifikasi
    kandidat lewat DNS (nameserver otoritatif Cloudflare untuk
    `trycloudflare.com`), HTTPS `curl --resolve`, serta `/api/health` ber-nonce;
  - URL baru diumumkan setelah lolos verifikasi; tunnel yang sudah terdaftar
    dipertahankan dan ditunggu (maks ±15 menit) alih-alih langsung dibunuh bila
    probe pertama lambat;
  - provider dengan prioritas terbaik menjadi jalur utama, cadangan tetap
    hangat, dan failover mengumumkan URL pengganti yang sudah terverifikasi;
  - window otorisasi baru dimulai setelah URL siap (repo publik 10 → 15 menit)
    sehingga waktu tunggu tunnel tidak memakan jatah submit.
- **Submit setelah deadline ditolak sebelum rate-limit publik.** Server menolak
  state terkunci/deadline lewat dengan 409 sebelum `_public_gate()` (tidak
  memakai kuota submit), dan ketiga skrip authorize meninggalkan status
  `timeout` saat window habis. Validasi hostname DNS diperketat (label kosong
  dan tanda hubung di ujung ditolak), peringatan mode publik kini menyebut URL
  + kunci E2E, dokumentasi setup Cloudflare Named/Tailscale dilengkapi, dan
  utilitas `dns-probe.py` duplikat dihapus.

### Changed

- **Resolusi Cinnamon 26 disamakan ke `1024x768` (4:3).**
  `scripts/cinnamon/set-resolution.sh`, template sesi
  (`assets/cinnamon/session/chrome-remote-desktop-session.in`), komentar
  konfigurasi sesi, dan verifikasi instalasi kini menargetkan `1024x768`
  seperti lingkungan pengguna. GNOME 24.04 dan GNOME 26 Wayland tetap memakai
  `1280x720`. Dokumentasi resolusi diperbarui.
- **Ikon Cinnamon 26 diganti ke Zafiro Nord Dark Black.**
  `scripts/cinnamon/16-install-catppuccin-theme-macchiato-mauve.sh` tidak lagi
  memasang Papirus untuk Cinnamon; theme Cinnamon diambil dari upstream
  `zayronxio/Zafiro-Nord-Dark`, dipasang di `~/.icons/Zafiro-Nord-Dark-Black`,
  dan `gsettings` `icon-theme` diset ke `Zafiro-Nord-Dark-Black` (mirip dengan
  ikon yang dipakai di lingkungan pengguna). `papirus-icon-theme` dihapus dari
  paket Cinnamon; GNOME 24.04 tetap memakai Papirus-Dark. Dokumentasi, workflow,
  dan verifikasi ikut diperbarui.
- **Desktop Cinnamon 26 kini bersih tanpa shortcut aplikasi.**
  Pemasangan shortcut di `13-install-safe-upgrade-helper.sh` dan step
  `Create Desktop Shortcuts` dihapus; step diganti `Ensure Clean Desktop`
  (`scripts/cinnamon/14-ensure-clean-desktop.sh`) yang mengosongkan
  `/home/runner/Desktop`, aset `assets/cinnamon/desktop/*.desktop` dihapus,
  dan verifikasi instalasi memastikan Desktop kosong. Helper `safe-upgrade`
  tetap terpasang lewat CLI/MOTD; aplikasi tetap tersedia lewat menu/favorites.
- **Instalasi OpenCode CLI dan Desktop dihapus dari semua varian.** Workflow
  GNOME 24.04, Cinnamon 26, dan GNOME 26 Wayland BETA tidak lagi mengunduh atau
  memasang OpenCode, tidak membuat shortcut desktopnya, dan tidak
  memverifikasi atau menampilkannya di ringkasan. User bebas memasang agent
  coding pilihannya sendiri.
- **Workflow Cinnamon beralih ke runner `ubuntu-26.04`.** Paket Chrome Remote
  Desktop terbaru kini mensyaratkan `libxtst6 >= 2:1.2.5`, sedangkan Ubuntu
  24.04 menyediakan `2:1.2.3`; 26.04 menyediakan dependensi yang diminta.
  Cache apt Cinnamon juga dipisahkan ke key 26.04 agar paket dari runner lama
  tidak dipakai ulang.
- **Resolusi desktop GNOME diseragamkan ke `1280x720` (16:9).**
  Varian GNOME 24.04 kini mendaftarkan mode `1280x720` lewat `xrandr`/RandR
  lalu menerapkannya, dan Wayland BETA memakai virtual monitor `1280x720`
  (sebelumnya `1920x1080`). (Cinnamon 26 kemudian memakai `1024x768` mengikuti
  lingkungan pengguna — lihat entri di atas.) README (ID/EN), FAQ,
  troubleshooting, guide Wayland, dan panduan screenshot ikut diperbarui.
- **Validasi `CRD_PIN` mode publik kini fail-fast di awal job** (step
  `Validasi CRD_PIN (mode publik)` sebelum checkout, di ketiga workflow).
  Sebelumnya penolakan PIN default hanya terjadi di step otorisasi — setelah
  4–40 menit instalasi (lihat run 47251661711), sehingga user baru tahu butuh
  secret setelah run terbuang. Sekarang run tanpa secret `CRD_PIN` (atau masih
  `123456`) gagal dalam hitungan detik dengan instruksi lengkap. Cek di script
  authorize tetap ada sebagai defense-in-depth. Deskripsi input
  `confirm_public` dan banner Job Summary kini juga menyebut kewajiban
  `CRD_PIN`; README/FAQ/troubleshooting menegaskan urutan "buat secret dulu,
  baru Run".

## [1.1.0] - 2026-12-04

### Changed

- **Kebijakan visibilitas repo: private disarankan, publik diizinkan dengan
  konfirmasi risiko.** Sebelumnya workflow menolak berjalan di repo publik
  (`exit 1` pada step `Wajib repository private`). Sekarang repo publik boleh
  menjalankan workflow setelah user mencentang input `confirm_public` pada form
  *Run workflow* — menjawab keluhan user yang tidak bisa menjalankan workflow
  di repo private (kuota 2.000 menit/bulan akun gratis, Actions nonaktif, atau
  fork yang tidak bisa di-private). Konsekuensi: URL form bertoken terbaca
  siapa pun di log/Job Summary publik dan risiko pembajakan sesi ditanggung
  sendiri; sesi yang dibajak di repo publik tidak didukung (`won't fix`).

### Security

- **Mitigasi otomatis mode publik:**
  - window otorisasi dipangkas 30 → 15 menit (script authorize + deadline form);
  - PIN default `123456` **ditolak** di mode publik — wajib secret `CRD_PIN`
    non-default (min. 6 digit);
  - submit ke form di-rate-limit maksimal 10/menit dan dibatasi maksimal 3
    perintah per run (`scripts/crd-web-auth.py`, hanya saat `CRD_WEB_PUBLIC=true`);
  - banner risiko "MODE PUBLIK" tampil di Job Summary, log workflow, dan
    halaman form (i18n ID/EN);
  - peringatan keras tambahan di log sebelum URL form dicetak.
- Dokumentasi (README ID/EN, FAQ, troubleshooting, wayland-crd) ditulis ulang:
  tabel konsekuensi private vs publik, FAQ baru "Workflow saya tidak jalan di
  repo private, kenapa?" (Actions nonaktif, kuota menit, fork), dan langkah
  "Cara pakai" dengan dua jalur (private ATAU publik + konfirmasi).

### Added

- Wiki pengembangan (`Home`, `Development`, `Architecture`, `Roadmap`,
  `Decisions`) sebagai pintu masuk dokumentasi; tautannya ditambahkan ke README
  ID & EN. Detail teknis tetap di `docs/` agar ikut review dan CI.
- `scripts/gnome24/`, `scripts/cinnamon/`, `scripts/wayland/` — satu skrip per
  step workflow (ekstraksi 1:1, `set -euo pipefail`), plus helper
  `scripts/wayland/lib/logging.sh`, `gnome-session-wrapper.sh`, dan tiga skrip
  Python untuk proof/summary.
- `assets/gnome24/`, `assets/cinnamon/`, `assets/wayland/` — isi statis yang
  sebelumnya berupa heredoc di YAML: pin apt, dconf, `.desktop`, template sesi,
  unit systemd, dan ekstensi GNOME Shell `force-animations@software-rendering`.
- `.shellcheckrc` — aturan shellcheck repo (`SC2016`/`SC2034`/`SC2012`
  disengaja) dan `source-path=SCRIPTDIR` agar file `lib/logging.sh` diikuti.
- `docs/images/archdityaa.png` — avatar bulat developer (sumber: avatar GitHub
  ArchDityaa, di-crop lokal dengan ring indigo).
- `docs/images/badges/{github,instagram,tiktok,whatsapp}.svg` — badge sosial
  lokal bergaya slate/indigo (ikon dari Simple Icons, CC0).
- `docs/wayland-crd.md` — dokumentasi **terverifikasi** GNOME 26 Wayland di
  Chrome Remote Desktop: arsitektur, bukti run, video AV1/±60 fps, audio
  PipeWire, animasi, langkah verifikasi, dan batasan.
- `docs/images/wayland-proof-2026-11-07.png` — tangkapan compositor otomatis
  dari run 42378799566 sebagai bukti render Wayland (artifact GitHub hanya
  disimpan 3 hari).
- `.github/workflows/cinnamon.yml` — varian **Cinnamon 26** di runner
  `ubuntu-26.04`: Cinnamon 6.4 X11 + Muffin + Nemo (tanpa lightdm/slick-greeter),
  sesi CRD `cinnamon-session`, screensaver/lock off, Catppuccin (GTK + Cinnamon
  shell), Desktop bersih tanpa shortcut aplikasi, device CRD `cinnamon`, dan
  keep-alive 6 jam.
- `scripts/crd-web-auth.py` — server form otorisasi Chrome Remote Desktop
  berbasis Python stdlib. URL memakai token acak 128-bit, server hanya bind ke
  `127.0.0.1`, perintah divalidasi ketat, status ditampilkan live, dan hanya
  satu perintah yang diproses pada satu waktu.
- `scripts/crd-web-auth.py` — **UI form v2**: toggle bahasa Indonesia/English,
  tema Catppuccin Auto/Light/Dark, layout responsif dua kolom, panduan 4 langkah,
  badge status, hitung mundur + progress bar, validasi perintah di browser,
  tombol salin/tempel, shortcut Ctrl/Cmd+Enter, dan panel sukses. Respons
  `/status` kini menyertakan `server_time` (server version `2.0`).
- `.github/workflows/gnome26.yml` — STEP 17 baru: form otorisasi web lewat
  **Cloudflare quick tunnel** setelah desktop siap. Kode OAuth dibuat setelah
  instalasi, window 30 menit, status `waiting/queued/registering/success/failed`,
  retry kode baru tanpa re-run, restart tunnel otomatis, dan fallback opsional
  `crd_host_command`.
- `.github/workflows/lint.yml` — CI yang memvalidasi seluruh file YAML
  (`yamllint`), workflow GitHub Actions (`actionlint`, binary diunduh dari rilis
  resmi dengan verifikasi checksum), dan skrip shell (`shellcheck`). Berjalan
  pada setiap push ke `main` dan setiap pull request.
- `.yamllint.yml` — konfigurasi linter YAML (batas panjang baris dimatikan karena
  nama step, komentar bagian, dan ekspresi `${{ }}` bisa melewati 80 kolom).
- `docs/images/banner.svg` — banner untuk README.
- `docs/adding-screenshots.md` — panduan mengambil screenshot dari sesi CRD dan
  memasukkannya ke repo (3 cara, termasuk drag & drop lewat Chrome di dalam sesi).
- `.github/workflows/gnome26-wayland-beta.yml` + `scripts/wayland/00-system-performance-tuning.sh` —
  **System Performance Tuning** dijalankan **setelah** `Prepare System` (apt list
  sudah segar, tanpa `apt-get update` ganda): sysctl `vm.swappiness=10`,
  `vm.vfs_cache_pressure=50`, `vm.dirty_background_ratio=5`, `vm.dirty_ratio=10`,
  `vm.dirty_writeback_centisecs=300`, `vm.dirty_expire_centisecs=2000`,
  `vm.watermark_scale_factor=5`, `net.core.netdev_max_backlog=2000`, dan
  pasang/aktifkan `irqbalance` untuk distribusi interupsi ke 4 core CPU.
  `irqbalance` bersifat **best-effort** (`RQ_SOFT=1`, tidak menggagalkan build);
  `sysctl` tetap wajib. Semua live (runtime), tanpa restart, aman untuk proses CRD.
- `docs/performance.md` — rasional tiap parameter sysctl, penjelasan `irqbalance`,
  cara verifikasi dan revert, serta catatan runner ephemeral.

### Changed

- **Keamanan:** workflow kini **menolak berjalan di repo publik**. URL form
  otorisasi mengandung token dan ditampilkan di log/Job Summary, jadi repo
  wajib private. Dokumentasi menjelaskan bahwa fork dari repo publik tetap
  publik; gunakan **Use this template → Private**.
- **Keamanan:** `normalize_command()` di `scripts/crd-web-auth.py` tidak lagi
  memakai blocklist. Perintah dibangun ulang dari nilai `--code` yang
  divalidasi allowlist; `#`, metakarakter shell, `--redirect-url` palsu, dan
  argumen asing ditolak. Unit test ditambahkan di `tests/test_crd_web_auth.py`
  dan dijalankan di CI.
- **Keamanan:** password OS `runner` tidak lagi hardcoded `root`; dibuat acak
  per run (atau dari secret opsional `RUNNER_PASSWORD`) dengan sudo NOPASSWD.
- **Keamanan:** fallback `crd_host_command` dihapus dari ketiga workflow dan
  wrapper otorisasi.
- **Keamanan:** `.github/workflows/sshx.yml` (terminal publik 6 jam +
  `curl | sh`) dihapus.
- CI: `permissions: contents: read`, `concurrency`, `persist-credentials:
  false`, dan action di-pin ke commit SHA di ketiga workflow desktop + lint.
- `scripts/{gnome24,cinnamon}/11-disable-screensaver-and-lock.sh` dan
  `scripts/wayland/08-...` membuat `/etc/dconf/profile` sebelum menulis profil
  (memperbaiki kegagalan `tee: No such file or directory` di Cinnamon).
- Refactor workflow menjadi modular: seluruh blok `run:` dan heredoc statis
  dipindahkan ke `scripts/<workflow>/` dan `assets/<workflow>/`. Ukuran YAML
  turun drastis — `gnome24.yml` 1.674 → 279 baris, `cinnamon.yml` 1.685 → 272,
  `gnome26-wayland-beta.yml` 1.834 → 258 — tanpa mengubah urutan/parameter
  step. Duplikasi antar-varian dipertahankan (tanpa skrip bersama) agar tiap
  workflow tetap bisa diubah independen.
- `.github/workflows/lint.yml` — `bash -n` dan `shellcheck -x` sekarang
  rekursif ke `scripts/` dan `assets/` (sebelumnya hanya `scripts/*.sh`).
- `.yamllint.yml` — komentar diperbarui: alasan `line-length` dimatikan kini
  nama step/komentar/ekspresi `${{ }}`, bukan blok shell panjang.
- README (ID & EN): struktur repo menampilkan `scripts/<workflow>/` dan
  `assets/<workflow>/`, plus perintah lint lokal yang baru (rekursif).
- README (ID & EN): bagian **Pengembang/Developer** di paling bawah — avatar,
  nama, role, badge GitHub/Instagram/TikTok/WhatsApp, footer lisensi +
  kembali ke atas; TOC, Kredit/Credits (atribusi Simple Icons), dan struktur
  repo ikut diperbarui.
- Banner README (`docs/images/banner.svg`) dirombak: palet **slate/indigo**
  selaras diagram alur, tanpa warna Catppuccin yang bertabrakan; teks
  diperbarui ke Ubuntu 24.04/26.04 + GNOME 26 Wayland/AV1/audio.
- README (ID & EN): diagram alur diganti dari Mermaid ke **SVG 3 fase**
  (`docs/images/workflow-id.svg` / `workflow-en.svg`) dengan palet slate/indigo
  yang konsisten dan tetap terbaca di mode terang maupun gelap.
- README (ID & EN): status GNOME 26 Wayland naik dari "eksperimental" menjadi
  **terverifikasi (7 Nov 2026)** — tabel fitur, callout, tautan dokumen, serta
  catatan batasan dan audio.
- `docs/faq.md` + `docs/troubleshooting.md`: Q&A Wayland/audio/codec serta
  bagian **#15–#17** (layar blank, audio, performa).
- Header `gnome26-wayland-beta.yml`: status terverifikasi + ringkasan fitur;
  nama file/workflow tidak diubah agar tautan dan riwayat run tetap valid.
- `gnome26.yml`: input `crd_host_command` menjadi **opsional** (fallback),
  header/instruksi memakai alur form web, komentar checkout diperbarui, dan
  keep-alive menghitung sisa waktu dari `JOB_START_EPOCH` (bukan `sleep 21600`).
- README (ID & EN): alur utama sekarang **GNOME 26** (Ubuntu 26.04 + form web),
  badge runner, diagram Mermaid, langkah authorize, keamanan token, troubleshooting,
  dan struktur repo diperbarui. Workflow lama `gnome.yml` tetap didokumentasikan
  sebagai legacy.
- `docs/troubleshooting.md`: tambah bagian form web/Cloudflare, registrasi gagal
  tanpa re-run, window 30 menit, dan update runner 26.04.
- `scripts/crd-web-auth.py`: branding desktop dan nama device sekarang dapat
  dikonfigurasi lewat `CRD_WEB_DESKTOP` / `CRD_WEB_DEVICE` (default tetap
  `GNOME`/`gnome`), dengan escaping HTML.
- README (ID & EN): tambah varian **Cinnamon 26**, tabel perbandingan GNOME vs
  Cinnamon, device `cinnamon`, dan catatan animasi software rendering.
- `docs/faq.md` dan `docs/troubleshooting.md`: tambah Q&A serta bagian khusus
  Cinnamon (fallback `cinnamon2d`, animasi, tanpa lightdm).
- `docs/faq.md`: tambah Q&A tentang kode auth setelah desktop siap, retry tanpa
  re-run, Cloudflare quick tunnel, keamanan URL form, dan perbedaan
  `gnome26.yml` vs `gnome.yml`.
- `.github/ISSUE_TEMPLATE/bug_report.yml`: opsi masalah form web, peringatan
  token URL, dan checklist retry tanpa re-run.

### Removed

- `.github/workflows/gnome.yml` — workflow alur lama (perintah CRD diambil
  **sebelum** run, ditempel ke input `crd_host_command`) dihapus. Semua
  workflow aktif kini memakai alur form otorisasi web.
- `.github/workflows/lint.yml`: `actionlint` mengabaikan label
  `ubuntu-26.04` yang belum dikenali actionlint 1.7.12.
- `.gitignore`: tambah `__pycache__/` dan `*.pyc` untuk skrip Python baru.
- `.github/workflows/gnome26.yml` **di-rename menjadi `gnome24.yml`** dan runner
  diubah ke `ubuntu-24.04` (GNOME 50/Trixie tidak tersedia; komentar header
  disesuaikan). Nama `gnome26.yml` pada entri historis di atas mengacu ke nama
  file sebelum rename.
- `.github/workflows/cinnamon.yml`: runner `ubuntu-26.04` → `ubuntu-24.04`.
- `gnome24.yml`: hapus step `Create Desktop Shortcuts` (shortcut Antigravity,
  VS Code, OpenCode di Desktop — aplikasi tetap tersedia via Activities/grid)
  dan akhirnya keep-alive ditingkatkan jadi **monitor loop**: log heartbeat tiap
  5 menit, auto-restart `chrome-remote-desktop@runner` yang mati, plus deteksi
  gnome-shell user `runner` yang hilang 2 cek berturut-turut (tanpa menabrak
  timeout job 360 menit).
- Form otorisasi web (`scripts/crd-web-auth.py`): tema diperbarui dari
  Catppuccin ke **grayscale monokrom** dengan mode Auto/Light/Dark.
- `.github/workflows/gnome26-wayland-beta.yml`: desktop jadi **vanilla** —
  hapus step `Create Desktop Shortcuts`, blok `SafeUpgrade.desktop`, step
  `Set Wallpaper` (Catppuccin), dan step `Install Catppuccin Theme`. Step
  Verify kini menuntut: tanpa aset Catppuccin, Desktop kosong, wallpaper default
  GNOME/Ubuntu. Jalur GNOME 24.04 & Cinnamon 26 tetap bertema.
- README (ID & EN) + `docs/faq.md` + `docs/troubleshooting.md`: sinkron penuh —
  nama workflow aktual (`gnome24.yml`, `gnome26-wayland-beta.yml`), runner per
  varian, resolusi per varian, tema form monokrom, tema/shortcut/wallpaper per
  workflow, dan referensi file yang dihapus/rename.
- `gnome26-wayland-beta.yml`: **dark theme otomatis** — dconf system default
  `/etc/dconf/db/local.d/97-crd-dark-mode` + fallback per-user gsettings
  (`color-scheme='prefer-dark'` untuk app libadwaita, `gtk-theme='Yaru-dark'`
  untuk app legacy GTK3). Wallpaper/tampilan Ubuntu kini di-set eksplisit
  lewat dconf (`96-crd-ubuntu-look`) karena CRD memaksa
  `XDG_CURRENT_DESKTOP=GNOME`. Step Verify meng-assert dark mode dan file
  wallpaper ada.
- `gnome24.yml` & `cinnamon.yml`: jeda sebelum tunnel Cloudflare ditutup
  dinaikkan `sleep 5` → `sleep 20` agar window polling browser form lebih aman
  (interval polling 2–10s + warm-up jaringan).

### Fixed

- **GNOME Boxes menampilkan "No KVM!" di Ubuntu 26.04.** Ubuntu 26.04
  mem-patch libvirt agar URI default = `qemu:///system` (LP #2027838),
  sedangkan Boxes memanggil `virsh capabilities` tanpa `-c`; bila `runner`
  belum punya akses ke socket libvirt system (grup `libvirt` baru / sesi
  lama), probe gagal dan Boxes membatalkan pembuatan VM. Setup Remote User
  kini menulis `~/.config/libvirt/libvirt.conf` berisi
  `uri_default = "qemu:///session"`, dan step Verify mengecek
  `virsh capabilities` + `gnome-boxes --checks`.
- **Layar blank GNOME 26 Wayland**: tambah mapping `video.convert` pada
  template PipeWire CRD, watchdog crash dump (auto-restart
  `chrome-remote-desktop@runner`), dan step `Capture desktop proof` + artifact
  untuk diagnosis. Crash EI (`gnome_remote_desktop_session.cc:319`) tetap bug
  upstream; dimitigasi lewat restart otomatis.
- **GNOME 26 Wayland: verify tidak lagi mematikan sesi.** Assertion
  `XDG_CURRENT_DESKTOP` harus `ubuntu` dihapus: Chrome Remote Desktop 157
  selalu memaksa `GNOME` untuk sesi GNOME Wayland (`shared_lib.py`), sehingga
  assertion itu mustahil lolos dan membuat step Verify gagal + Keep Alive
  di-skip. Verify kini memeriksa hal yang benar-benar dikontrol workflow.
- **Wallpaper biru solid `#023c88` di GNOME 26 Wayland.** Karena mode sesi
  selalu `GNOME`, `picture-uri(-dark)` jatuh ke `adwaita-*.jxl` yang tidak
  terpasang. Wallpaper + tampilan Ubuntu (Yaru, Ubuntu Sans) kini di-set
  eksplisit lewat dconf `96-crd-ubuntu-look` dan fallback gsettings, dengan
  `primary-color` aubergine sebagai fallback non-biru.
- **Kode OAuth tidak lagi kedaluwarsa selama instalasi.** Registrasi CRD kini
  meminta kode setelah desktop siap lewat form web, bukan di awal run.
- **Registrasi gagal tidak lagi memaksa re-run.** Form aktif lagi setelah
  `failed`; user bisa mengambil kode baru dan submit ulang dalam window 30 menit.
- **Validasi perintah menolak metakarakter shell** (`$(`, backtick, `;`, `&`,
  `|`, `>`, `<`, `\`, newline, dan karakter kontrol).
- **Cleanup tunnel/server deterministik**: SIGTERM, tunggu, lalu SIGKILL bila
  proses tidak berhenti.
- **Prepare System tidak lagi menunggu snap store**: `snapd` + paket transisi
  `firefox`/`thunderbird` dihapus dan di-hold sebelum `apt-get upgrade` di
  `gnome.yml` dan `gnome26.yml`, sehingga upgrade tidak memicu
  “Installing the firefox snap”.
- **Status success form web kini terkirim ke browser di workflow
  `gnome26-wayland-beta.yml`.** Sebelumnya `set-status success` baru ditulis
  setelah tunnel Cloudflare ditutup + verifikasi Wayland (~10–90 detik), sehingga
  form terjebak "Memproses" walau registrasi berhasil (device tetap muncul di
  remotedesktop.google.com/access). Kini cek service + `set-status success`
  berjalan saat tunnel masih hidup, dan `set-status failed` di jalur
  gagal-late (Wayland gagal) tidak lagi menimpa success yang sudah terkirim.
- **Form web tidak lagi berdiam saat koneksi putus**: bila polling
  `/<token>/status` gagal saat masih `queued/registering/sending`, halaman
  menampilkan pesan bahwa registrasi kemungkinan berhasil (ID/EN) untuk dicek
  ke remotedesktop.google.com/access.
- **Keep-alive monitor Wayland BETA tidak lagi false-positive**: proses
  `Xwayland` (spawn normal gnome-shell untuk app X11 seperti Chrome) tidak lagi
  dilaporkan `[WARN]` "proses X-server hidup"; alarm hanya untuk `Xvfb`
  (indikasi sesi legacy X) dengan pesan
  "[WARN] proses Xvfb hidup (sesi legacy X, bukan Wayland headless)".

## [1.0.0] - 2026-10-18

Rilis awal repo yang bisa langsung di-fork dan dijalankan.

### Added

- `.github/workflows/gnome.yml` — workflow utama GNOME + Chrome Remote Desktop
  (dipindah dari root ke lokasi yang dikenali GitHub Actions).
- `scripts/safe-upgrade.sh` — helper `apt upgrade` yang tidak memutus sesi CRD
  (menggantikan file yang sebelumnya direferensikan workflow tapi belum ada).
- `README.md` (Indonesia) dan `README.en.md` (English) — panduan *fork & run*
  lengkap.
- `docs/troubleshooting.md` dan `docs/faq.md`.
- `LICENSE` (MIT), `CHANGELOG.md`, `.gitignore`.
- `.github/ISSUE_TEMPLATE/` (bug report + config).
- `.github/dependabot.yml` untuk memperbarui action secara otomatis.

### Fixed

- **Workflow sebelumnya akan GAGAL di step *Install Safe Upgrade Helper***
  karena `scripts/safe-upgrade.sh` tidak ada (step melakukan `exit 1`). Kini file
  tersebut tersedia sehingga workflow bisa selesai sampai CRD siap.
- **Cache `.deb` tidak pernah tersimpan saat job gagal.** `actions/cache` dengan
  `save-always: true` sudah deprecated dan tidak berfungsi sesuai niat
  (sumber: `action.yml` resmi `actions/cache`). Diganti dengan pola resmi
  `actions/cache/restore` + `actions/cache/save` (`if: always()`), dan
  diletakkan sebelum registrasi CRD agar cache tetap tersimpan walau re-run
  diperlukan.
- **KVM/`/dev/kvm` bisa "permission denied".** Ditambahkan udev rule resmi
  (`MODE="0666"`) sebelum menambahkan user `runner` ke grup `kvm`, sehingga
  `virt-manager`, GNOME Boxes, dan QEMU dapat memakai akselerasi hardware.
- **Service CRD bisa tidak berjalan setelah registrasi.** `start-host` mencoba
  `sudo`/`pkexec systemctl enable --now chrome-remote-desktop@<user>`, yang bisa
  gagal senyap tanpa TTY. Ditambahkan fallback `systemctl enable/start` beserta
  laporan status di akhir step registrasi.

### Changed

- Menambahkan header komentar berisi langkah pemakaian di bagian atas workflow.
- Step *Checkout repository* diperjelas (untuk `scripts/safe-upgrade.sh`).

### Notes

- Tidak ada perubahan pada nilai default (device `gnome`, PIN `123456`,
  timezone `Asia/Jakarta`, resolusi `1024x768`, theme Catppuccin Macchiato/Mauve).
