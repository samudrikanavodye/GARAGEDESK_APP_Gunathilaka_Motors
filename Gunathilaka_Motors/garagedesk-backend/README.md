# GarageDesk API: Gunathilaka Motors (backend)

Spring Boot 3 (Java 21) server with a PostgreSQL database for the GarageDesk workshop system. One server provides:

| Part | Who | Where |
| --- | --- | --- |
| **Customer API** (`/api/customer/**`) | Customers in the mobile app: sign up, vehicles, booking requests, job progress, invoices | Internet (Cloudflare Tunnel) |
| **Staff API** (`/api/**`) | The owner's mobile app (offline copy + sync) | Garage Wi-Fi, and the internet for the owner |
| **Staff web app** (`/staff`) | Service advisors and technicians (and the owner): bookings, workshop board, job cards, customers, parts, invoices, security log. Thymeleaf + Tailwind + htmx pages. | Garage Wi-Fi (`http://<PC IP>:8080/staff`) |

- **No sample data.** The database starts empty. The owner sets up the garage and the owner account from the garage network.
- **Customer booking:** a customer asks for a time; staff confirm it, offer another time, or decline; when the car arrives
  the booking becomes a job card. The owner sets opening hours, bays, slot length, notice, how far ahead, holidays.
  Booking stays off until the hours are set.
- The mobile app is a separate project (`garagedesk-app`).
- Production target: a Windows PC in the garage, running as a Windows service, reachable from the internet only through
  Cloudflare Tunnel (no open router ports). See **Deploy on the garage PC** and `deploy/cloudflare-tunnel.md`.

## Requirements

- Java 21 (Eclipse Temurin), PostgreSQL 13 or newer
- For development: IntelliJ IDEA (Community or Ultimate)

---

## Deploy on the garage PC

The PC should stay on during working hours, be on the garage Wi-Fi/LAN, and have a **fixed IP address**
(set a DHCP reservation in the router, so the phones always find it).

### 1. Install the software
1. **Java 21**: install Eclipse Temurin 21 (x64 .msi). In the installer, turn on **Set JAVA_HOME variable**.
2. **PostgreSQL**: install PostgreSQL 16 or 17 (EnterpriseDB installer). Remember the `postgres` password. Keep port 5432.
   PostgreSQL only listens on this PC by default. Leave it that way: the phones talk to the API, never to the database.

### 2. Create the database
Open `db/create-database.sql`, replace `CHANGE_ME` with a strong password, and run it in **pgAdmin → Query Tool**
(signed in as `postgres`) or **SQL Shell (psql)**. Keep the password for step 4.

### 3. Build the server and copy files
On the development laptop, in the project folder:

```
mvn -DskipTests package
```

(In IntelliJ: **Maven** panel → **Lifecycle** → **package**, with "Skip Tests" toggled.) This makes `target\garagedesk-api.jar`.

On the garage PC, create `C:\GarageDesk` and copy into it:
- `garagedesk-api.jar`
- the `deploy` folder → `C:\GarageDesk\deploy`
- **WinSW**: download `WinSW-x64.exe` from https://github.com/winsw/winsw/releases and save it as `C:\GarageDesk\garagedesk-service.exe`

### 4. Settings
PowerShell **as Administrator**:

```powershell
cd C:\GarageDesk\deploy
powershell -ExecutionPolicy Bypass -File .\configure.ps1
```

It asks for the database password and writes `C:\GarageDesk\config\application.yml` with a random sign-in secret.
Only Administrators and the service can read that file. Other settings (port, offline days, sign-in length) are in it too.

### 5. Install the service

```powershell
powershell -ExecutionPolicy Bypass -File .\install-service.ps1
```

It installs the **GarageDesk API** Windows service (starts with Windows, restarts if it stops),
opens TCP 8080 in the firewall for **Private** networks only, waits for the server, and prints the address for the phones,
for example `http://192.168.1.20:8080`.

> Windows must treat the garage network as **Private**: Settings → Network & Internet → Wi-Fi/Ethernet → the network → **Private network**.

### 6. First run
On a phone **on the garage Wi-Fi**, open the app → **Garage staff sign-in** → **Set up the garage and owner account**
(set-up is refused from the internet and once any account exists). Then in the app:
- **More → Staff accounts**: add service advisors and technicians. They sign in at `http://<PC IP>:8080/staff`.
- **More → Booking settings**: opening hours, bays, slot length, holidays, then turn on customer booking.

