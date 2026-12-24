# FAQ

## Apakah ini benar-benar gratis?

Ya. Yang Anda pakai adalah VM GitHub selama maksimal **6 jam per run**.
Biayanya bergantung visibilitas repo:

- **Repo publik** → runner publik **tidak memakai kuota menit** — gratis dan
  tidak terbatas. Namun URL form otorisasi (token di fragmen `#`) dan kunci E2E tampil di log/Job Summary
  publik: workflow menuntut konfirmasi **`confirm_public`** saat *Run
  workflow*, menerapkan mitigasi (window 15 menit, PIN non-default wajib,
  submit dibatasi), dan **risiko pembajakan sesi Anda tanggung sendiri**.
- **Repo private** → run memakai kuota menit gratis akun Anda (2.000
  menit/bulan untuk akun gratis). Satu run 6 jam = 360 menit, jadi sekitar
  5–6 run per bulan. Jalur ini **lebih aman** dan tetap disarankan.

## Workflow saya tidak jalan di repo private, kenapa?

Cek tiga penyebab paling umum, berurutan:

1. **Actions nonaktif.** Repo baru sering kali Actions-nya mati. Buka
   **Settings → Actions → General → Allow all actions and reusable workflows →
   Save**. Gejalanya: tab Actions kosong / workflow tidak bisa di-*Run*.
2. **Kuota menit Actions habis.** Akun gratis punya 2.000 menit/bulan untuk
   repo private; satu run bisa memakan 20–40 menit instalasi + sampai 6 jam
   sesi. Kalau kuota habis, run baru tidak bisa dimulai. Tunggu reset bulanan
   atau upgrade plan.
3. **Anda memakai fork.** Fork dari repo publik **tetap publik** dan tidak bisa
   dijadikan private — itu bukan masalah workflow.

Kalau ketiganya menghalangi dan Anda tetap ingin jalan, ada dua jalan keluar:

- **Tetap private:** buat repo baru lewat **Use this template → Create a new
  repository → Private**, aktifkan Actions, lalu jalankan.
- **Publik dengan risiko:** buat dulu secret **`CRD_PIN`** non-default
  (min. 6 digit, bukan `123456` — validasi **fail-fast** di awal job menolak
  run tanpa secret ini, jadi gagal dalam hitungan detik, bukan setelah
  instalasi), lalu jalankan workflow di repo publik dengan centang
  **`confirm_public`**, dan pahami bahwa URL form dan kunci E2E di log publik
  bisa dipakai orang lain untuk membajak sesi Anda (lihat README bagian
  *Visibilitas repo*).

## Berapa lama sesi bisa hidup?

Maksimum **6 jam** per run (batas job GitHub-hosted). Workflow mengatur
`timeout-minutes: 360` dan menghitung sisa waktu dari awal job, lalu runner
dimatikan. Window otorisasi (±30 menit di repo private, ±15 menit di repo
publik) memakai bagian dari waktu tersebut. Timer dihitung ulang saat URL utama
berganti setelah failover atau tunnel direstart, agar Anda sempat membuka URL
pengganti yang baru diumumkan.

## Apakah data saya tersimpan?

Tidak. Setiap run adalah VM baru dari nol. Apa pun yang Anda buat akan hilang
saat sesi berakhir. Simpan hasil ke GitHub, Google Drive, atau layanan cloud
lainnya.

## Bolehkah saya memakainya untuk mining / hosting / komputasi umum?

**Tidak.** GitHub Actions hanya boleh dipakai untuk aktivitas yang berkaitan
dengan *production, testing, deployment, atau publication* sebuah proyek
software. Repo ini ditujukan untuk **eksperimen dan pengujian tools**. Pelanggaran
dapat menyebabkan akun Anda dibatasi.

## Kenapa GNOME/Cinnamon, bukan XFCE/Mate?

Repo ini menyediakan tiga varian desktop: **GNOME 24.04**, **Cinnamon 26**, dan
**GNOME 26 + CRD (Wayland BETA)**. Masing-masing punya workflow terpisah dan
berbagi `scripts/` yang sama. Cinnamon dipilih sebagai alternatif ringan
berbasis X11 (Cinnamon 6.4, Muffin, Nemo), sementara GNOME tetap varian utama.
Struktur ini memudahkan penambahan desktop environment lain nanti.

