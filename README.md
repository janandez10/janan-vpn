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