### 6b. Internet access for customers
Follow `deploy\cloudflare-tunnel.md` (about 20 minutes, needs a domain name). Then build the app with your address:
`flutter build apk --release --dart-define=SERVER_URL=https://app.your-domain`.

### 6c. Push notifications (optional)

The mobile app can get notifications (booking confirmed, new time offered, vehicle ready; and for the owner, new
booking requests) through **Firebase Cloud Messaging**. It is free. Without it, everything else works and customers still
get emails.

1. Go to <https://console.firebase.google.com>, **Create a project** (e.g. "GarageDesk"). Google Analytics is not needed.
2. Add the Android app to the project: in the app folder run `flutterfire configure` (see the app README). This
   registers the app and writes its settings into the app.
3. In the Firebase console: **Project settings (gear) › Service accounts › Generate new private key**. A JSON file downloads.
4. Copy it to `C:\GarageDesk\config\firebase-key.json`. **Treat it like a password**: anyone with it can send
   notifications to your customers. Never put it in git, email or a shared folder.
5. In `C:\GarageDesk\config\application.yml` set `garagedesk.firebase-credentials: config/firebase-key.json`
   and restart the service.
6. Check: the log says `Push notifications are on`, and `http://localhost:8080/api/health` shows `"push": true`.

Who gets what:

| Event | Sent to |
|---|---|
| Staff confirm, propose a new time, decline or cancel a booking | That customer |
| Job card set to **Ready** | That customer |
| Customer asks for a booking, cancels one, or accepts a new time | Owner (and advisors who use the app) |

Notifications are sent only after the change is saved, on a background thread, so a Firebase outage never slows the
workshop down. Phones that uninstalled the app are forgotten automatically, and phones not seen for 90 days are removed
nightly. After a password change or reset, phones signed in with the old password stop getting notifications.

### 7. Nightly backups

```powershell
powershell -ExecutionPolicy Bypass -File .\register-backup-task.ps1 -CopyTo "D:\GarageDeskBackups"
```

Runs `backup.ps1` every night at 21:00 (`-At "19:30"` to change it): a `pg_dump` into `C:\GarageDesk\backups`, kept 30 days.
`-CopyTo` is optional but strongly advised: a second copy on a USB disk or a OneDrive folder protects against a dead PC disk.
Test it once: `Start-ScheduledTask -TaskName "GarageDesk backup"`, then check the backups folder.

### Day-to-day
| Task | How |
|---|---|
| Stop / start / restart | `services.msc` → **GarageDesk API**, or `C:\GarageDesk\garagedesk-service.exe restart` |
| Logs | `C:\GarageDesk\logs\garagedesk.log` (rolls every 10 MB and daily, kept 30 days) |
| Is it up? | Open `http://localhost:8080/api/health` on the PC, or `http://<PC IP>:8080/api/health` on a phone |
| Forgotten owner password | Another owner resets it in the app. If there is no other owner, see **Recover the owner account** below |

### Update to a new version
1. Take a backup: `powershell -ExecutionPolicy Bypass -File C:\GarageDesk\deploy\backup.ps1`
2. `C:\GarageDesk\garagedesk-service.exe stop`
3. Replace `C:\GarageDesk\garagedesk-api.jar` with the new jar
4. `C:\GarageDesk\garagedesk-service.exe start`. Database changes are applied automatically on start (Flyway).

The phones keep working offline during the update and sync when the server is back.

### Restore a backup
1. `C:\GarageDesk\garagedesk-service.exe stop`
2. In PowerShell (adjust the PostgreSQL version folder and file name):

```powershell
$pg = "C:\Program Files\PostgreSQL\17\bin"
& "$pg\dropdb.exe"   -U postgres garagedesk
& "$pg\createdb.exe" -U postgres -O garagedesk garagedesk
& "$pg\pg_restore.exe" -U postgres -d garagedesk --no-owner --role=garagedesk C:\GarageDesk\backups\garagedesk-2026-12-01_2100.dump
```

3. `C:\GarageDesk\garagedesk-service.exe start`

