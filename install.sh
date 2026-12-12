#!/usr/bin/env bash
set -Eeuo pipefail
umask 077

readonly INSTALLER_REF="19e7e12574318cb76a2b2f47a96b31fdb5ae84d3"
readonly INSTALLER_BASE="https://raw.githubusercontent.com/pterodactyl-installer/pterodactyl-installer"
# Modul tunnel diambil dari commit tetap, bukan main, supaya instalasi
# reprodusibel. Jika repo di-clone, versi lokal di samping install.sh dipakai.
readonly SATSET_BASE="https://raw.githubusercontent.com/yatznevercry-tech/ubuntu-node-setup"
readonly SATSET_REF="a93a9be3946df6e37723f3a71785b03cf2f773f6"
readonly PANEL_DIR="/var/www/pterodactyl"
readonly CREDENTIALS_FILE="/root/pterodactyl-credentials.txt"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR

die() {
  printf 'GAGAL: %s\n' "$*" >&2
  exit 1
}

on_error() {
  local code=$?
  printf '\nInstalasi berhenti (baris %s, kode %s). Log: %s\n' \
    "${BASH_LINENO[0]:-?}" "$code" "${LOG_FILE:-tidak tersedia}" >&2
  printf 'Instalasi parsial tidak dihapus otomatis. Kredensial (jika sudah dibuat): %s\n' \
    "$CREDENTIALS_FILE" >&2
  exit "$code"
}
trap on_error ERR

require_root() {
  [ "$(id -u)" -eq 0 ] || die "jalankan sebagai root: sudo bash install.sh"
}

valid_ipv4() {
  python3 -c 'import ipaddress,sys; ipaddress.IPv4Address(sys.argv[1])' "$1" >/dev/null 2>&1
}

# Saat dijalankan dari hasil git clone, file modul ada di samping install.sh.
# Kalau dijalankan langsung dari curl, modul diunduh dari repo publik ini.
fetch_module() {
  local url="$1" out="$2" token="${GITHUB_TOKEN:-${GH_TOKEN:-}}"
  if [ -n "$token" ]; then
    curl -fsSL -H "Authorization: Bearer $token" "$url" -o "$out"
  else
    curl -fsSL "$url" -o "$out"
  fi
}

require_root

if ! grep -q '^PRETTY_NAME="Ubuntu 24\.04' /etc/os-release 2>/dev/null; then
  die "skrip ini ditujukan untuk Ubuntu 24.04 LTS saja"
fi
case "$(dpkg --print-architecture)" in
  amd64|arm64) ;;
  *) die "arsitektur didukung: amd64 atau arm64" ;;
esac
for path in "$PANEL_DIR" /etc/pterodactyl; do
  [ ! -e "$path" ] || die "instalasi atau data lama ditemukan di $path; tidak ada yang ditimpa"
done
for path in /etc/systemd/system/cloudflared-pterodactyl-panel.service \
  /etc/systemd/system/cloudflared-pterodactyl-wings.service \
  /etc/systemd/system/pterodactyl-quick-tunnel-config.service; do
  [ ! -e "$path" ] || die "konfigurasi Cloudflare lama ditemukan di $path; tidak ada yang ditimpa"
done
systemctl is-active --quiet nginx && die "nginx sudah berjalan; gunakan VM Ubuntu yang bersih"
systemctl is-active --quiet docker && die "Docker sudah berjalan; gunakan VM Ubuntu yang bersih"

# Sisa percobaan sebelumnya: repo Cloudflare bisa membuat apt gagal sebelum
# keyring dibuat ulang dengan izin benar. Repo ditambahkan lagi di bawah.
rm -f /etc/apt/sources.list.d/cloudflared.list

# Image Ubuntu "bersih" kadang belum punya curl/python3. Pasang prasyarat di
# awal supaya deteksi IP publik dan pembuatan password tidak gagal.
if ! command -v curl >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1 ||
  ! command -v gpg >/dev/null 2>&1; then
  apt-get update
  DEBIAN_FRONTEND=noninteractive apt-get install -y ca-certificates curl gpg python3
fi

printf '%s\n' \
  'Installer ini memasang Panel + Wings di VM Ubuntu 24.04 yang bersih.' \
  'Panel/Wings memakai TryCloudflare Quick Tunnel sementara; game memakai IP OCI.' \
  'URL Panel/Wings acak dan dapat berubah ketika VM restart.'
PANEL_DOMAIN="panel.example.com"
WINGS_DOMAIN="wings.example.com"
ADMIN_EMAIL="admin@example.com"
ADMIN_USERNAME="admin"

PUBLIC_IP="$(curl -4fsS --max-time 10 https://api.ipify.org || true)"
valid_ipv4 "$PUBLIC_IP" || die "gagal mendeteksi IPv4 publik; pastikan koneksi internet aktif"

