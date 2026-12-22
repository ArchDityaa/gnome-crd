# Troubleshooting

Panduan lengkap untuk masalah yang paling sering muncul saat menjalankan
**GNOME 24.04**, **Cinnamon 26**, atau **GNOME 26 + CRD (Wayland BETA)**
(desktop + Chrome Remote Desktop).

> **Jangan pernah paste** URL form (mengandung token di fragmen `#`), kunci
> E2E, kode OAuth (`--code=...`), atau PIN Anda ke issue/log publik. Cukup
> potongan log yang relevan.
>
> **Repo private tetap disarankan.** Workflow menampilkan URL form, token, dan
> kunci E2E di log/Job Summary. Repo publik diizinkan hanya setelah konfirmasi
> risiko (centang `confirm_public` saat *Run workflow*) — di repo publik
> semuanya terbaca siapa pun dan risiko pembajakan sesi **Anda yang tanggung**.

---

## 1. Workflow tidak muncul di tab Actions

**Gejala:** tab Actions kosong, atau muncul banner "Workflows aren't being run on
this repository".

**Penyebab:** GitHub menonaktifkan workflow pada repo baru/private copy.

**Solusi:** **Settings → Actions → General → Allow all actions and reusable
workflows → Save**. Lalu refresh tab Actions; workflow akan muncul.

> Catatan: `workflow_dispatch` (tombol **Run workflow**) hanya tampil setelah
> workflow ada di branch default. Setelah membuat private copy + enable Actions,
> tombol tersebut langsung tersedia.

> **Kalau workflow langsung berhenti dengan pesan "Konfirmasi diperlukan":**
> repo Anda publik dan input `confirm_public` belum dicentang saat *Run
> workflow*. Centang input itu (risiko mode publik Anda tanggung sendiri),
> atau pakai private copy (**Use this template → Private**).

> **Kalau workflow berhenti cepat (detik pertama) dengan pesan
> "CRD_PIN wajib di mode publik":** itu validasi fail-fast — repo publik
> menolak PIN default `123456` **sebelum instalasi berjalan** supaya waktu
> Anda tidak terbuang. Buat secret `CRD_PIN` (min. 6 digit, bukan 123456) di
> **Settings → Secrets and variables → Actions**, lalu re-run. Cek yang sama
> juga ada di step otorisasi sebagai lapisan kedua (defense-in-depth).

---

## 2. URL form otorisasi tidak muncul / tunnel gagal

**Gejala:**

- Instalasi sudah lama, tetapi log belum menampilkan `[OK] FORM OTORISASI SIAP`.
- URL form sudah muncul, tetapi halaman menampilkan **Cloudflare 1033/502**.
- Browser menampilkan **ERR_NAME_NOT_RESOLVED** untuk `trycloudflare.com`.

**Penyebab & solusi:**

1. **Instalasi belum selesai.** Form baru dibuat setelah desktop siap
   (±20–40 menit). Tunggu step **Authorize & Register Chrome Remote Desktop
   (Web UI)** mulai berjalan.
2. **Tunnel sedang disiapkan.** `tunnel-manager.py` menjalankan provider
   secara paralel: Cloudflare Named/Tailscale bila secret diisi, lalu
   localhost.run, Pinggy, dan Cloudflare quick. URL baru diumumkan setelah DNS,
   HTTPS, dan `/api/health` ber-nonce lolos verifikasi (maks ±15 menit). URL
   yang tampil di log sudah siap dibuka, dan URL cadangan tampil di form.
   Jika terlanjur membuka URL lama dan muncul `ERR_NAME_NOT_RESOLVED`, resolver
   Anda mungkin menyimpan cache NXDOMAIN; tunggu beberapa menit atau coba
   jaringan/DNS lain.
3. **Jalur utama sedang failover.** Coba URL cadangan yang tertera di
   log/Job Summary atau pilih jalur cadangan di form. Manager memverifikasi
   ulang dan mengumumkan URL utama baru saat berubah.
4. **Semua provider gagal diverifikasi.** Cari log:

   ```
   [FAIL] Tunnel publik tidak lolos verifikasi.
   ```

   Periksa `tunnel-manager.log` dan `tunnel-logs/*.log` untuk error tiap
   provider; bila perlu jalankan ulang workflow (cache `.deb` dipakai lagi).
   Di repo dengan secret milik sendiri, pastikan hostname/token Cloudflare atau
   `TS_AUTHKEY` valid.
