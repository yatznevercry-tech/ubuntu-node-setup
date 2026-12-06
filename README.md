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

## Gratis

Script, GitHub repo, dan TryCloudflare Quick Tunnel tidak berbayar saat ini,
tetapi Cloudflare menyatakan Quick Tunnel tidak punya uptime guarantee dan
ditujukan untuk testing. OCI Always Free juga bergantung pada eligibility,
kuota, dan syarat akun. Tidak ada jaminan semua layanan gratis selamanya.
