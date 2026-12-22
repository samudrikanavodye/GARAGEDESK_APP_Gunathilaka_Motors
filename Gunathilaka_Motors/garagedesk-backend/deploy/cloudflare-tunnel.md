# Internet access with Cloudflare Tunnel

Customers use the mobile app from home on mobile data, so the server must be reachable from the internet over HTTPS.
Cloudflare Tunnel does this **without opening any port on the router**: a small program (`cloudflared`) on the garage
PC makes an outgoing connection to Cloudflare, and Cloudflare sends visitors of your address through it.

```
Customer phone ──HTTPS──▶ Cloudflare (TLS, firewall, DDoS protection) ──tunnel──▶ cloudflared on garage PC ──▶ http://localhost:8080
Garage Wi-Fi devices ───────────────────────────────────────────────────────────▶ http://<PC IP>:8080 (unchanged)
```

## What you need

- A domain name (about USD 10 a year), for example `gunathilakamotors.lk` or a `.com`. Add it to a free Cloudflare
  account and change the domain's name servers to the two Cloudflare gives you.
- The GarageDesk service installed and running (README, steps 1 to 6).

## 1. Create the tunnel (Cloudflare dashboard)

1. Cloudflare dashboard → **Zero Trust** → **Networks** → **Tunnels** → **Create a tunnel** → **Cloudflared**.
   Name it `garagedesk`.
2. Choose **Windows**. Cloudflare shows a command with a long token, like
   `cloudflared.exe service install eyJhIjoi...`. Keep this page open. **Treat the token like a password**: anyone
   with it can run your tunnel.
3. On the garage PC, download `cloudflared-windows-amd64.msi` from Cloudflare's downloads page and install it.
4. Open **Command Prompt as Administrator** and run the command from step 2. This installs `cloudflared` as a
   Windows service that starts with the PC.
5. Back in the dashboard the connector shows **Healthy**. Click **Next**.
6. Add a **public hostname** (published application):
   - Subdomain: `app` (or `booking`), Domain: your domain → address `https://app.your-domain`
   - Service: **HTTP**, URL: `localhost:8080`
7. Save. Test from a phone on mobile data: `https://app.your-domain/api/health` shows `"ok":true`.

Use this address when building the app: `--dart-define=SERVER_URL=https://app.your-domain`.

## 2. Cloudflare security settings

In the Cloudflare dashboard for your domain:

| Where | Setting |
| --- | --- |
| SSL/TLS → Edge Certificates | **Always Use HTTPS**: on. **Minimum TLS version**: 1.2. **HSTS**: enable (max-age 6 months, include subdomains only if every subdomain is HTTPS). |
| Security → WAF → Managed rules | Turn on the **Cloudflare Free Managed Ruleset** (or the full managed rules on a paid plan). |
| Security → Bots | **Bot Fight Mode**: on. |
| Security → WAF → Rate limiting rules | One rule: path starts with `/api/customer/login` or `/api/customer/register` or `/api/customer/password` or `/api/auth/login` or `/staff/login`, method POST, **10 requests per 10 seconds per IP → Block for 10 minutes** (the server also limits sign-ins itself). |
| Security → WAF → Custom rules | **Block** `URI Path equals "/api/setup"` (set-up only ever happens on the garage network; the server also refuses it from the internet). |
| Speed → Optimization | Turn **off** Rocket Loader and Email Address Obfuscation: they inject scripts that the staff pages' security policy blocks. |
| Caching → Configuration | Leave the default (Cloudflare does not cache the API's JSON or the signed-in pages). |

The Free plan's limits on how many of these rules you may create change over time; the settings above fit within
them at the time of writing.

## 3. Staff access from outside the garage (optional)

By default (`garagedesk.remote-staff: owner` in `config\application.yml`):

| From the internet | Allowed |
| --- | --- |
| Customers (mobile app) | Yes |
| Owner (mobile app and `https://app.your-domain/staff`) | Yes |
| Service advisors and technicians | No: they use `http://<PC IP>:8080/staff` on the garage Wi-Fi |

Other choices: `none` (no staff access from the internet at all; the `/staff` pages do not exist for internet
visitors) or `all`. Restart the service after changing it.

For an extra lock on the staff pages from the internet, add **Cloudflare Access** (Zero Trust → Access →
Applications → Self-hosted): application domain `app.your-domain`, path `staff`, policy "Allow" for the owner's
email address, login method "One-time PIN". The owner then gets an emailed code before the staff sign-in page
appears. Do **not** put Access in front of `/api`: the mobile app cannot pass it.

## 4. Keep it healthy

- `services.msc` shows two services: **GarageDesk API** and **Cloudflared agent**. Both start automatically.
- If the PC or the internet connection is down, customers see "Cannot reach the garage"; the owner's app keeps
  working offline and the staff web app keeps working on the garage Wi-Fi.
- Update `cloudflared` a few times a year (install the new .msi).
- Look at the **Security log** page (owner, staff web app) now and then for failed sign-ins from the internet.
- If the tunnel token leaks: dashboard → Tunnels → `garagedesk` → refresh the token, then run
  `cloudflared.exe service uninstall` and `cloudflared.exe service install <new token>` on the PC.