5. **Tunnel manager mati di tengah jalan.** Workflow mencoba restart hingga 3
   kali. URL publik akan **berubah**; URL baru yang sudah terverifikasi dicetak
   di log dan Job Summary. Token dan kunci E2E tetap sama, dan pakai URL baru
   yang diumumkan karena URL lama bukan lagi jalur utama.
6. **Window otorisasi habis.** Workflow berhenti dan meninggalkan status
   `timeout`; submit setelah deadline ditolak server dengan 409. Jalankan ulang
   workflow; cache membuat re-run lebih cepat.

> URL form, token, dan kunci E2E hanya berlaku selama window otorisasi (±30
> menit repo private, ±15 menit repo publik). Timer dihitung ulang saat URL
> utama berganti setelah failover atau tunnel direstart, agar Anda sempat
> membuka URL pengganti yang baru diumumkan. Jangan menutup tab form sebelum
> registrasi selesai; kalau tab tertutup, buka lagi URL yang sama dan masukkan
> kunci E2E selama window masih ada.

> Form punya toggle bahasa **ID/EN** dan tema **Auto/Light/Dark** di header;
> preferensi ini tersimpan di browser. Polling status dijeda saat tab
> disembunyikan dan lanjut otomatis saat tab aktif lagi. Kalau tombol submit
> tetap nonaktif, baca pesan validasi di bawah textarea — biasanya perintah
> terpotong atau masih memuat metakarakter shell.

---

## 2b. Form menolak submit: "Kunci E2E salah" / window habis

Salin ulang kunci E2E format `XXXX-XXXX-XXXX-XXXX` dari log step otorisasi atau
Job Summary. Kunci berbeda tiap run dan bukan token di URL. Pastikan tidak ada
spasi/karakter salah; tombol submit baru aktif setelah kunci valid.

Jika pesan menyebut **"Waktu tunggu sudah habis"**, deadline window sudah lewat
(atau status `timeout`); submit ditolak dengan 409. Jalankan ulang workflow —
kode atau kunci E2E baru akan dibuat untuk run berikutnya.

---

## 3. Registrasi CRD gagal / kode auth bermasalah

**Gejala:** form menampilkan status **Gagal**, atau log berakhir dengan:

```
[FAIL] Registrasi Chrome Remote Desktop gagal.
```

**Penyebab tersering:** kode `--code=...` bersifat **sekali pakai** dan cepat
kadaluarsa. Bisa juga karena:

- Anda login akun Google yang berbeda dengan yang dipakai di halaman headless.
- Perintah yang di-paste terpotong.
- Anda meng-copy perintah **Windows/macOS**, bukan **Debian Linux**.
- Kode sudah pernah dipakai di run/submit sebelumnya.

**Solusi (tanpa re-run):**

1. Jangan tutup workflow. Setelah registrasi gagal, form **aktif lagi**
   (status `failed`).
2. Buka <https://remotedesktop.google.com/headless>.
3. **Begin → Next → Authorize** sampai muncul perintah **Debian Linux** yang
   baru. Pastikan akun Google-nya sama.
4. Copy **seluruh** perintah baru tersebut.
5. Paste ke form yang sama, lalu submit lagi.

Workflow akan mencoba mendaftarkan kode baru itu. Anda bisa mengulang selama
window otorisasi masih berjalan (±30 menit repo private, ±15 menit repo
publik; timer dihitung ulang saat URL utama berganti karena failover/restart
tunnel; submit di repo publik dibatasi maksimal 3x per run). Tidak perlu
re-run workflow.

Kalau window sudah habis atau tunnel sudah tidak ada, jalankan ulang workflow.
Cache `.deb` sudah tersimpan sebelum registrasi, jadi re-run jauh lebih cepat.

> Workflow lama **`gnome.yml`** sudah dihapus dari repo; semua workflow aktif
> memakai alur otorisasi web di bawah.

---

## 4. Workflow "READY" tapi device tidak muncul di Remote Access

1. Pastikan log benar-benar sudah mencapai:

   ```
   [OK] CHROME REMOTE DESKTOP READY
   ```

