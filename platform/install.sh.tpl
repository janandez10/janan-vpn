#!/usr/bin/env bash
# Janan Nodes installer — turns this VPS into a VPN server (Xray, VLESS + Reality) and registers it.
set -euo pipefail
API="__API__"
TOKEN="__TOKEN__"
PORT="${PORT:-443}"
SNI="${SNI:-www.microsoft.com}"

if [ "$(id -u)" != "0" ]; then echo "Please run as root (use: sudo -i)"; exit 1; fi
echo "==> Installing packages"
if command -v apt-get >/dev/null 2>&1; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -y >/dev/null; apt-get install -y curl unzip openssl ca-certificates >/dev/null
elif command -v dnf >/dev/null 2>&1; then dnf install -y curl unzip openssl ca-certificates >/dev/null
elif command -v yum >/dev/null 2>&1; then yum install -y curl unzip openssl ca-certificates >/dev/null
else echo "Unsupported system (need apt, dnf or yum)"; exit 1; fi

echo "==> Installing Xray"
bash -c "$(curl -fsSL https://github.com/XTLS/Xray-install/raw/main/install-release.sh)" @ install >/dev/null
XRAY=/usr/local/bin/xray

UUID="$($XRAY uuid)"
KEYS="$($XRAY x25519)"
PRIV="$(echo "$KEYS" | grep -i 'private' | head -1 | awk -F': *' '{print $2}' | tr -d ' \r')"
PUB="$(echo "$KEYS" | grep -iE 'public|password' | head -1 | awk -F': *' '{print $2}' | tr -d ' \r')"
SID="$(openssl rand -hex 8)"
if [ -z "$PRIV" ] || [ -z "$PUB" ]; then echo "Could not create Reality keys"; echo "$KEYS"; exit 1; fi

echo "==> Writing config"
mkdir -p /usr/local/etc/xray
cat > /usr/local/etc/xray/config.json <<JSON
{
  "log": { "loglevel": "warning" },
  "inbounds": [{
    "listen": "0.0.0.0", "port": $PORT, "protocol": "vless",
    "settings": { "clients": [{ "id": "$UUID", "flow": "xtls-rprx-vision" }], "decryption": "none" },
    "streamSettings": {
      "network": "tcp", "security": "reality",
      "realitySettings": {
        "show": false, "dest": "$SNI:443", "xver": 0,
        "serverNames": ["$SNI"], "privateKey": "$PRIV", "shortIds": ["$SID"]
      }
    },
    "sniffing": { "enabled": true, "destOverride": ["http", "tls", "quic"] }
  }],
  "outbounds": [{ "protocol": "freedom" }]
}
JSON

echo "==> Opening port $PORT"
if command -v ufw >/dev/null 2>&1 && ufw status | grep -q active; then ufw allow "$PORT"/tcp >/dev/null; fi
if command -v iptables >/dev/null 2>&1; then
  iptables -C INPUT -p tcp --dport "$PORT" -j ACCEPT 2>/dev/null || iptables -I INPUT -p tcp --dport "$PORT" -j ACCEPT || true
  command -v netfilter-persistent >/dev/null 2>&1 && netfilter-persistent save >/dev/null 2>&1 || true
fi

systemctl enable xray >/dev/null 2>&1
systemctl restart xray
sleep 2
systemctl is-active --quiet xray || { echo "Xray failed to start:"; journalctl -u xray -n 20 --no-pager; exit 1; }

IP="$(curl -fsSL https://api.ipify.org || curl -fsSL https://ifconfig.me)"
echo "==> Registering with Janan Nodes ($IP)"
RESP="$(curl -fsS -X POST "$API/api/enroll" -H 'content-type: application/json' \
  -d "{\"token\":\"$TOKEN\",\"ip\":\"$IP\",\"port\":$PORT,\"uuid\":\"$UUID\",\"pbk\":\"$PUB\",\"sid\":\"$SID\",\"sni\":\"$SNI\"}")" || { echo "Could not reach $API"; exit 1; }
echo "$RESP"
echo
echo "Done. This server is now listed in your Janan Nodes dashboard."
echo "If it shows offline, open TCP port $PORT in your provider's firewall / security group (Oracle, AWS and Google block it by default)."