## Bisa install software sendiri di dalam sesi?

Bisa. Anda punya akses `sudo` penuh sebagai user `runner` (sudo tanpa password). Password OS `runner` sendiri dibuat acak per run kecuali secret `RUNNER_PASSWORD` ditetapkan; PIN Chrome Remote Desktop bukan password OS. Pada workflow Cinnamon, auto-lock/screensaver dan shortcut Lock Screen `Ctrl+Alt+L` dikonfigurasi nonaktif. Jika sesi Cinnamon telanjur terkunci, hentikan run dan jalankan workflow baru setelah perubahan tersedia—jangan mengandalkan PIN CRD untuk membuka layar Linux.
Password OS dibuat acak per run dan tidak ditampilkan, tetapi `sudo` tetap
bekerja lewat aturan NOPASSWD. Install lewat `apt`, `snap` tidak tersedia
(sengaja dihapus), atau pakai AppImage/Flatpak manual.

## Kenapa `snap` tidak ada?

Snapd dihapus untuk menghemat waktu & ruang build, dan karena beberapa paket
transisi (thunderbird/firefox) memaksa unduhan dari Snap Store yang bisa membuat
build menggantung lama. Pakai `.deb`, Flatpak, atau versi resmi dari vendor
(Chrome, VS Code) yang sudah disiapkan workflow.

## Bagaimana cara mengubah PIN?

Buat repository secret bernama `CRD_PIN` dengan nilai minimal 6 digit
(**Settings → Secrets and variables → Actions → New repository secret**).
Kalau tidak diisi, PIN default `123456`. **Di repo publik, secret ini wajib dan
PIN `123456` ditolak** — validasi fail-fast di awal job menggagalkan run dalam
hitungan detik bila secret belum ada atau masih default.

## Kenapa nama device-nya "gnome" / "cinnamon"?

Workflow sengaja meng-override `--name` menjadi `gnome` (varian GNOME) atau
`cinnamon` (varian Cinnamon) supaya mudah dikenali di daftar perangkat Remote
Access. Kalau tidak, namanya akan berupa hostname acak milik runner. Nama device
dapat diubah lewat environment `CRD_WEB_DEVICE` pada step otorisasi.

## Kenapa kode auth baru diminta setelah desktop siap?

Kode `--code=...` dari halaman `headless` bersifat **sekali pakai** dan cepat
kedaluwarsa. Instalasi desktop memakan **20–40 menit**, jadi kalau kode diambil
di awal, kode sudah mati saat registrasi.

Workflow baru menunggu desktop siap, lalu menampilkan **form web**. Anda baru
membuat kode setelah itu, lalu langsung paste ke form. Dengan begitu kode segar
saat dipakai.

## Bagaimana cara authorize di workflow GNOME 24.04 / Wayland BETA / Cinnamon 26?

1. Jalankan salah satu workflow (**GNOME 24.04**, **GNOME 26 + CRD (Wayland
   BETA)**, atau **Cinnamon 26**) tanpa input auth.
2. Tunggu sampai log menampilkan `[OK] FORM OTORISASI SIAP` (±20–40 menit).
3. Buka URL form dari log atau **Job Summary**, lalu salin **kunci E2E**
   (`XXXX-XXXX-XXXX-XXXX`) dari log/Summary yang sama.
4. Di tab lain, buka <https://remotedesktop.google.com/headless>, lalu
   **Begin → Next → Authorize**.
5. Copy **seluruh** perintah **Debian Linux**, paste ke form, masukkan kunci
   E2E, lalu submit.
6. Setelah `[OK] CHROME REMOTE DESKTOP READY`, buka
   <https://remotedesktop.google.com/access> dan pilih device `gnome` atau
   `cinnamon` sesuai workflow.

## Fitur apa saja yang ada di form web?

Form web memakai layout responsif dua kolom dengan tema **grayscale monokrom**
(Auto / Light / Dark) dan toggle bahasa **ID / EN**. Panduan 4 langkah, status
registrasi, hitung mundur, progress bar, dan validasi format perintah tampil
langsung di halaman. Tersedia tombol **Paste**, **Clear**, **Copy device name**,
serta shortcut <kbd>Ctrl</kbd>/<kbd>Cmd</kbd>+<kbd>Enter</kbd> untuk submit.
Setelah berhasil, form diganti panel sukses berisi nama device dan tautan Remote
Access. Preferensi bahasa/tema disimpan di `localStorage`; perintah dan kode
OAuth tidak disimpan di browser.

