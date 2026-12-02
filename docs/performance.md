# Tuning Performa Runner

Dokumen ini menjelaskan **System Performance Tuning** yang dijalankan workflow
[`gnome26-wayland-beta.yml`](../.github/workflows/gnome26-wayland-beta.yml) lewat
script [`scripts/wayland/00-system-performance-tuning.sh`](../scripts/wayland/00-system-performance-tuning.sh).

Tujuan: membuat sesi desktop + Chrome Remote Desktop terasa lebih responsif,
terutama saat beban I/O dan jaringan naik. Semua pengaturan diterapkan **live
(runtime)** — tanpa restart, tanpa mematikan proses, dan **aman untuk CRD**
(tidak ada `systemctl restart` pada `chrome-remote-desktop@runner`).

> Runner GitHub-hosted bersifat **ephemeral**: seluruh pengaturan hilang setelah
> job selesai. Ini disengaja — tuning hanya diperlukan selama sesi CI berjalan.

---

## 1. Kapan dijalankan

Step **System Performance Tuning** berada **setelah** `Prepare System` dan
**sebelum** `Install Desktop & Applications`. Alasannya:

- `Prepare System` sudah menjalankan `apt-get update`, jadi pemasangan
  `irqbalance` tidak perlu `apt-get update` sendiri (hemat ~10–20 detik/run).
- Tuning aktif sebelum instalasi desktop, sehingga seluruh sesi memakai
  pengaturan yang sama.
- `irqbalance` bersifat **best-effort** (`RQ_SOFT=1`): bila pemasangan gagal
  sesaat (mis. mirror down), build tetap lanjut. `sysctl` tetap wajib.

---

## 2. Pengaturan sysctl dan alasannya

| Parameter | Nilai | Alasan |
|---|---:|---|
| `vm.swappiness` | 10 | Turun dari default 60. Sistem lebih memilih mempertahankan halaman di RAM daripada swap; mengurangi jeda akibat swap saat RAM masih cukup (16 GB). |
| `vm.vfs_cache_pressure` | 50 | Turun dari 100. Cache direktori/inode dipertahankan lebih lama, mempercepat akses file berulang (mis. build, IDE, browser). |
| `vm.dirty_background_ratio` | 5 | Turun dari 10. Flush latar belakang dimulai lebih awal, sehingga data kotor tidak menumpuk. |
| `vm.dirty_ratio` | 10 | Turun dari 20. Batas atas halaman kotor sebelum penulisan sinkron diturunkan, mengurangi lonjakan I/O. |
| `vm.dirty_writeback_centisecs` | 300 | Turun dari 500 (5 s → 3 s). Penulisan periodik lebih sering dan merata. |
| `vm.dirty_expire_centisecs` | 2000 | Turun dari 3000 (30 s → 20 s). Halaman kotor kedaluwarsa lebih cepat. |
| `vm.watermark_scale_factor` | 5 | Turun dari 10. Reclaim memori lebih responsif ketika memori mendekati batas. |
| `net.core.netdev_max_backlog` | 2000 | Naik dari 1000. Menangani lonjakan paket jaringan (mis. WebRTC/AV1) tanpa drop. |

Nilai-nilai ini konservatif dan aman untuk beban desktop interaktif; tidak
menyentuh parameter yang memerlukan reboot.

---

## 3. irqbalance

`irqbalance` mendistribusikan interupsi hardware (jaringan, NVMe, dll.) ke
semua 4 core CPU, sehingga satu core tidak terbebani interupsi. Diaktifkan
dengan:

```bash
sudo systemctl enable --now irqbalance
```

Bersifat opsional: kalau gagal dipasang, sesi tetap berjalan normal.

---

## 4. Verifikasi

Di dalam sesi (atau lewat step verify), cek nilai aktual:

```bash
sysctl vm.swappiness vm.vfs_cache_pressure \
       vm.dirty_background_ratio vm.dirty_ratio \
       vm.dirty_writeback_centisecs vm.dirty_expire_centisecs \
       vm.watermark_scale_factor net.core.netdev_max_backlog
systemctl is-active irqbalance
```

Contoh output yang diharapkan:

```
vm.swappiness = 10
vm.vfs_cache_pressure = 50
vm.dirty_background_ratio = 5
vm.dirty_ratio = 10
vm.dirty_writeback_centisecs = 300
vm.dirty_expire_centisecs = 2000
vm.watermark_scale_factor = 5
net.core.netdev_max_backlog = 2000
active
```

---

## 5. Mengembalikan (revert)

Karena perubahan bersifat runtime, **restart/reboot mengembalikan default**.
Untuk revert tanpa reboot:

```bash
sudo sysctl -w vm.swappiness=60
sudo sysctl -w vm.vfs_cache_pressure=100
sudo sysctl -w vm.dirty_background_ratio=10
sudo sysctl -w vm.dirty_ratio=20
sudo sysctl -w vm.dirty_writeback_centisecs=500
sudo sysctl -w vm.dirty_expire_centisecs=3000
sudo sysctl -w vm.watermark_scale_factor=10
sudo sysctl -w net.core.netdev_max_backlog=1000
sudo systemctl disable --now irqbalance   # opsional
```

Jika ingin permanen di sistem non-ephemeral, tambahkan ke `/etc/sysctl.conf`
(berlaku setelah reboot berikutnya) — **tidak** dilakukan oleh workflow.

---

## 6. Batasan

- CPU governor (`performance`) **tidak** diubah: VM cloud (mis. Azure) umumnya
  tidak mengekspos `cpufreq`, sehingga tidak ada yang bisa diatur.
- BBR tidak diaktifkan karena modul `tcp_bbr` tidak selalu tersedia; default
  `cubic` dipertahankan.
- Tuning ini bukan pengganti sumber daya: jika beban CPU/RAM memang tinggi,
  peningkatan tetap terbatas oleh 4 vCPU / 16 GB.

---

Lihat juga: [docs/wayland-crd.md](wayland-crd.md) untuk arsitektur dan
troubleshooting sesi Wayland.
