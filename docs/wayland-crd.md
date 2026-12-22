# GNOME 26 Wayland di Chrome Remote Desktop — Terverifikasi

**Status: TERVERIFIKASI — 7 November 2026.**
Sesi **GNOME Shell 50.1 Wayland headless** di Ubuntu 26.04 berhasil diakses lewat
**Chrome Remote Desktop 157** secara mulus: video **AV1 ±60 fps**, audio lewat
PipeWire, input keyboard/mouse, dan animasi desktop aktif.

> Mode Wayland di Chrome Remote Desktop masih **eksperimental di sisi upstream**.
> Dokumen ini mencatat konfigurasi yang terbukti bekerja, bukti pengujian, dan
> batasannya — bukan klaim bahwa seluruh kombinasi klien/jaringan akan identik.

| Item | Detail |
|---|---|
| Workflow | [`.github/workflows/gnome26-wayland-beta.yml`](../.github/workflows/gnome26-wayland-beta.yml) |
| Run bukti | [42378799566](https://github.com/ArchDityaa/gnome-crd/actions/runs/42378799566) |
| Commit | [`31c0baa`](https://github.com/ArchDityaa/gnome-crd/commit/31c0baa) |
| Tanggal uji | 7 November 2026, 20:50 WIB |
| Device CRD | `gnome` |
| Runner | `ubuntu-26.04` |

---

## 1. PENTING: Visibilitas repo — private disarankan, publik dengan konfirmasi

Workflow ini menampilkan **URL form otorisasi (token di fragmen `#`) dan kunci
E2E** di log dan Job Summary, lewat manager multi-provider (Cloudflare
Named/Tailscale bila secret diisi, localhost.run, Pinggy, Cloudflare quick). Di
repo publik, siapa pun yang memiliki link repo bisa membaca log tersebut —
termasuk token dan kunci E2E yang memungkinkan pengambilalihan sesi CRD. Karena
itu:

- **Repo private** tetap jalur yang disarankan (aman): workflow langsung
  berjalan.
- **Repo publik** diizinkan hanya setelah konfirmasi eksplisit: centang input
  **`confirm_public`** pada form *Run workflow* (step pertama:
  `Wajib konfirmasi risiko mode publik`). Mitigasi otomatis aktif — window
  otorisasi dipangkas 30 → 15 menit, PIN default `123456` **ditolak** (wajib
  secret `CRD_PIN`), submit di-rate-limit dan dibatasi 3x per run, serta banner
  risiko tampil di halaman form. **Risiko pembajakan sesi tetap ada dan Anda
  yang menanggungnya.**
- Untuk jalur aman, gunakan **Use this template → Create a new repository →
  Private** (bukan fork — fork dari repo publik tetap publik), aktifkan
  **Actions**, lalu jalankan workflow **GNOME 26 + CRD (Wayland BETA)**.

PIN CRD default `123456` di repo private; **di repo publik PIN default ditolak**
— wajib secret GitHub `CRD_PIN` (min. 6 digit, bukan 123456). Password OS
`runner` diacak per run (bisa dioverride dengan secret `RUNNER_PASSWORD`) dan
`sudo` dikonfigurasi NOPASSWD untuk `safe-upgrade`.

---

## 2. Ringkasan hasil

| Aspek | Hasil | Catatan |
|---|---|---|
| Desktop | GNOME Shell **50.1** Wayland headless | Virtual monitor `1280x720` |
| Akses | Chrome Remote Desktop **157.0.8103.19** | Mode `CHROME_REMOTE_DESKTOP_USE_WAYLAND=GNOME` |
| Codec video | **AV1** | Teramati di klien CRD; negosiasi adaptif |
| Frame rate | **±60 fps** | Diamati pada Wi-Fi 5G; tergantung klien/jaringan |
| Audio | Didukung | PipeWire CRD, sink `chrome_remote_desktop_session` |
| Input | Keyboard + mouse | Mutter RemoteDesktop / EI |
| Animasi | Aktif dan mulus | `global.force_animations`, `slow_down_factor=2.5` |
| Tampilan | Ubuntu dark | Wallpaper `ubuntu-wallpaper-d.png`, ikon/kursor Yaru, font Ubuntu Sans |
| Runner | `ubuntu-26.04` | Ubuntu 26.04.1 LTS (Resolute Raccoon) |
| Batas waktu job | 360 menit (±6 jam) | Instance sekali pakai per run |

**Versi lingkungan uji:**

| Komponen | Versi |
|---|---|
| Ubuntu | 26.04.1 LTS |
| GNOME Shell | 50.1-0ubuntu1.5 |
| Mutter | 50.1-0ubuntu2.5 |
| Chrome Remote Desktop | 157.0.8103.19 |
| PipeWire | 1.6.2-1ubuntu1.2 |

> AV1, ±60 fps, dan kelancaran animasi adalah **hasil pengamatan pengguna** pada
> sesi uji di atas. CRD memilih codec/frame rate secara adaptif; jaringan,
> perangkat klien, dan beban CPU runner dapat mengubah hasilnya.

**Action yang dipakai (pinned ke commit SHA):**

| Action | Versi | SHA |
|---|---|---|
| `actions/checkout` | v7.0.1 | `3d3c42e5aac5ba805825da76410c181273ba90b1` |
| `actions/cache/restore` | v6.1.0 | `55cc8345863c7cc4c66a329aec7e433d2d1c52a9` |
| `actions/cache/save` | v6.1.0 | `55cc8345863c7cc4c66a329aec7e433d2d1c52a9` |
| `actions/upload-artifact` | v7.0.2 | `cf430e030ddbb5b0abf93d22962f4752f3646cd9` |

Pinning ke SHA mencegah supply-chain attack melalui tag yang bisa digeser.

**Tuning performa runner (step *System Performance Tuning*):** setelah
`Prepare System`, workflow menerapkan `sysctl` live — `vm.swappiness=10`,
`vm.vfs_cache_pressure=50`, `vm.dirty_background_ratio=5`, `vm.dirty_ratio=10`,
`vm.dirty_writeback_centisecs=300`, `vm.dirty_expire_centisecs=2000`,
`vm.watermark_scale_factor=5`, `net.core.netdev_max_backlog=2000` — lalu
memasang dan mengaktifkan `irqbalance` (best-effort) agar interupsi hardware
tersebar ke 4 core CPU. Semua bersifat **runtime**: tanpa restart, tanpa
mematikan proses, dan **aman untuk CRD** (tidak ada `systemctl restart` pada
`chrome-remote-desktop@runner`). Karena runner GitHub-hosted bersifat ephemeral,
pengaturan hilang setelah job selesai — yang memang diinginkan. Rasional tiap
parameter dan cara revert: **[performance.md](performance.md)**.

---

## 3. Bukti

Frame berikut direkam otomatis oleh workflow (step *Capture desktop proof*)
tepat setelah verifikasi, melalui `org.gnome.Shell.Screencast` — jalur terpisah
dari stream CRD. Dialog **Welcome** GNOME masih terbuka karena ini sesi baru;
di baliknya terlihat wallpaper Ubuntu dark, dock, dan desktop yang sudah
dirender oleh compositor Wayland.

![Bukti render GNOME 26 Wayland](images/wayland-proof-2026-11-07.png)

Bukti pendukung:

- Run: <https://github.com/ArchDityaa/gnome-crd/actions/runs/42378799566>
- Artifact: `desktop-proof-42378799566` (PNG + WebM)
- Log workflow menandai `[OK] CHROME REMOTE DESKTOP READY`,
  `[OK] Wallpaper + tampilan default Ubuntu`, dan `[HEARTBEAT]` keep-alive.

> Artifact GitHub hanya disimpan 3 hari; gambar di atas sudah dikomit agar bukti
> tetap ada. Untuk mencari run terbaru: Actions → "GNOME 26 + CRD (Wayland BETA)"
> → pilih run terakhir.

---

## 4. Arsitektur

```mermaid
flowchart LR
    B["Browser<br/>Chrome Remote Desktop"] <-->|"WebRTC<br/>video AV1 + audio"| H["CRD host<br/>chrome-remote-desktop"]
    H <-->|"PipeWire crd_audio<br/>screen + audio"| P["PipeWire + WirePlumber<br/>instance CRD"]
    P -->|"ScreenCast"| M["Mutter / GNOME Shell 50<br/>headless + virtual monitor"]
    H -->|"EI / RemoteDesktop<br/>input"| M
    M <--> X["Xwayland<br/>Chrome, VS Code, app X11"]
    M --> A["Aplikasi Wayland"]
```

Alur singkat:

1. systemd user unit menjalankan
   `gnome-shell --mode=ubuntu --wayland --headless --virtual-monitor 1280x720`.
2. Drop-in CRD menyalakan mode Wayland:
   `CHROME_REMOTE_DESKTOP_USE_WAYLAND=GNOME`, `XDG_SESSION_TYPE=wayland`,
   serta software rendering (`LIBGL_ALWAYS_SOFTWARE=1`).
3. CRD menjalankan `gnome-session --session=ubuntu`; shell membuat satu virtual
   monitor dan meng-*export* `WAYLAND_DISPLAY` ke systemd user.
4. Mutter menyediakan **ScreenCast** (video) dan **RemoteDesktop/EI** (input)
   lewat API privat GNOME. CRD mengonsumsinya melalui instance PipeWire
   `crd_audio`.
5. CRD mengirim video/audio ke browser lewat WebRTC; codec video dinegosiasikan
   otomatis (AV1 bila klien mendukung).
6. Aplikasi X11 (Chrome, VS Code) berjalan lewat Xwayland; aplikasi Wayland
   native berjalan langsung di shell.

---

## 5. Apa yang membuat ini berhasil

### 5.1 Mode Wayland CRD

Ubuntu 26.04/GNOME 50 tidak lagi menyediakan sesi X11. Workflow karena itu
memakai mode Wayland eksperimental CRD:

```
CHROME_REMOTE_DESKTOP_USE_WAYLAND=GNOME
```

CRD memanggil `gnome-session`, menunggu socket Wayland aktif, lalu menyalakan
host-nya. Wrapper `/usr/local/bin/gnome-session` memastikan sesi `ubuntu`
dipakai (bukan `gnome` yang tidak punya mode shell di Ubuntu 26.04).

### 5.2 Converter video PipeWire

Instance PipeWire milik CRD (`crd_audio`) pada awalnya hanya memetakan
`audio.convert` di `context.spa-libs`. Akibatnya, ketika format video Mutter dan
consumer CRD berbeda, link bisa gagal dengan:

```
pipewire remote error: id:2 no more input formats
```

Workflow menambahkan mapping standar ke template CRD sebelum host dijalankan:

```
video.convert.* = videoconvert/libspa-videoconvert
```

Dengan converter tersedia, PipeWire dapat menyisipkan adapter dan negosiasi
video tidak lagi gagal.

### 5.3 Tampilan Ubuntu eksplisit lewat dconf

CRD memaksa `XDG_CURRENT_DESKTOP=GNOME` untuk sesi GNOME Wayland. Artinya
override Ubuntu (`[org.gnome.desktop.background:ubuntu]` dan
`[org.gnome.desktop.interface:ubuntu]`) **tidak** dipakai. Tanpa penanganan,
`picture-uri(-dark)` jatuh ke `adwaita-*.jxl` yang tidak terpasang dan layar
menjadi biru solid `#023c88`.

Workflow menulis `/etc/dconf/db/local.d/96-crd-ubuntu-look`:

- `picture-uri` → `warty-final-ubuntu.png` (light)
- `picture-uri-dark` → `ubuntu-wallpaper-d.png` (dark)
- `primary-color` / `secondary-color` → `#2c001e` (fallback aubergine, bukan biru)
- `icon-theme` / `cursor-theme` → `Yaru`
- `font-name` → `Ubuntu Sans 11`, `document-font-name` → `Sans 11`,
  `monospace-font-name` → `Ubuntu Sans Mono 11`

Ditambah `97-crd-dark-mode` untuk `color-scheme='prefer-dark'` dan
`gtk-theme='Yaru-dark'`.

### 5.4 Animasi di software rendering

Mutter mendeteksi rendering software (llvmpipe) dan menonaktifkan animasi.
Workflow memasang ekstensi `force-animations@software-rendering` yang menyetel
`global.force_animations = true` dari dalam shell, dengan
`slow_down_factor=2.5`. Hasilnya animasi overview/minimize/workspace tetap
berjalan mulus walau tanpa GPU.

### 5.5 Watchdog crash EI

Chrome Remote Desktop dapat mati dengan fatal error bila sesi EI Mutter hilang:

```
FATAL remoting/host/linux/gnome_remote_desktop_session.cc:319
Failed to reconnect to EI session:
Object does not exist at path /org/gnome/Mutter/RemoteDesktop/Session/...
```

Keep-alive memantau `/run/user/<uid>/crd_crashpad/completed/*.dmp`. Bila muncul
dump baru, workflow mencatat insiden dan me-restart
`chrome-remote-desktop@runner` (maksimal sekali per 2 menit), sehingga capture
bisa pulih tanpa re-run.

### 5.6 Verifikasi yang tidak menipu

Step *Verify Installation* memeriksa hal yang benar-benar dikontrol workflow:

- file wallpaper benar-benar ada di disk (bukan sekadar string URI);
- nilai `picture-uri`/`picture-uri-dark` sesuai;
- ikon/kursor/font = Yaru/Ubuntu Sans;
- `color-scheme` = `prefer-dark`, `gtk-theme` = `Yaru-dark`;
- service CRD aktif dan socket Wayland ada.

`XDG_CURRENT_DESKTOP=GNOME` hanya dicetak sebagai info — itu memang dipaksa CRD,
bukan indikator wallpaper.

---

## 6. Video, codec, dan performa

- **AV1**: CRD/WebRTC menegosiasikan codec terbaik yang didukung kedua sisi.
  Pada sesi uji, klien memakai AV1. Bila klien/CPU tidak mendukung AV1, CRD akan
  memakai codec lain yang tersedia (mis. VP8/VP9/H.264) — kualitas dan fps
  mengikuti negosiasi.
- **±60 fps**: teramati di Wi-Fi 5G. Faktor yang memengaruhi: bandwidth dan
  latency jaringan, kemampuan decode klien, resolusi 1280x720, serta beban CPU
  runner (rendering software).
- **Software rendering**: runner tanpa GPU memakai llvmpipe. Karena itu
  `LIBGL_ALWAYS_SOFTWARE=1`/`MUTTER_DEBUG_FORCE_SOFTWARE_RENDER=1` diset dan
  animasi dipaksa aktif lewat ekstensi.
- **Resolusi**: virtual monitor tetap `1280x720` (fixed, bukan resolusi dinamis).

Tips bila fps turun: gunakan jaringan kabel/5G yang stabil, tutup tab berat di
klien, pastikan hardware acceleration browser aktif, dan hindari menjalankan
banyak aplikasi berat di sesi.

---

## 7. Audio

Audio memakai instance PipeWire milik CRD, terpisah dari PipeWire sistem:

| Variabel | Nilai |
|---|---|
| `PIPEWIRE_REMOTE` | `crd_audio/pipewire` |
| `PULSE_RUNTIME_PATH` | `/run/user/<uid>/crd_audio` |
| `PULSE_SINK` | `chrome_remote_desktop_session` |
| `CHROME_REMOTE_DESKTOP_AUDIO_PIPE` | `/run/user/<uid>/crd_audio/fifo_output` |

Alur: aplikasi (PipeWire/WirePlumber di sesi GNOME) → sink
`chrome_remote_desktop_session` → CRD host → WebRTC → browser.

Cek cepat **di dalam sesi** (Terminal GNOME):

```bash
pactl info | grep -E 'Server Name|Default Sink'
pw-link -l | grep chrome_remote_desktop_session
# mainkan suara uji
paplay /usr/share/sounds/ubuntu/stereo/bell.ogg
```

Dari host/workflow (di luar sesi):

```bash
sudo -u runner env \
  XDG_RUNTIME_DIR=/run/user/$(id -u runner) \
  PULSE_RUNTIME_PATH=/run/user/$(id -u runner)/crd_audio \
  PIPEWIRE_REMOTE=crd_audio/pipewire \
  pw-link -l
```

Jika belum terdengar:

1. Pastikan ikon **audio/speaker** di klien Chrome Remote Desktop tidak mute.
2. Cek volume di dalam desktop dan volume tab browser.
3. Pastikan `pactl info` menunjuk sink `chrome_remote_desktop_session`.
4. Lihat [troubleshooting #16](troubleshooting.md#16-audio-tidak-terdengar-di-wayland).

> Status audio: pipeline terpasang dan dipakai sesi. Verifikasi end-to-end
> bergantung pada klien (toggle audio) dan perangkat output Anda.

---

## 8. Cara menjalankan & memverifikasi

1. Buat **private copy** via **Use this template → Private** (bukan fork) dan
   aktifkan **Actions**. Alternatif repo publik: centang `confirm_public` saat
   *Run workflow* dan siapkan secret `CRD_PIN` non-default.
2. (Opsional) Tambah secret `CRD_PIN` (min. 6 digit), `RUNNER_PASSWORD`, serta
   `CLOUDFLARE_TUNNEL_TOKEN` + `CLOUDFLARE_TUNNEL_HOSTNAME` atau `TS_AUTHKEY`
   untuk tunnel milik sendiri (lihat README bagian *Tunnel milik sendiri*).
3. Jalankan workflow **GNOME 26 + CRD (Wayland BETA)** (±20–40 menit).
4. Buka URL form dari log/Job Summary, authorize lewat form dengan kunci E2E,
   lalu connect ke device `gnome`.
5. Setelah `[OK] CHROME REMOTE DESKTOP READY`, tunggu ±1–2 menit sebelum
   connect pertama agar host/EI dan PipeWire settle.
6. Jika layar sempat blank, tunggu 1–2 menit lalu reconnect — watchdog akan
   me-restart host bila terdeteksi crash.

Verifikasi di dalam sesi:

```bash
systemctl --user status org.gnome.Shell@ubuntu.service
pgrep -a gnome-shell
echo "$XDG_SESSION_TYPE"          # wayland
pw-link -l                        # link gnome-shell <-> chrome-remote-desktop-host
gsettings get org.gnome.desktop.background picture-uri-dark
gsettings get org.gnome.desktop.interface icon-theme
journalctl --user -u org.gnome.Shell@ubuntu.service -n 50 --no-pager
```

Di workflow, cari penanda:

- `[OK] CHROME REMOTE DESKTOP READY (WAYLAND BETA)`
- `[OK] Wallpaper + tampilan default Ubuntu (file ada, bukan Adwaita)`
- `[HEARTBEAT] ... shell PID ... portal-gnome: active`
- artifact `desktop-proof-<run_id>` untuk frame compositor.

---

## 9. Troubleshooting Wayland

### 9.1 Workflow gagal pada step "Wajib konfirmasi risiko mode publik"

**Penyebab:** Repo publik tanpa konfirmasi risiko. URL form otorisasi berisi
token dan kunci E2E, dan akan terbaca publik.

**Solusi:** Pilih salah satu:
- jalur aman — buat private copy via **Use this template → Private** (bukan
  fork), lalu jalankan ulang workflow di sana; atau
- jalur publik — centang input **`confirm_public`** saat *Run workflow* dan
  siapkan secret **`CRD_PIN`** non-default (PIN `123456` ditolak di mode
  publik). Risiko pembajakan sesi Anda tanggung sendiri.

### 9.2 Wayland socket tidak muncul / `WAYLAND_DISPLAY` kosong

CRD menunggu socket Wayland aktif sebelum host dijalankan. Bila socket tidak
muncul dalam ~90 detik, compositr GNOME headless gagal start.

**Cek di dalam sesi (jika bisa connect):**

```bash
systemctl --user show-environment | grep WAYLAND_DISPLAY
ls -S /run/user/$(id -u runner) | grep wayland
```

**Solusi:**

1. Pastikan file override `10-headless-beta.conf` memakai
   `--virtual-monitor 1280x720` (jangan biarkan 1920x1080 — lebih berat dan
   memicu lag pada klien/layar kecil).
2. Cek log shell: `journalctl --user -u org.gnome.Shell@ubuntu.service -n 100`.
3. Jika sessi baru dan dialog Welcome masih menyala, tunggu 1–2 menit lalu
   reconnect.

### 9.3 CRD host FATAL: EI session hilang

Sesi EI Mutter hilang (mis. setelah client disconnect) dapat menyebabkan host
CRD mati dengan fatal error. Workflow memantau crash dump dan me-restart
`chrome-remote-desktop@runner` otomatis (maks 1x per 2 menit).

**Recovery manual:**

```bash
sudo systemctl restart chrome-remote-desktop@runner
```

Lalu tunggu 1–2 menit dan reconnect lewat klien CRD. Jika masih gagal, jalankan
ulang workflow.

### 9.4 PipeWire: "no more input formats"

Beberapa consumer CRD gagal karena format video Mutter dan consumer tidak
cocok. Workflow sudah menambahkan mapping `video.convert` ke template CRD.

**Cek di dalam sesi:**

```bash
pw-link -l | grep chrome_remote_desktop_session
```

Jika link tidak ada atau error, pastikan template CRD sudah dimuat ulang:
`sudo systemctl restart chrome-remote-desktop@runner`.

### 9.5 AV1 tidak ternegosiasi / fps turun

CRD menegosiasikan codec secara adaptif. Bila klien atau CPU tidak mendukung
AV1, codec lain (VP8/VP9/H.264) akan dipakai.

**Tips:** gunakan jaringan kabel/5G stabil, tutup tab berat di klien, pastikan
hardware acceleration browser aktif, dan hindari banyak aplikasi berat di sesi.

### 9.6 Audio tidak terdengar di Wayland

Lihat bagian **7. Audio** dan [troubleshooting #16](troubleshooting.md#16-audio-tidak-terdengar-di-wayland).

Pastikan sink default adalah `chrome_remote_desktop_session` dan audio tidak
mute di klien CRD.

### 9.7 Layar blank setelah connect

Normal pada sesi baru. Tunggu 1–2 menit agar host/EI/PipeWire settle, lalu
reconnect. Watchdog akan me-restart host otomatis saat mendeteksi crash.

### 9.8 Device "gnome" duplikat

Workflow menggunakan concurrency group `crd-desktop-gnome` dengan
`cancel-in-progress: false`, tetapi **jangan jalankan dua run secara
bersamaan** — device CRD "gnome" bisa duplikat dan kode otorisasi saling
menimpa. Jalankan satu run pada satu waktu.

### 9.9 Batas 6 jam per run

Runner GitHub-hosted memiliki batas job 360 menit. Sesi CRD hidup ±6 jam per
run, lalu job berakhir. Untuk sesi lebih lama, jalankan ulang workflow.

---

## 10. Batasan & known issues

- **Mode Wayland CRD masih eksperimental upstream.** Perilaku bisa berubah
  antar versi CRD/Mutter/PipeWire.
- **Crash EI reconnect.** Bila objek
  `/org/gnome/Mutter/RemoteDesktop/Session/...` hilang (mis. setelah client
  disconnect), CRD dapat FATAL dan host mati. Workflow memitigasi dengan
  restart otomatis + pengamatan crash dump. Jika layar blank: tunggu,
  reconnect, atau jalankan ulang.
- **Negosiasi format video Mutter 50.** Beberapa consumer bisa gagal dengan
  `no more input formats`; mapping `video.convert` di PipeWire CRD membantu
  menyediakan adapter.
- **Batas 6 jam per run**, instance sekali pakai, dan virtual monitor tetap
  `1280x720`.
- **AV1/60 fps tidak dijamin.** Adaptif terhadap klien, jaringan, dan CPU.
- **HDR belum didukung** pada kombinasi ini.
- **Dialog Welcome GNOME** muncul pada login pertama sesi baru; tutup dengan
  **Next/Skip** sebelum dipakai.
- **Audio perlu diaktifkan di klien** dan volume tidak mute.
- **Keamanan**: URL form memakai token di fragmen `#` (header
  `X-CRD-Token`) dan kunci E2E 16 karakter untuk enkripsi perintah di browser;
  PIN default sebaiknya diganti (wajib di repo publik). **Repo private tetap
  disarankan** — repo publik diizinkan hanya setelah konfirmasi `confirm_public`;
  di repo publik, log dan Job Summary (termasuk URL, token, dan kunci E2E)
  terlihat publik dan risiko pembajakan sesi **ditanggung sendiri**. Fork dari
  repo publik tetap publik; untuk jalur aman gunakan **Use this template →
  Private**.

---

## 11. Catatan pengembangan

- Refactor besar `scripts/lib/` (dedup logika auth/keep-alive/healthcheck dari
  PR #7) **belum di-merge** karena bagiannya masih memakai blocklist lama dan
  `FALLBACK_CMD`, yang akan meregresi hardening keamanan. Pekerjaan ini
  tertunda di **issue #15**. Jika Anda ingin melanjutkannya, rebase ke `main`
  terbaru dan pastikan `scripts/lib/authorize-register.sh` memakai validasi
  kanonikan (hanya ambil `--code`, validasi allowlist, bangun ulang perintah),
  bukan blocklist, dan jangan menyisakan `FALLBACK_CMD` / `crd_host_command`.
- Resolusi Wayland kini `1280x720` (turun dari `1920x1080`) agar beban encode
  lebih ringan dan klien 16:9 tidak perlu scaling; `artifacts/` di
  `.gitignore` sudah di-merge lewat PR #14.
- Action pinning (checkout v7, cache v6.1, upload-artifact v7.0.2) sudah
  di-merge lewat PR #10–#13. Jangan mengganti dengan tag yang tidak di-pin.

---

## 12. Referensi

- Chrome Remote Desktop — <https://remotedesktop.google.com/access>
- Mutter issue "PipeWire screencast: no more input formats" —
  <https://gitlab.gnome.org/GNOME/mutter/-/work_items/4759>
- PipeWire — <https://pipewire.org/>
- Issue refactor `scripts/lib/` (tertunda) — #15
- Dokumentasi internal: [FAQ](faq.md), [Troubleshooting](troubleshooting.md),
  [Performance](performance.md), [Adding screenshots](adding-screenshots.md)

---

## English summary

**Verified on 7 November 2026** (run
[42378799566](https://github.com/ArchDityaa/gnome-crd/actions/runs/42378799566)):
GNOME Shell 50.1 on Ubuntu 26.04 runs as a headless Wayland session and is
usable through Chrome Remote Desktop 157 with AV1 video at ~60 fps, PipeWire
audio, working input via Mutter RemoteDesktop/EI, and smooth animations on
software rendering.

**IMPORTANT: A private repository is recommended; public repos require
confirmation.** This workflow displays the authorization form URL (token in the
`#` fragment) and the E2E key in logs and Job Summary. On a public repository it
runs only after you tick `confirm_public` and configure a non-default `CRD_PIN`;
anyone who can read the repository can read those logs and hijack the session,
so you bear the risk. Forks of public repos stay public; for the safe path use
**Use this template → Create a new repository → Private**, then run the
**GNOME 26 + CRD (Wayland BETA)** workflow from your private copy.

**Actions pinned to commit SHA:**

| Action | Version | SHA |
|---|---|---|
| `actions/checkout` | v7.0.1 | `3d3c42e5aac5ba805825da76410c181273ba90b1` |
| `actions/cache/restore` | v6.1.0 | `55cc8345863c7cc4c66a329aec7e433d2d1c52a9` |
| `actions/cache/save` | v6.1.0 | `55cc8345863c7cc4c66a329aec7e433d2d1c52a9` |
| `actions/upload-artifact` | v7.0.2 | `cf430e030ddbb5b0abf93d22962f4752f3646cd9` |

Key pieces: `CHROME_REMOTE_DESKTOP_USE_WAYLAND=GNOME`, a headless
`gnome-shell --virtual-monitor 1280x720`, the CRD PipeWire instance with a
`video.convert` mapping, explicit Ubuntu look via dconf (because CRD forces
`XDG_CURRENT_DESKTOP=GNOME`), the `force-animations@software-rendering`
extension, and a crash watchdog for the upstream EI reconnect bug.

**Wayland troubleshooting** is in section 9: public-mode confirmation, missing
Wayland socket, EI session crash, PipeWire format negotiation, AV1/fps, audio,
blank screen, duplicate `gnome` device, and 6-hour job limit.

Caveats: CRD's Wayland mode is still experimental upstream; AV1/60 fps are
adaptive and depend on the client and network; the session is limited to six
hours; and audio must be enabled in the client. See the Indonesian sections
above for the full architecture, audio pipeline, verification commands, and
troubleshooting.