Phones that synced after the backup was taken still hold the newer records locally. Changes they had not uploaded yet
are sent again; edits to records that no longer exist on the server show up under **More → Sync and offline changes** in the app, under *Refused by the server*.

### Move to a new PC
Install as above (steps 1 to 5), restore the latest backup, and copy `C:\GarageDesk\config\application.yml` from the old PC
(keeping its secret keeps everyone signed in). Give the new PC the old PC's IP address in the router, or change the address in the app.

### Recover the owner account
If the only owner forgets the password, set a new one directly in the database:

1. Make a BCrypt hash of a temporary password with any trusted tool, for example in Git Bash: `htpasswd -bnBC 10 "" TempPassword-2026 | tr -d ':'`
2. In pgAdmin (Query Tool on the `garagedesk` database), run:

```sql
UPDATE users SET password_hash = '<the hash from step 1>', token_version = token_version + 1
WHERE email = 'owner@example.lk';
```

3. Sign in with the temporary password and change it in the app straight away (**More → Settings → Change password**).

---

## Security notes

- Sign-in tokens are signed with the secret in `config\application.yml`. Changing the secret signs everyone out.
- Disabling a user, changing a role, or resetting a password signs that user out on every phone at their next contact with the server.
- After 5 wrong passwords an account is locked for 15 minutes.
- Passwords: at least 8 characters, stored as BCrypt hashes.
- **Internet traffic only through Cloudflare Tunnel**, over HTTPS, with Cloudflare's firewall, bot and DDoS protection in front.
  Never forward port 8080 on the router. Tomcat trusts "who is the visitor" headers only from `cloudflared` on 127.0.0.1,
  so devices on the garage network cannot fake their address.
- **Separate accounts and APIs.** Customer accounts can only use `/api/customer/**`, and every customer call works on the
  signed-in customer's own records (the customer id is looked up from the account on every call, never taken from the
  request). Staff accounts cannot use the customer API; customer accounts cannot sign in as staff.
- **Staff from the internet:** owner only by default (`garagedesk.remote-staff`). Advisors and technicians work on the
  garage Wi-Fi. First-run set-up is refused from the internet.
- **Password guessing:** an email is locked for 15 minutes after 5 wrong passwords; a network address after 20.
  Sign-in, sign-up and password-reset requests are limited to 10 a minute and 40 an hour per address, other requests to
  300 a minute. Wrong email and wrong password give the same answer.
- **Passwords:** at least 8 characters with letters and numbers, common passwords refused, stored as BCrypt (cost 12).
  Password-reset codes are 6 digits, emailed, valid 20 minutes, 5 tries, at most 3 an hour, stored only as a hash;
  the reply never reveals whether an email has an account.
- **Sessions:** tokens are signed with the secret in `config\application.yml` and carry a version: disabling a user,
  changing a role or a password signs that user out everywhere (app and web) at the next request.
  Web sessions: HttpOnly, SameSite=Lax cookie (Secure over HTTPS), new session id at sign-in, 8-hour timeout.
- **Web pages:** CSRF token on every form, strict Content-Security-Policy (no inline scripts, nothing from other sites),
  no framing, Thymeleaf escapes all output. Redirects after errors only go back to `/staff` pages.
- **Input limits:** request bodies over 8 MB are refused; photo uploads must really be JPEG, PNG or WebP (checked by
  content, not file name); all SQL uses parameters.
- **Job photos** are served only to signed-in staff (`/api/photos/{id}` with a token, `/staff/photos/{id}` with a session).
  Customers do not see internal notes, photos or cost prices.
- **Audit:** sign-ins, failed and locked sign-ins, refused remote sign-ins, account changes, password resets, voids, deletes,
  customer merges and booking decisions go to `audit_log` (owner: **Security log** in the web app; `GET /api/audit`).
- Swagger UI is off in production. Turn it on with `SWAGGER_ENABLED=true` (development run configuration already does).
- Customers can delete their own account in the app (needed for Google Play). The garage keeps its service and invoice records.

---

## Development (IntelliJ)