## Kalau kode auth gagal, apakah harus re-run workflow?

**Tidak**, selama window otorisasi masih berjalan (±30 menit repo private,
±15 menit repo publik — di repo publik submit dibatasi maksimal 3x per run;
timer dihitung ulang saat URL utama berganti karena failover/restart tunnel).
Setelah registrasi gagal, form aktif lagi. Ambil kode **baru** di halaman
headless, lalu submit lagi ke form yang sama. Workflow akan mencoba
mendaftarkan kode baru tanpa re-run.

Re-run baru diperlukan kalau:
- window otorisasi habis,
- semua provider tunnel gagal dibuat/diverifikasi,
- atau workflow sudah berhenti.

## Apa itu form web dan tunnel multi-provider?

Form web adalah halaman kecil yang dijalankan workflow di dalam runner
(`127.0.0.1`) dan diekspos lewat `scripts/lib/tunnel-manager.py`. Manager
menyalakan beberapa provider secara paralel:

- **Cloudflare Named Tunnel** (prioritas 1, opsional) bila secret
  `CLOUDFLARE_TUNNEL_TOKEN` + `CLOUDFLARE_TUNNEL_HOSTNAME` diisi; tunnel
  remote-managed di Cloudflare harus memakai public hostname itu dengan ingress
  `http://localhost:8787`;
- **Tailscale Funnel** (prioritas 2, opsional) bila secret `TS_AUTHKEY` diisi;
  tailnet harus mengaktifkan HTTPS + Funnel (node attribute `funnel` di ACL).
  Hostname default `crd-auth-NNNN`, atau set variable repo `CRD_TS_HOSTNAME`
  (label hostname tanpa domain); URL akhir `https://<hostname>.<tailnet>.ts.net`;
- **localhost.run** (`https://<acak>.app.lhr.life`);
- **Pinggy** (`https://<acak>.run.pinggy-free.link`);
- **Cloudflare quick tunnel** (`https://<acak>.trycloudflare.com`).

Setiap kandidat diverifikasi dari luar lewat DNS + HTTPS + `/api/health`
dengan **nonce per-run** sebelum URL boleh diumumkan, sehingga halaman
perantara provider atau DNS yang belum terbit tidak lolos. Kandidat dengan
prioritas terbaik menjadi jalur utama; sisanya tetap hangat sebagai cadangan
dan failover otomatis bila jalur utama gagal. Provider gratis tidak punya SLA.
Variable repo `CRD_TUNNEL_PROVIDERS` dapat memilih/mengurutkan provider, mis.
`owned,tailscale,localhost.run,pinggy,cloudflare`.

## Apakah form web aman? Siapa yang bisa submit?

URL form memakai **token acak 128-bit di fragmen `#`** (tidak dikirim ke server
tunnel) yang wajib dikirim sebagai header `X-CRD-Token`; tanpa token yang benar
server mengembalikan 404. Perintah `start-host` dienkripsi **E2E di browser**
(WebCrypto PBKDF2-SHA256 120.000 iterasi + AES-256-CBC + HMAC-SHA256) dengan
**kunci E2E 16 karakter** (`XXXX-XXXX-XXXX-XXXX`) yang tampil di log/Job
Summary; server menolak kunci yang salah dengan 400. Server hanya mendengarkan
di `127.0.0.1`; satu-satunya jalan masuk adalah tunnel. Perintah yang masuk
juga divalidasi ketat (harus `start-host`, tidak boleh mengandung metakarakter
shell). Validasi yang sama dijalankan di browser sebagai peringatan awal,
tetapi server tetap menjadi penentu akhir. Perintah dan kode OAuth tidak
disimpan di `localStorage`; hanya preferensi bahasa/tema yang disimpan.

Tetap ada risiko: **siapa pun yang mengetahui URL dan kunci E2E selama window
otorisasi bisa mengirim perintah**. Di repo **publik**, URL dan kunci E2E
terlihat di log dan Job Summary publik selama run. Karena itu:

