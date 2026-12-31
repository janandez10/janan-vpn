# Free test server on InstaBox (VLESS + WebSocket + TLS)

This is a throwaway server for testing the Janan VPN **app** end-to-end — login,
config fetch, connect — without needing a real VPS. It runs on a free InstaBox
machine, which only forwards HTTP(S) traffic, so it uses **VLESS over WebSocket
+ TLS** instead of the Reality setup the `platform/` nodes use (Reality needs
raw TCP, which InstaBox doesn't expose).

It is **not** meant to be a real production server: it's unauthenticated beyond
the UUID, runs on free/shared infra, and should be torn down once the app is
confirmed working.

## 1. Install Xray on the InstaBox machine

Open the machine's terminal (instabox.sh) and run:

```bash
sudo bash -c "$(curl -fsSL https://github.com/XTLS/Xray-install/raw/main/install-release.sh)" @ install
```

## 2. Write the config

```bash
sudo mkdir -p /usr/local/etc/xray
sudo tee /usr/local/etc/xray/config.json > /dev/null <<'JSON'
{
  "log": { "loglevel": "warning" },
  "inbounds": [{
    "listen": "127.0.0.1",
    "port": 8080,
    "protocol": "vless",
    "settings": {
      "clients": [{ "id": "7830efb9-9361-42ae-b8ad-359bf6bc05bb" }],
      "decryption": "none"
    },
    "streamSettings": {
      "network": "ws",
      "wsSettings": { "path": "/janan" }
    },
    "sniffing": { "enabled": true, "destOverride": ["http", "tls", "quic"] }
  }],
  "outbounds": [{ "protocol": "freedom" }]
}
JSON
sudo systemctl enable xray
sudo systemctl restart xray
sudo systemctl status xray --no-pager
```

It listens on `127.0.0.1:8080`, plain (no TLS) — InstaBox's edge adds HTTPS
when you publish the port, so Xray itself doesn't need a certificate.

## 3. Publish the port

In the InstaBox web UI: open the machine → **Ports** tab → **Publish port** →
enter `8080`. It will give you a public HTTPS address, something like
`https://<something>.instabox.sh`. **Send that exact address back** — the
vless link below needs it for both the TLS server name and the Host header.

## 4. The test link

Once the public host is known (`<PUBLIC_HOST>` below, without `https://`):

```
vless://7830efb9-9361-42ae-b8ad-359bf6bc05bb@<PUBLIC_HOST>:443?encryption=none&security=tls&type=ws&host=<PUBLIC_HOST>&path=%2Fjanan&sni=<PUBLIC_HOST>#Janan-Test
```

Paste that straight into the Janan VPN app: drawer → **Import** → **Paste**
(or scan it as a QR code). The app's `LinkParser` reads `vless://` links
natively, so no app code changes or app-config push is needed for this test.

## 5. Tear down when done

```bash
sudo systemctl stop xray
sudo systemctl disable xray
```

And un-publish the port / delete the InstaBox machine if you don't need it
for anything else.

## Once this proves the app works

Don't leave traffic running through this free, unauthenticated test server
long-term. The next step is a real VPS (your own, via Oracle/Hetzner/
Simafri/etc.) running the `platform/install.sh.tpl` installer, which sets up
VLESS + **Reality** on port 443 and registers with your Janan Nodes dashboard
properly, with health checks and the real `config.json` feed.