1. Create a local database with `db/create-database.sql` (any password for development).
2. **File → Open** → this folder → **Open as Project** → **Trust project**. Set **Project SDK** to 21.
3. Wait for Maven to download the libraries (**Maven** panel → **Reload All Maven Projects** if nothing happens).
4. Run **GarageDeskApplication** (the `.run/` configuration sets a development secret and turns Swagger on).
   Change `DATABASE_PASSWORD` in **Run → Edit Configurations** to your local password.
   Community edition: open `GarageDeskApplication.java` and click ▶, then add the same environment variables to its run configuration.
5. Swagger UI: http://localhost:8080/swagger-ui.html. `api.http` has ready-made requests.

### Settings (environment variables override `application.yml`)

| Variable | Default | Meaning |
|---|---|---|
| `DATABASE_URL` | `jdbc:postgresql://localhost:5432/garagedesk` | JDBC URL |
| `DATABASE_USER` / `DATABASE_PASSWORD` | `garagedesk` / (empty) | Database login |
| `JWT_SECRET` | (none: **required**, 32+ characters) | Signs sign-in tokens. The server refuses to start without it |
| `TOKEN_HOURS` | `720` (30 days) | How long a phone stays signed in, and so how long it can work offline |
| `SYNC_DAYS` | `120` | Finished jobs and invoices newer than this are kept on the phones (open jobs always are) |
| `PORT` | `8080` | HTTP port |
| `SWAGGER_ENABLED` | `false` | API docs at `/swagger-ui.html` |
| `LOG_FILE` | `logs/garagedesk.log` | Log file |
| `REMOTE_STAFF` | `owner` | Staff access from the internet: `none`, `owner` or `all` |
| `MAIL_FROM` | (empty) | Sender for emails; also set `spring.mail.*` (see `deploy/application.yml.example`) |
| `FIREBASE_CREDENTIALS` | (empty) | Path of the Firebase service-account key; empty = no push notifications |
| `THYMELEAF_CACHE` | `true` | Set `false` while editing web pages, to see changes without a restart |

## How offline sync works (server side)

- Phones create records with their own UUIDs, so a record made offline keeps the same id on the server.
- Every change a phone sends carries an `Idempotency-Key`. The server stores the answer in `processed_ops` (kept 60 days)
  and replays it if the same change arrives again, for example after a dropped connection. Nothing is applied twice.