2. Refresh <https://remotedesktop.google.com/access> dan tunggu ~1 menit.
3. Pastikan Anda login akun Google yang **sama** dengan yang dipakai di halaman
   `headless` saat mengambil perintah.
4. Cek service di dalam sesi (kalau sudah bisa masuk lewat terminal mana pun):

   ```bash
   systemctl status chrome-remote-desktop@runner
   ```

   Kalau statusnya tidak `active`, jalankan:

   ```bash
   sudo systemctl start chrome-remote-desktop@runner
   ```

Nama device yang muncul adalah **gnome** (workflow GNOME) atau **cinnamon**
(workflow Cinnamon 26), bukan hostname runner. Keduanya di-override di workflow.

---

## 5. Tidak bisa connect / PIN ditolak

- PIN default adalah `123456`; secret `CRD_PIN` minimal 6 digit. Kalau Anda set
  secret `CRD_PIN`, pakai nilai itu (di repo publik, secret `CRD_PIN`
  non-default **wajib** — PIN default ditolak sejak awal job).
- Halaman CRD kadang butuh beberapa detik setelah device muncul; coba lagi.
- Kalau PIN salah terus, hentikan workflow, jalankan ulang, lalu registrasi
  ulang dengan perintah `headless` baru (registrasi baru akan mengganti PIN).

---

## 6. Sesi putus tiba-tiba

**Penyebab paling umum:** menjalankan `sudo apt upgrade -y` polos di dalam sesi.
Itu me-restart `chrome-remote-desktop@runner`, `gnome-shell`/`cinnamon`, atau
systemd, sehingga koneksi terputus.

**Solusi:** selalu pakai:

```bash
sudo safe-upgrade
```

Script ini meng-upgrade tanpa me-restart service sesi, dan melaporkan paket yang
butuh restart **tanpa** mengeksekusinya.

Kalau sesi sudah terlanjur putus, biasanya cukup:

1. Tunggu ~1–2 menit (systemd mencoba memulihkan service).
2. Connect lagi dari <https://remotedesktop.google.com/access>.
3. Kalau tetap gagal, hentikan workflow dan jalankan ulang (lingkungan bersih).

---

## 7. Sesi berakhir sendiri setelah beberapa jam

Itu **perilaku normal**. Job GitHub-hosted maksimum **6 jam**. Workflow
menghitung sisa waktu dari awal job lalu tidur sampai mendekati batas itu
(bukan `sleep 21600` tetap), setelah itu runner dimatikan.

Simpan pekerjaan Anda ke GitHub/cloud sebelum berakhir — VM tidak memiliki
penyimpanan permanen. Ingat juga bahwa window otorisasi memakai waktu
dari batas 6 jam yang sama.

---

## 8. Resolusi layar aneh / terlalu kecil

Cinnamon 26 memakai resolusi **1024x768** (4:3, mengikuti lingkungan pengguna),
sedangkan GNOME 24.04 dan Wayland BETA memakai **1280x720** (16:9). Varian X11
mendaftarkan mode lewat `xrandr`/RandR pada sesi CRD headless, sedangkan
Wayland BETA memakai virtual monitor **1280x720**. Ubah sementara lewat
**Settings → Displays**, atau sesuaikan nilai `WANT=` di
`/usr/local/bin/set-resolution.sh` dan mode (`1024x768` untuk Cinnamon,
`1280x720` untuk GNOME) di `~/.chrome-remote-desktop-session` bila Anda ingin
permanen.

---

## 9. `virt-manager` / GNOME Boxes bermasalah

**"Permission denied" saat akses libvirt socket:**

Sesi Anda mungkin dijalankan sebelum `runner` masuk grup `libvirt`/`kvm`.

1. Log out lalu login kembali di sesi desktop (keluar dan masuk lagi), atau
2. `sudo systemctl restart chrome-remote-desktop@runner` (dari terminal; sesi
   akan terputus lalu sambung lagi).

**"Cannot access KVM" / VM sangat lambat:**

Runner x86 **`ubuntu-24.04`** (workflow `gnome24.yml`) dan **`ubuntu-26.04`**
(workflow `cinnamon.yml` dan `gnome26-wayland-beta.yml`) punya `/dev/kvm`. Cek:

```bash
ls -l /dev/kvm      # harus ada
groups runner       # harus memuat kvm dan libvirt
```

