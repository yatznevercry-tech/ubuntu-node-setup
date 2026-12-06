# Ubuntu node setup

Bootstrap satu perintah untuk Panel + Wings di VM Ubuntu 24.04 yang bersih.
Repo ini berdiri sendiri, tidak berafiliasi dengan proyek/penyedia lain, dan
tidak berisi kredensial.

## Jalankan sekali

```bash
curl -fsSL https://raw.githubusercontent.com/yatznevercry-tech/ubuntu-node-setup/main/install.sh \
  -o /tmp/node-setup.sh && sudo bash /tmp/node-setup.sh
```

Tidak perlu domain, akun, token, atau input interaktif. Installer membuat
username admin `admin`, email login `admin@example.com`, dan password acak.
Password disimpan root-only di `/root/pterodactyl-credentials.txt`; email
contoh itu bukan mailbox, jadi pemulihan password lewat email tidak tersedia.

## Tunnel opsional/terpisah

Installer menjalankan modul terpisah `trycloudflare.sh` untuk menerbitkan
hostname sementara bagi Panel dan Wings. URL aktual tersimpan di:

```bash
sudo cat /root/pterodactyl-quick-tunnel-urls.txt
```

Pada reboot, systemd membuat URL baru dan menyelaraskan konfigurasi Panel/Wings.
Jika tunnel mati di luar reboot, jalankan perintah refresh:

```bash
sudo /usr/local/sbin/pterodactyl-trycloudflare --refresh
```

Quick Tunnel adalah **untuk testing**, tanpa uptime guarantee; hostname acak,
berubah ketika tunnel dibuat ulang, maksimum 200 request bersamaan, dan tidak
mendukung SSE. Tidak cocok untuk layanan produksi atau alamat tetap.

## Game dan syarat OCI

TryCloudflare hanya untuk HTTP(S) Panel/Wings, bukan trafik server game.
Pasang Reserved Public IPv4 OCI sebelum instalasi supaya allocation game tidak
berubah. Tambahkan inbound TCP `2022` (SFTP Wings) serta TCP `25565`
(allocation Minecraft awal) di OCI Security List/NSG. Buka port game lain
sesuai kebutuhan. Perubahan aturan OCI ini tetap manual.

Installer berhenti jika menemukan direktori Panel/Wings yang sudah ada; jika
proses gagal di tengah jalan, perubahan parsial tidak dihapus otomatis.
Komponen panel dipasang memakai installer komunitas `pterodactyl-installer`,
bukan installer resmi. Nama repo ini sengaja netral agar tidak dikira proyek
resmi atau tiruan proyek lain; yang menentukan adalah isi skrip, bukan namanya.

## Uji otomatis dan perbaikan

Installer diuji berulang di Ubuntu 24.04 bersih. Bug yang pernah muncul dan
sudah diperbaiki:

- `curl`/`python3`/`gpg` dipakai sebelum dipasang → kini dipasang lebih dulu.
- `umask 077` membuat keyring apt 0600 sehingga apt menolak repo Cloudflare
  dan Docker → keyring diset 0644 dan tahap Wings berjalan dengan `umask 022`.
- `umask 077` juga membuat `/var/www/pterodactyl` 0700 milik root → Panel 404
  dan Wings gagal mengambil konfigurasi. Izin kini dinormalkan ke `www-data`
  (folder 755, file 644, `.env` 600).
- `df -Pm --output` tidak valid (opsi saling eksklusif) → memakai `df -Pm`.
- Unit systemd oneshot tanpa bagian `[Install]` tidak boleh di-`enable` → hanya
  dijalankan.

Di VM asli, Wings langsung aktif karena Docker host tidak bentrok subnet. Di
dalam container bersarang, Wings butuh `{"bip":"172.30.0.1/16"}` pada
`/etc/docker/daemon.json`; ini bukan masalah pada VM OCI.

## Gratis

Script, GitHub repo, dan TryCloudflare Quick Tunnel tidak berbayar saat ini,
tetapi Cloudflare menyatakan Quick Tunnel tidak punya uptime guarantee dan
ditujukan untuk testing. OCI Always Free juga bergantung pada eligibility,
kuota, dan syarat akun. Tidak ada jaminan semua layanan gratis selamanya.