- **repo private tetap disarankan** — URL dan kunci E2E hanya terlihat oleh Anda;
- di repo publik, workflow **mewajibkan konfirmasi** `confirm_public`,
  memangkas window jadi ±15 menit, **menolak PIN default**, membatasi submit
  (10/menit, maks 3 per run), dan menampilkan banner risiko di halaman form —
  tapi risikonya tidak bisa dihilangkan dan **Anda yang menanggung**;
- jangan bagikan URL form maupun kunci E2E,
- tutup tab setelah selesai.

Fork dari repo publik tetap publik dan tidak bisa dijadikan private — untuk
jalur aman, gunakan **Use this template → Create a new repository → Private**,
atau buat repo private baru lalu push kode ini.

Akses CRD tetap memerlukan login akun Google Anda **dan** PIN.

## Apakah orang lain bisa masuk ke desktop saya?

Tidak tanpa akses ke akun Google yang dipakai untuk registrasi **dan** PIN.
Namun, kalau seseorang sempat memakai URL form untuk mendaftarkan device ke akun
Google **miliknya**, device itu menjadi miliknya. Karena itu URL form dan kunci E2E harus
dirahasiakan selama window otorisasi — dan di repo publik (keduanya terbaca
siapa pun) risiko ini **nyata dan ditanggung sendiri**.

## Bisakah menjalankan lebih dari satu sesi sekaligus?

Bisa, jalankan workflow beberapa kali. Tapi perhatikan batas bersamaan akun
GitHub dan pastikan sumber daya runner mencukupi. Setiap run adalah mesin
terpisah.

## Kenapa resolusi terkunci (1280x720 / 1024x768)?

Cinnamon 26 memakai resolusi `1024x768` (4:3, mengikuti lingkungan pengguna),
sedangkan varian GNOME (24.04 & 26 Wayland) memakai `1280x720` (16:9). Varian
X11 mendaftarkan mode ini lewat `xrandr`/RandR pada sesi CRD headless lalu
menerapkannya, sehingga tetap konsisten saat shell di-reload. Workflow Wayland
BETA memakai virtual monitor `1280x720` langsung di GNOME Shell. Ubah lewat
**Settings → Displays** untuk kebutuhan sementara.

## Bagaimana memperbarui private copy saya dengan perbaikan terbaru?

Private copy tidak menerima update otomatis. Tarik perubahan dari repo sumber
secara manual, misalnya:

```bash
git remote add upstream https://github.com/ArchDityaa/gnome-crd.git
git fetch upstream
git merge upstream/main
```

Perubahan pada `.github/workflows/` dan `scripts/` akan ikut masuk.

## Kenapa build pertama lama?

Karena harus mengunduh dan memasang desktop (GNOME atau Cinnamon), Chrome, VS
Code, CRD, theme, dan font (beberapa GB). Setelah run pertama, cache `.deb`
tersimpan sehingga run berikutnya (dan re-run) jauh lebih cepat.

## Apa beda antar workflow?

- **`gnome24.yml` (GNOME 24.04)** — varian utama, runner `ubuntu-24.04`, sesi
  GNOME X11, form otorisasi web setelah desktop siap, device `gnome`, tema
  Catppuccin + wallpaper + shortcut Safe Upgrade di Desktop.
- **`cinnamon.yml` (Cinnamon 26)** — runner `ubuntu-26.04`, Cinnamon 6.4 X11 +
  Nemo + Muffin, form otorisasi web yang sama, device `cinnamon`, tema
  Catppuccin + ikon Zafiro Nord Dark Black + wallpaper, Desktop bersih tanpa
  shortcut aplikasi.
- **`gnome26-wayland-beta.yml` (GNOME 26 + CRD, Wayland BETA)** — eksperimental,
  runner `ubuntu-26.04`, GNOME Shell Wayland headless, desktop **vanilla**
  (tanpa tema/shortcut, wallpaper default), virtual monitor 1280x720.
- Alur lama `gnome.yml` sudah **dihapus** dari repo.

## Kenapa animasi Cinnamon tidak muncul di sesi CRD?