- `GET /api/sync` returns everything a phone keeps: settings, staff, customers, vehicles, parts, open jobs, and jobs and invoices from the last `SYNC_DAYS`.
- Rules are still checked on the server when changes arrive (stock can't go negative, locked invoices, roles). A rejected change
  is shown on the phone under **More → Sync and offline changes**, where it can be retried or discarded.

## API

All endpoints are under `/api`, JSON in and out. Send `Authorization: Bearer <token>`
(except the public ones). Errors are `{"error": "message"}` with status 400, 401, 403, 404, 409, 413 or 429.

| Area | Endpoints |
|---|---|
| Public | `GET /health`, `POST /setup` (first run, garage network only), `POST /auth/login` (staff) |
| Customer, public | `GET /customer/garage`, `POST /customer/register`, `POST /customer/login`, `POST /customer/password/forgot`, `POST /customer/password/reset` |
| Customer, signed in | `GET/PATCH /customer/me`, `POST /customer/me/password`, `POST /customer/me/delete`, `GET/POST /customer/vehicles`, `PATCH /customer/vehicles/{id}`, `GET /customer/availability?date=`, `GET/POST /customer/appointments`, `POST /customer/appointments/{id}/cancel`, `POST /customer/appointments/{id}/accept`, `GET /customer/jobs`, `GET /customer/invoices` |
| Appointments (staff) | `GET /appointments?status=open\|action\|<status>&from=&to=&customerId=`, `GET /appointments/{id}`, `POST /appointments`, `POST /appointments/{id}/confirm\|propose\|decline\|cancel\|no-show\|arrived`, `GET /availability?date=&minutes=` |
| Booking rules | `GET /booking-settings`, `PUT /booking-settings` (owner), `POST /closed-dates`, `DELETE /closed-dates/{date}` (owner) |
| Security log | `GET /audit?limit=` (owner) |
| Photos | `GET /photos/{id}` (staff) |
| Account | `GET /auth/me`, `POST /auth/password` |
| Staff (owner) | `GET/POST /users`, `PATCH /users/{id}`, `POST /users/{id}/password` |
| Sync | `GET /sync`, `GET /dashboard` |
| Jobs | `GET /jobs?status=open&date=&from=&to=&techId=&q=`, `POST /jobs`, `GET/PATCH/DELETE /jobs/{id}` |
| Job workflow | `POST /jobs/{id}/status`, `PATCH /jobs/{id}/checklist/{position}`, `POST/DELETE /jobs/{id}/parts[/{lineId}]`, `POST/DELETE /jobs/{id}/labour[/{lineId}]`, `POST /jobs/{id}/notes`, `POST/DELETE /jobs/{id}/photos[/{photoId}]`, `PUT /jobs/{id}/signature`, `POST /jobs/{id}/invoice` |
| Invoices | `GET /invoices?status=`, `GET /invoices/{id}`, `POST /invoices/{id}/pay`, `POST /invoices/{id}/void` |
| Customers & vehicles | `GET/POST /customers`, `GET/PATCH/DELETE /customers/{id}`, `POST /customers/{id}/merge-into/{targetId}`, `GET/POST /vehicles`, `PATCH /vehicles/{id}` |
| Technicians | `GET/POST /technicians`, `PATCH/DELETE /technicians/{id}`, `POST /technicians/{id}/clock`, `GET /technicians/{id}/time` |
| Parts & stock | `GET /parts?low=true`, `POST /parts`, `PATCH/DELETE /parts/{id}`, `POST /parts/{id}/adjust`, `GET /parts/{id}/movements` |
| Settings | `GET/PATCH /settings` |
| Push notifications | `POST /devices`, `POST /devices/remove` (staff); `POST /customer/devices`, `POST /customer/devices/remove` (customers) |

## Project layout

```
pom.xml
db/create-database.sql                    one-time database setup
deploy/                                   Windows service, settings, firewall, backups, Cloudflare Tunnel guide
frontend/tailwind.css                     Tailwind source for the staff web pages (see frontend/README.md)
.run/GarageDeskApplication.run.xml        IntelliJ run configuration (development)
src/main/resources/application.yml        defaults (env variables and config\application.yml override)
src/main/resources/db/migration/          Flyway SQL migrations (V3: customers, appointments, opening hours, audit log)
src/main/resources/templates/staff/       staff web pages (Thymeleaf)
src/main/resources/static/                built CSS, htmx, app.js
src/main/java/lk/gunathilakamotors/garagedesk/
  config/    security chains (API tokens, staff web sessions), rate limits, account/idempotency filter, Swagger
  web/       REST controllers (staff API, customer API, appointments)
  staffweb/  staff web app controllers, sign-in, session check, page helpers
  service/   business rules (jobs, stock, invoices, people, accounts, auth, booking, appointments,
             customer portal, password reset, mail, audit, housekeeping)
  read/      queries that build the JSON the app uses
  common/    errors, validation, SQL helper
src/test/.../ApiIntegrationTest.java      end-to-end API test
```

## Integration test

It **erases all data** in the database it uses, so give it its own database:

```
createdb -U postgres -O garagedesk garagedesk_test
set GARAGEDESK_IT=true
set DATABASE_URL=jdbc:postgresql://localhost:5432/garagedesk_test
set DATABASE_PASSWORD=your-password
set JWT_SECRET=any-test-secret-of-at-least-32-characters
mvn test
```

Without `GARAGEDESK_IT=true` it is skipped, so `mvn package` works without a test database.

## Troubleshooting

| Message | Fix |
|---|---|
| `garagedesk.jwt-secret must be set` | Set `JWT_SECRET` (development) or run `configure.ps1` (garage PC) |
| `password authentication failed for user "garagedesk"` | Wrong database password in the run configuration or `config\application.yml` |
| `database "garagedesk" does not exist` | Run `db/create-database.sql` |
| `Port 8080 was already in use` | Change `server.port` (or `PORT`), the firewall rule, and the address in the app |
| Phones can't connect, PC can | Network not set to **Private**, firewall rule missing, or the PC's IP changed |
| `release version 21 not supported` | Project SDK → 21, and **Settings → Build Tools → Maven → Runner → JRE** → 21 |
| Any compile error | Send the message. This build has not been compiled with the real Spring libraries here, so a small fix may be needed |
