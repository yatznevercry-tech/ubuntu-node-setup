# Pterodactyl OCI satset

Installer otomatis untuk Panel + Wings di VM Ubuntu 24.04 OCI yang bersih.
Repo ini terpisah dari repo backup dan tidak berisi kredensial.

## Jalankan sekali

Repo ini **private**. Jalankan dari hasil clone (cara utama):

```bash
gh repo clone yatznevercry-tech/pterodactyl-oci-satset
cd pterodactyl-oci-satset
sudo bash install.sh
```

Alternatif unduh langsung dengan token (jika tidak mau clone):

```bash
export GITHUB_TOKEN=ghp_xxx   # token dengan akses repo ini
curl -fsSL -H "Authorization: Bearer $GITHUB_TOKEN" \
  https://raw.githubusercontent.com/yatznevercry-tech/pterodactyl-oci-satset/main/install.sh \
  -o /tmp/pterodactyl-oci-install.sh && sudo -E bash /tmp/pterodactyl-oci-install.sh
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
Panel/Wings dipasang memakai installer komunitas `pterodactyl-installer`,
bukan installer resmi Pterodactyl.

## Gratis

Script, GitHub repo, dan TryCloudflare Quick Tunnel tidak berbayar saat ini,
tetapi Cloudflare menyatakan Quick Tunnel tidak punya uptime guarantee dan
ditujukan untuk testing. OCI Always Free juga bergantung pada eligibility,
kuota, dan syarat akun. Tidak ada jaminan semua layanan gratis selamanya.