Cinnamon 6.4 bisa mematikan animasi/efek saat mendeteksi **software rendering**
(llvmpipe di runner GitHub tanpa GPU). Berbeda dari GNOME Shell, Cinnamon tidak
punya override `global.force_animations`, jadi bila efek dimatikan itu perilaku
normal. Workflow tetap menyetel `CINNAMON_SLOWDOWN_FACTOR=2`
(`St.Settings.slow_down_factor=2`) sehingga saat animasi aktif, seluruh easing
St dan timeline Tweener berjalan **2x lebih lambat dan halus** (jendela, menu,
workspace, overview).

## Layar Cinnamon hitam setelah connect, apa yang harus dilakukan?

Coba sesi `cinnamon2d` sebagai fallback. Edit
`~/.chrome-remote-desktop-session`, ganti baris exec menjadi
`exec /usr/bin/cinnamon-session --session cinnamon2d`, lalu
`sudo systemctl restart chrome-remote-desktop@runner`. Sesi 2D memakai software
rendering eksplisit dan lebih toleran terhadap driver virtual.

## Apakah bisa diakses lewat VNC/RDP, bukan Chrome Remote Desktop?

Bisa, tapi tidak disiapkan oleh repo ini secara default. Sesi desktop (GNOME atau
Cinnamon) sudah berjalan X11 headless; Anda tinggal memasang `x11vnc`/`tigervnc`
di dalam sesi dan meneruskan portnya lewat tunnel. Di luar cakupan repo ini.

## Sesi saya putus saat menjalankan `apt upgrade`, kenapa?

`apt upgrade` memicu needrestart yang me-restart `chrome-remote-desktop@runner`
dan/atau `gnome-shell`/`cinnamon`. Gunakan `sudo safe-upgrade` (sudah dipasang;
shortcut Desktop hanya ada di workflow GNOME 24.04, Cinnamon 26 & Wayland BETA
bersih tanpa shortcut) yang mencegah restart otomatis.

## Apakah GNOME 26 Wayland benar-benar bisa diakses lewat Chrome Remote Desktop?

Ya. Pada **7 November 2026** sesi GNOME Shell 50.1 Wayland headless di Ubuntu
26.04 berhasil diakses lewat Chrome Remote Desktop 157 dengan video **AV1
±60 fps**, audio PipeWire, input keyboard/mouse, dan animasi aktif. Bukti dan
detail lengkap ada di [`docs/wayland-crd.md`](wayland-crd.md).

Catatan: mode Wayland CRD masih **eksperimental di upstream**. Jika layar
sempat blank (host crash saat EI reconnect), tunggu 1–2 menit lalu reconnect —
workflow me-restart host otomatis. Kalau butuh jalur yang sudah lama stabil,
gunakan workflow **GNOME 24.04 (X11)**.

## Codec video apa yang dipakai — selalu AV1 dan 60 fps?

CRD menegosiasikan codec dan frame rate secara **adaptif**. Pada sesi uji
teramati **AV1 ±60 fps** di Wi-Fi 5G. Jika klien/CPU tidak mendukung AV1, CRD
memakai codec lain yang tersedia (mis. VP8/VP9/H.264). Fps dipengaruhi jaringan,
kemampuan decode klien, resolusi 1280x720, dan beban CPU runner (software
rendering).

## Apakah audio ikut lewat Chrome Remote Desktop?

Ya, audio memakai instance PipeWire milik CRD (`crd_audio`). Aplikasi di sesi
GNOME mengirim audio ke sink `chrome_remote_desktop_session`, lalu CRD
meneruskannya lewat WebRTC. Pastikan ikon audio di klien CRD tidak mute dan
volume desktop tidak 0. Cara cek ada di
[troubleshooting #16](troubleshooting.md#16-audio-tidak-terdengar-di-wayland).

## Kenapa layar GNOME 26 Wayland sempat blank?

Chrome Remote Desktop dapat berhenti dengan fatal error saat sesi EI Mutter
hilang:

```
FATAL remoting/host/linux/gnome_remote_desktop_session.cc:319
Failed to reconnect to EI session
```

Workflow memitigasi dengan memantau crash dump dan me-restart
`chrome-remote-desktop@runner`. Jika layar blank: tunggu 1–2 menit, reconnect,
atau jalankan ulang. Detail di
[troubleshooting #15](troubleshooting.md#15-wayland-layar-hitamblank-setelah-connect).
