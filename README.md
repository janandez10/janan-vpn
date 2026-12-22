# janan-vpn
Report for building Janan vpn

## Login (optional)
Set `authUrl` in `config/servers.json` (or `SettingsController.defaultAuthUrl`) to your login server.
While it is empty the login screen is skipped.

`POST authUrl` with JSON:
- login: `{"action":"login","username":"..","password":"..","app":"janan-vpn"}`
- silent re-check at app start: `{"action":"check","username":"..","token":".."}`

Reply with JSON: `{"ok":true,"expiry":"2026-12-31","token":"..."}` (or `"days":29` instead of `expiry`),
or `{"ok":false,"message":"Wrong password"}`. The app shows the days left, blocks connecting once the
account has expired, and signs the user out if the server answers `ok:false` on a re-check.

## Networks
The network list (Airtel / Lyca / MTN names) lives in `defaultProfiles()` in `lib/models/models.dart` and in
`profiles` in `config/servers.json`. SNI / host header are empty until you fill them in.

## Login server (`server/`)
Dependency-free Node server: users, passwords (scrypt), expiry, tokens and an admin page at `/admin`.
Env: `DATABASE_URL` (Neon Postgres), `ADMIN_TOKEN`, `TRUST_PROXY=true` on Render. Tests: `cd server && npm test`.

## Janan Nodes (`platform/`)
Turns any VPS into a VPN server for the app with one command, health-checks it and publishes it to the app.
1. Open `https://janan-nodes.onrender.com/admin`, enter the admin token, add a server name.
2. Run the shown `curl … | bash` on the VPS as root (Ubuntu/Debian/CentOS). It installs Xray (VLESS + Reality, port 443) and registers itself.
3. The server shows up in the dashboard and in the app (`/config.json` = `config/servers.json` + all online servers).
Env: `DATABASE_URL`, `ADMIN_TOKEN`, optional `PUBLIC_URL`, `BASE_CONFIG_URL`. Tests: `cd platform && npm test`.
Open TCP 443 in your provider's firewall (Oracle, AWS and Google block it by default).
