#!/usr/bin/env bash
set -Eeuo pipefail
umask 077

readonly PANEL_LOG="/var/log/cloudflared-pterodactyl-panel.log"
readonly WINGS_LOG="/var/log/cloudflared-pterodactyl-wings.log"
readonly PANEL_SERVICE="cloudflared-pterodactyl-panel.service"
readonly WINGS_SERVICE="cloudflared-pterodactyl-wings.service"
readonly CONFIG_SERVICE="pterodactyl-quick-tunnel-config.service"

die() {
  printf 'GAGAL: %s\n' "$*" >&2
  exit 1
}

require_root() {
  [ "$(id -u)" -eq 0 ] || die "jalankan dengan sudo"
}

wait_for_url() {
  local log_file="$1" unit="$2" attempt url
  for ((attempt = 0; attempt < 120; attempt++)); do
    # Log bisa belum dibuat tepat setelah service start.
    url="$(sed -nE 's#.*(https://[a-z0-9-]+\.trycloudflare\.com).*#\1#p' \
      "$log_file" 2>/dev/null | sed -n '1p' || true)"
    if [[ -n "$url" ]]; then
      printf '%s' "$url"
      return 0
    fi
    systemctl is-active --quiet "$unit" || {
      echo "Tunnel berhenti sebelum URL tersedia: $unit" >&2
      return 1
    }
    sleep 1
  done
  echo "Timeout menunggu URL dari $unit; periksa $log_file" >&2
  return 1
}

configure_panel_and_wings() {
  local panel_url wings_url wings_host node_id
  panel_url="$(wait_for_url "$PANEL_LOG" "$PANEL_SERVICE")"
  wings_url="$(wait_for_url "$WINGS_LOG" "$WINGS_SERVICE")"
  wings_host="${wings_url#https://}"

  cd /var/www/pterodactyl
  sed -i "s|^APP_URL=.*|APP_URL=${panel_url}|" .env
  php artisan config:clear
  php artisan view:clear

  node_id="$(cat /etc/pterodactyl/node-id)"
  # Keep the Laravel expression literal; values are passed through the environment.
  # shellcheck disable=SC2016
  NODE_ID="$node_id" WINGS_HOST="$wings_host" php artisan tinker --execute='
$node = \Pterodactyl\Models\Node::findOrFail((int) getenv("NODE_ID"));
$node->fqdn = getenv("WINGS_HOST");
$node->scheme = "https";
$node->behind_proxy = true;
$node->daemonListen = 443;
$node->save();
'
  php artisan p:node:configuration "$node_id" > /etc/pterodactyl/config.yml
  # Quick Tunnel menangani TLS di sisi Cloudflare. Wings harus mendengarkan
  # HTTP polos hanya di localhost, bukan 0.0.0.0:443.
  sed -i -E 's/^([[:space:]]*)host: 0\.0\.0\.0[[:space:]]*$/\1host: 127.0.0.1/' \
    /etc/pterodactyl/config.yml
  grep -qE '^[[:space:]]*host: 127\.0\.0\.1$' /etc/pterodactyl/config.yml ||
    die "konfigurasi Wings tidak memakai host 127.0.0.1"
  chmod 600 /etc/pterodactyl/config.yml

  cat >/root/pterodactyl-quick-tunnel-urls.txt <<EOF_URLS
Panel: ${panel_url}
Wings: ${wings_url}
EOF_URLS
  chmod 600 /root/pterodactyl-quick-tunnel-urls.txt
  # File ini dibuat install.sh; saat modul dijalankan mandiri bisa belum ada.
  if [ -f /root/pterodactyl-credentials.txt ]; then
    sed -i "s|^Panel URL:.*|Panel URL: ${panel_url}|" /root/pterodactyl-credentials.txt
  fi
}

install_services() {
  [ -x /usr/bin/cloudflared ] || die "cloudflared belum terpasang"
  [ -d /var/www/pterodactyl ] || die "Panel belum terpasang"
  [ -s /etc/pterodactyl/node-id ] || die "node Pterodactyl belum dibuat"

  cat >/etc/systemd/system/"$PANEL_SERVICE" <<'EOF'
[Unit]
Description=TryCloudflare Quick Tunnel for Pterodactyl Panel
Wants=network-online.target
After=network-online.target nginx.service

[Service]
Type=simple
ExecStartPre=/usr/bin/truncate -s 0 /var/log/cloudflared-pterodactyl-panel.log
ExecStart=/usr/bin/cloudflared --no-autoupdate tunnel --url http://127.0.0.1:80 --http-host-header panel.example.com
StandardOutput=append:/var/log/cloudflared-pterodactyl-panel.log
StandardError=append:/var/log/cloudflared-pterodactyl-panel.log
UMask=0077
EOF
  cat >/etc/systemd/system/"$WINGS_SERVICE" <<'EOF'
[Unit]
Description=TryCloudflare Quick Tunnel for Pterodactyl Wings
Wants=network-online.target
After=network-online.target

[Service]
Type=simple
ExecStartPre=/usr/bin/truncate -s 0 /var/log/cloudflared-pterodactyl-wings.log
ExecStart=/usr/bin/cloudflared --no-autoupdate tunnel --url http://127.0.0.1:443 --http-host-header wings.example.com
StandardOutput=append:/var/log/cloudflared-pterodactyl-wings.log
StandardError=append:/var/log/cloudflared-pterodactyl-wings.log
UMask=0077
EOF
  cat >/etc/systemd/system/"$CONFIG_SERVICE" <<'EOF'
[Unit]
Description=Configure Pterodactyl with current TryCloudflare URLs
Requires=nginx.service mariadb.service redis-server.service cloudflared-pterodactyl-panel.service cloudflared-pterodactyl-wings.service
After=network-online.target nginx.service mariadb.service redis-server.service cloudflared-pterodactyl-panel.service cloudflared-pterodactyl-wings.service
Before=wings.service pteroq.service

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/pterodactyl-trycloudflare --configure
RemainAfterExit=yes
EOF
  install -d -m 755 /etc/systemd/system/wings.service.d /etc/systemd/system/pteroq.service.d
  cat >/etc/systemd/system/wings.service.d/quick-tunnel.conf <<'EOF'
[Unit]
Requires=pterodactyl-quick-tunnel-config.service
After=pterodactyl-quick-tunnel-config.service
EOF
  cat >/etc/systemd/system/pteroq.service.d/quick-tunnel.conf <<'EOF'
[Unit]
Requires=pterodactyl-quick-tunnel-config.service
After=pterodactyl-quick-tunnel-config.service
EOF
  install -m 755 "$0" /usr/local/sbin/pterodactyl-trycloudflare
  systemctl daemon-reload
  systemctl start "$CONFIG_SERVICE"
  systemctl enable --now wings pteroq
}

refresh_urls() {
  systemctl restart "$PANEL_SERVICE" "$WINGS_SERVICE"
  systemctl restart "$CONFIG_SERVICE"
  systemctl restart wings pteroq
  cat /root/pterodactyl-quick-tunnel-urls.txt
}

main() {
  require_root
  case "${1:-}" in
    --install) install_services ;;
    --configure) configure_panel_and_wings ;;
    --refresh) refresh_urls ;;
    *)
      printf 'Pakai: sudo bash trycloudflare.sh --install|--refresh\n'
      exit 2
      ;;
  esac
}

main "$@"