printf '\nURL Panel/Wings TryCloudflare akan dibuat saat instalasi.\nGame allocation awal: %s:25565/TCP\n' "$PUBLIC_IP"
printf 'OCI Security List/NSG perlu inbound TCP 2022 dan 25565; buka port lain sesuai game.\n'
printf 'Melanjutkan tanpa prompt konfirmasi; proses memasang paket dan layanan pada VM ini.\n'

ADMIN_PASSWORD="$(python3 -c 'import secrets; print(secrets.token_urlsafe(24))')"
DB_PASSWORD="$(python3 -c 'import secrets; print(secrets.token_urlsafe(36))')"
install -d -m 700 "$(dirname "$CREDENTIALS_FILE")"
cat >"$CREDENTIALS_FILE" <<EOF
Panel URL: https://${PANEL_DOMAIN}
Admin email: ${ADMIN_EMAIL}
Admin username: ${ADMIN_USERNAME}
Admin password: ${ADMIN_PASSWORD}
EOF
chmod 600 "$CREDENTIALS_FILE"

LOG_FILE="/var/log/pterodactyl-oci-install-$(date -u +%Y%m%d-%H%M%S).log"
exec > >(tee -a "$LOG_FILE") 2>&1

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

printf '\n== Dependensi dan Cloudflare Tunnel ==\n'
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y \
  ca-certificates curl gpg python3
install -d -m 755 /usr/share/keyrings
curl -fsSL https://pkg.cloudflare.com/cloudflare-main.gpg |
  gpg --dearmor --yes -o /usr/share/keyrings/cloudflare-main.gpg
# umask 077 membuat keyring 0600; apt (user _apt) harus bisa membacanya.
chmod 644 /usr/share/keyrings/cloudflare-main.gpg
printf '%s\n' \
  'deb [signed-by=/usr/share/keyrings/cloudflare-main.gpg] https://pkg.cloudflare.com/cloudflared any main' \
  >/etc/apt/sources.list.d/cloudflared.list
chmod 644 /etc/apt/sources.list.d/cloudflared.list
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y cloudflared

printf '\n== Pasang Pterodactyl Panel ==\n'
curl -fsSL "$INSTALLER_BASE/$INSTALLER_REF/installers/panel.sh" -o "$TMP_DIR/panel.sh"
env \
  GITHUB_BASE_URL="$INSTALLER_BASE" GITHUB_SOURCE="$INSTALLER_REF" \
  FQDN="$PANEL_DOMAIN" MYSQL_DB="panel" MYSQL_USER="pterodactyl" \
  MYSQL_PASSWORD="$DB_PASSWORD" timezone="Asia/Jakarta" telemetry="false" \
  ASSUME_SSL="false" CONFIGURE_LETSENCRYPT="false" CONFIGURE_FIREWALL="false" \
  email="$ADMIN_EMAIL" user_email="$ADMIN_EMAIL" user_username="$ADMIN_USERNAME" \
  user_firstname="Admin" user_lastname="Admin" user_password="$ADMIN_PASSWORD" \
  bash "$TMP_DIR/panel.sh"

# umask 077 membuat folder Panel 0700 milik root, sehingga nginx/PHP-FPM
# (www-data) tidak bisa membacanya -> "File not found." dan Wings gagal
# mengambil konfigurasi. Samakan izin seperti instalasi Pterodactyl normal.
printf '\n== Rapikan izin Panel ==\n'
chown -R www-data:www-data "$PANEL_DIR"
find "$PANEL_DIR" -type d -exec chmod 755 {} +
find "$PANEL_DIR" -type f -exec chmod 644 {} +
chmod 600 "$PANEL_DIR/.env"

printf '\n== Pasang Wings ==\n'
curl -fsSL "$INSTALLER_BASE/$INSTALLER_REF/installers/wings.sh" -o "$TMP_DIR/wings.sh"
# wings.sh membuat keyring repo Docker. Dengan umask 077 warisan skrip ini,
# keyring menjadi 0600 dan apt (user _apt) menolak repo Docker. Jalankan
# tahap ini dengan umask 022; file konfigurasi sensitif dibuat setelahnya.
(
  umask 022
  env \
    GITHUB_BASE_URL="$INSTALLER_BASE" GITHUB_SOURCE="$INSTALLER_REF" \
    INSTALL_MARIADB="false" CONFIGURE_FIREWALL="false" CONFIGURE_LETSENCRYPT="false" \
    bash "$TMP_DIR/wings.sh"
)