Kalau `/dev/kvm` tidak ada, runner tersebut tidak menyediakan nested
virtualization (jarang terjadi di x86). VM masih bisa jalan, tapi memakai
emulasi software (jauh lebih lambat).

**GNOME Boxes: "No KVM!" saat membuat VM (Ubuntu 26.04):**

Ubuntu 26.04 mem-patch libvirt agar URI default-nya `qemu:///system`
(LP #2027838). GNOME Boxes memanggil `virsh capabilities` **tanpa** `-c`,
jadi bila `runner` belum bisa membuka `/var/run/libvirt/libvirt-sock`
(mis. sesi desktop masih memakai grup `libvirt` lama), Boxes menyimpulkan
KVM tidak tersedia lalu menampilkan **"No KVM!"** — padahal `/dev/kvm` sehat
dan QEMU bisa memakai akselerasi hardware.

Workflow sudah menulis override per-user `/home/runner/.config/libvirt/libvirt.conf`:

```ini
uri_default = "qemu:///session"
```

Verifikasi dari terminal desktop:

```bash
virsh capabilities | grep "domain type='kvm'"
gnome-boxes --checks | grep "Libvirt KVM guest available"
# -> • Libvirt KVM guest available: yes
```

Perbaikan manual (untuk image/run lama yang belum memuat perubahan ini):

```bash
mkdir -p ~/.config/libvirt
echo 'uri_default = "qemu:///session"' >> ~/.config/libvirt/libvirt.conf
```

`virt-manager` dan akses admin ke koneksi system tetap bisa memakai
`virsh -c qemu:///system`.

---

## 10. Tema / ikon tidak berubah

Catppuccin Macchiato (Mauve) sudah diterapkan lewat `gsettings` untuk user
`runner`. Kalau aplikasi tertentu (khususnya GTK4/libadwaita) masih terlihat
default:

- Aplikasi perlu **di-restart** setelah tema dipasang.
- Beberapa app libadwaita butuh override di `~/.config/gtk-4.0` (sudah disiapkan
  workflow). Cek: `ls ~/.config/gtk-4.0/gtk.css`.
- Di GNOME, ganti flavor lewat **Tweaks → Appearance**.
- Di Cinnamon, ganti lewat **Themes → Desktop**. Tema shell Cinnamon dibaca dari
  `~/.themes/<nama>/cinnamon/cinnamon.css`. Kalau CSS Catppuccin tidak kompatibel
  dengan Cinnamon 6.4, kembalikan tema bawaan:
  `gsettings set org.cinnamon.theme name ''`.
- Ikon Cinnamon memakai **Zafiro Nord Dark Black** (`~/.icons/Zafiro-Nord-Dark-Black`).
  Cek: `gsettings get org.cinnamon.desktop.interface icon-theme` harus
  `'Zafiro-Nord-Dark-Black'`. Kalau ikon aplikasi belum berubah, restart aplikasi
  atau sesi CRD.

---

## 11. Cara mengambil log untuk laporan issue

1. Buka tab **Actions** → klik run yang bermasalah.
2. Klik job **build** → klik step yang gagal untuk expand log.
3. Copy **potongan** log yang relevan. **Jangan** sertakan:
   - URL form / token / kunci E2E,
   - kode OAuth (`--code=...`),
   - PIN.
4. Buka issue dengan template **Bug report**.

---

## 12. Re-run cepat vs. run dari nol

| | Run dari nol | Re-run setelah gagal |
|---|---|---|
| Cache `.deb` | kosong (unduh ~GB) | terpakai |
| Perkiraan waktu | 20–40 menit | jauh lebih cepat |

Untuk workflow **GNOME 24.04**, **Cinnamon 26**, dan **Wayland BETA**:

- Registrasi gagal karena kode auth → **tidak perlu re-run**; ambil kode baru
  dan submit lagi di form selama window otorisasi masih berjalan.
- Window otorisasi habis atau semua tunnel gagal → baru lakukan re-run.

> Workflow lama `gnome.yml` sudah dihapus dari repo.

---

## 13. Khusus Cinnamon: layar hitam, animasi, dan session

**Layar hitam setelah connect.** Coba sesi `cinnamon2d` (software rendering
eksplisit):

```bash
# di dalam sesi/terminal runner
sed -i 's#exec /usr/bin/cinnamon-session --session cinnamon#exec /usr/bin/cinnamon-session --session cinnamon2d#' \
  ~/.chrome-remote-desktop-session
sudo systemctl restart chrome-remote-desktop@runner
```

Kalau masih hitam, cek log CRD:

```bash
journalctl -u chrome-remote-desktop@runner -n 100 --no-pager
```

**Animasi tidak berjalan.** Bisa terjadi karena Cinnamon 6.4 menonaktifkan
animasi saat mendeteksi software rendering (llvmpipe); Cinnamon tidak punya
override `global.force_animations` seperti GNOME Shell. Setting
`enable-animations` dan `desktop-effects` tetap `true`, tetapi efek bisa
di-skip oleh Cinnamon. Saat animasi aktif, workflow memperlambatnya 2x lewat
`CINNAMON_SLOWDOWN_FACTOR=2`; cek dengan:

```bash
cat /etc/environment.d/99-cinnamon-animation-slow.conf
grep CINNAMON_SLOWDOWN_FACTOR ~/.chrome-remote-desktop-session
# dari dalam sesi Cinnamon: St.Settings.get().slow_down_factor harus 2
```

**Tidak ada layar login / lightdm.** Memang disengaja: workflow memasang Cinnamon
tanpa `cinnamon-core`/`lightdm`/`slick-greeter`, karena CRD memanggil
`cinnamon-session` langsung. Jangan instal `lightdm` di sesi ini.

**Cek sesi yang aktif:**

```bash
echo "$XDG_CURRENT_DESKTOP"   # X-Cinnamon
echo "$DESKTOP_SESSION"       # cinnamon
pgrep -a cinnamon-session
```

---

## 14. GNOME 26 Wayland: wallpaper biru solid (`#023c88`)

**Gejala:** setelah connect, desktop hanya menampilkan warna biru tua solid,
tanpa gambar wallpaper.

**Penyebab:** GNOME Shell menggambar `org.gnome.desktop.background
primary-color` ketika `picture-uri` / `picture-uri-dark` menunjuk file yang
tidak ada. Di Ubuntu, wallpaper bawaan GNOME (`/usr/share/backgrounds/gnome/
adwaita-*.jxl`) memang tidak terpasang karena paket `gnome-backgrounds` tidak
ada. Selain itu Chrome Remote Desktop memaksa sesi Wayland ke mode `GNOME`
(`shared_lib.py`), sehingga override wallpaper Ubuntu
(`[org.gnome.desktop.background:ubuntu]`) tidak pernah dipakai.

**Cek:**

```bash
gsettings get org.gnome.desktop.background picture-uri
gsettings get org.gnome.desktop.background picture-uri-dark
ls -l /usr/share/backgrounds/ | head
```

Kalau nilainya menunjuk `.../gnome/adwaita-l.jxl` / `adwaita-d.jxl`, atau
file-nya tidak ada, itu penyebabnya.

**Solusi:** jalankan ulang workflow **GNOME 26 + CRD (Wayland BETA)** versi
terbaru. Workflow menulis `/etc/dconf/db/local.d/96-crd-ubuntu-look` yang
menetapkan `ubuntu-wallpaper-d.png` (dark), `warty-final-ubuntu.png` (light),
serta `primary-color #2c001e` supaya fallback tidak biru. Tampilan Ubuntu
(ikon/kursor Yaru, font Ubuntu Sans) juga di-set di file yang sama.

> `XDG_CURRENT_DESKTOP=GNOME` di sesi ini **normal** — CRD yang menetapkan.
> Jangan mengubahnya untuk mengejar wallpaper; setel lewat dconf seperti di atas.

Lihat juga panduan lengkap Wayland: [`wayland-crd.md`](wayland-crd.md).

---

## 15. Wayland: layar hitam/blank setelah connect

**Gejala:** device `gnome` tampak online dan client CRD tersambung, tetapi layar
hanya hitam/blank.

**Penyebab yang diketahui:**

1. **Host CRD crash saat EI reconnect.** Di log host muncul:

   ```
   FATAL remoting/host/linux/gnome_remote_desktop_session.cc:319
   Failed to reconnect to EI session:
   Object does not exist at path /org/gnome/Mutter/RemoteDesktop/Session/...
   ```

   Workflow versi baru memantau crash dump dan me-restart host otomatis
   (maksimal sekali per 2 menit).
2. **Negosiasi video PipeWire gagal** — di journal shell:
   `pipewire remote error: id:2 no more input formats`. Template PipeWire CRD
   sekarang dipatch dengan `video.convert` untuk membantu negosiasi.
3. **Client connect terlalu cepat** setelah `READY`, saat host/EI belum settle.

**Solusi cepat:**

- Tunggu **1–2 menit**, lalu reconnect. Jangan langsung cancel workflow.
- Jika tetap blank, coba disconnect lalu connect lagi sekali lagi.
- Connect pertama setelah READY sebaiknya diberi jeda ±1–2 menit.

**Cek manual (dari host/workflow):**

```bash
sudo systemctl status chrome-remote-desktop@runner --no-pager
ls -lt /run/user/$(id -u runner)/crd_crashpad/completed | head
sudo journalctl -u chrome-remote-desktop@runner -n 120 --no-pager
sudo -u runner env XDG_RUNTIME_DIR=/run/user/$(id -u runner) \
  journalctl --user -u org.gnome.Shell@ubuntu.service -n 120 --no-pager
sudo -u runner env XDG_RUNTIME_DIR=/run/user/$(id -u runner) \
  PIPEWIRE_REMOTE=crd_audio/pipewire pw-link -l
```

**Restart manual host** (sesi desktop akan ikut restart; tunggu lalu reconnect):

```bash
sudo systemctl restart chrome-remote-desktop@runner
```

**Jika persisten:** re-run workflow. Untuk kebutuhan yang harus selalu jalan,
gunakan workflow **GNOME 24.04 (X11)** sampai mode Wayland CRD stabil.

> Artifact `desktop-proof-<run_id>` menyimpan frame compositor + crash dump;
> berguna saat melaporkan issue.

---

## 16. Audio tidak terdengar di Wayland

**Cek di klien lebih dulu:** ikon audio Chrome Remote Desktop tidak mute,
volume tab/browser tidak 0, dan output device klien benar.

**Cek di dalam sesi GNOME (Terminal):**

```bash
pactl info | grep -E 'Server Name|Default Sink'
pactl list short sinks
pw-link -l | grep chrome_remote_desktop_session
paplay /usr/share/sounds/ubuntu/stereo/bell.ogg
```

Sink yang benar bernama `chrome_remote_desktop_session`. Jika `pactl` tidak
bisa connect, set environment berikut lalu ulangi:

```bash
export PULSE_RUNTIME_PATH="/run/user/$(id -u)/crd_audio"
export PIPEWIRE_REMOTE="crd_audio/pipewire"
```

**Cek mute/volume desktop:** klik ikon speaker di kanan atas, pastikan tidak
mute dan slider tidak 0. Beberapa aplikasi punya volume sendiri.

**Restart audio sesi** (hati-hati; bisa memutus audio sementara):

```bash
systemctl --user restart wireplumber
```

Instance audio CRD (`crd_audio`) terpisah dari PipeWire sistem; restart host CRD
juga akan membangun ulang jalur audio.

**Masih tidak terdengar:** cek `journalctl --user -u wireplumber -n 80`,
pastikan paket `pipewire`, `pipewire-pulse`, `wireplumber` terpasang, lalu
re-run workflow.

---

## 17. Performa/codec: AV1 tidak dipakai atau fps rendah

- **Codec adaptif.** AV1 hanya dipakai bila klien dan CPU mendukung; fallback ke
  VP8/VP9/H.264 adalah normal. Cek statistik codec/fps di UI klien CRD.
- **Jaringan.** Wi-Fi 5G yang stabil atau kabel lebih baik; hindari jaringan
  dengan latency/jitter tinggi.
- **Klien.** Tutup tab berat, pastikan hardware acceleration browser aktif,
  dan jangan menjalankan banyak aplikasi berat di sesi.
- **Runner.** Rendering memakai software (llvmpipe). Beban CPU tinggi di sesi
  (build, VM, banyak animasi) menurunkan fps. Cek dengan `top`/`htop`.
- **Resolusi** tetap 1280x720 (virtual monitor), bukan resolusi dinamis.
- Animasi sengaja dipaksa aktif lewat `force_animations`; jika terasa berat,
  nonaktifkan ekstensi `force-animations@software-rendering` lewat Extensions.