printf '\n== Hubungkan Panel, node, dan allocation ==\n'
cd "$PANEL_DIR"
sed -i "s|^APP_URL=.*|APP_URL=https://${PANEL_DOMAIN}|" .env
php artisan config:clear
php artisan view:clear
LOCATION_ID="$(php artisan tinker --execute="echo \\Pterodactyl\\Models\\Location::where('short', 'oci')->value('id');" | tr -d '\r\n')"
if [ -z "$LOCATION_ID" ]; then
  php artisan p:location:make --short=oci --long="Oracle Cloud"
  LOCATION_ID="$(php artisan tinker --execute="echo \\Pterodactyl\\Models\\Location::where('short', 'oci')->value('id');" | tr -d '\r\n')"
fi
[[ "$LOCATION_ID" =~ ^[0-9]+$ ]] || die "gagal membaca ID lokasi dari Panel"

TOTAL_MEMORY_MB="$(awk '/MemTotal:/ {printf "%d\n", $2/1024}' /proc/meminfo)"
TOTAL_DISK_MB="$(df -Pm / | awk 'NR==2 {print $2}')"
NODE_MEMORY_MB=$((TOTAL_MEMORY_MB - 512))
NODE_DISK_MB=$((TOTAL_DISK_MB - 2048))
(( NODE_MEMORY_MB >= 512 )) || die "VM perlu sedikitnya 1 GiB RAM agar tersisa 512 MiB untuk node"
(( NODE_DISK_MB >= 1024 )) || die "disk terlalu kecil untuk membuat kapasitas node"

php artisan p:node:make \
  --name="OCI-Node" --description="Oracle Cloud node managed by satset" \
  --locationId="$LOCATION_ID" --fqdn="$WINGS_DOMAIN" \
  --public=1 --scheme=https --proxy=1 --maintenance=0 \
  --maxMemory="$NODE_MEMORY_MB" --overallocateMemory=0 \
  --maxDisk="$NODE_DISK_MB" --overallocateDisk=0 \
  --uploadSize=100 --daemonListeningPort=443 --daemonSFTPPort=2022 \
  --daemonBase=/var/lib/pterodactyl/volumes
NODE_ID="$(php artisan tinker --execute="echo \\Pterodactyl\\Models\\Node::where('name', 'OCI-Node')->value('id');" | tr -d '\r\n')"
[[ "$NODE_ID" =~ ^[0-9]+$ ]] || die "gagal membaca ID node dari Panel"

# shellcheck disable=SC2016
NODE_ID="$NODE_ID" GAME_IP="$PUBLIC_IP" php artisan tinker --execute='
$nodeId = (int) getenv("NODE_ID");
$ip = getenv("GAME_IP");
if (!\Pterodactyl\Models\Allocation::where("node_id", $nodeId)->where("ip", $ip)->where("port", 25565)->exists()) {
    \Pterodactyl\Models\Allocation::create(["node_id" => $nodeId, "ip" => $ip, "port" => 25565]);
}
'
install -d -m 755 /etc/pterodactyl
printf '%s\n' "$NODE_ID" >/etc/pterodactyl/node-id
chmod 600 /etc/pterodactyl/node-id

printf '\n== Pasang TryCloudflare (modul terpisah) ==\n'
if [ -r "$SCRIPT_DIR/trycloudflare.sh" ]; then
  install -m 755 "$SCRIPT_DIR/trycloudflare.sh" "$TMP_DIR/trycloudflare.sh"
else
  fetch_module "$SATSET_BASE/$SATSET_REF/trycloudflare.sh" \
    "$TMP_DIR/trycloudflare.sh" ||
    die "gagal mengambil trycloudflare.sh. Repo private: clone dulu lalu jalankan install.sh dari folder repo, atau set GITHUB_TOKEN."
fi
[ -s "$TMP_DIR/trycloudflare.sh" ] ||
  die "gagal mengambil trycloudflare.sh"
bash "$TMP_DIR/trycloudflare.sh" --install

if command -v ufw >/dev/null 2>&1 && ufw status | grep -q '^Status: active'; then
  ufw allow 2022/tcp
  ufw allow 25565/tcp
fi

printf '\n== Selesai ==\n'
# Jangan gagalkan instalasi yang sudah sukses hanya karena file URL belum ada.
if [ -r /root/pterodactyl-quick-tunnel-urls.txt ]; then
  cat /root/pterodactyl-quick-tunnel-urls.txt
fi
printf 'Admin: %s (%s); password disimpan di %s\n' "$ADMIN_USERNAME" "$ADMIN_EMAIL" "$CREDENTIALS_FILE"
printf 'Allocation game: %s:25565/TCP; SFTP Wings: TCP 2022\n' "$PUBLIC_IP"
printf 'Buka inbound TCP 2022 dan 25565 di OCI Security List/NSG. URL TryCloudflare berubah saat VM restart.\n'
printf 'Setelah reboot, lihat URL terbaru: sudo cat /root/pterodactyl-quick-tunnel-urls.txt\n'
printf 'Log: %s\n' "$LOG_FILE"
