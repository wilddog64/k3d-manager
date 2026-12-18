# Web console part B — capture kit how-to guide

> **Short version:** [the one-page card](web-console-b-captures-card.md). Since capture kit child c (`6b479708`), `api` asks only for the account ID (it resolves the app `wcb-capture`, the tunnel `k3dm-capture-tunnel`, the hostname and the team, and prompts only for a value it cannot resolve), offers to store a missing capture token through macOS's hidden prompt, and `stage` takes the connector token with one hidden paste. Steps 2 and 5 below (Keychain command, hand-made token file) and the five-ID list are kept for reference only.

This guide walks the operator through running the remaining Web Console Part B captures (C1–C5, C7–C9, C13(c), C14 plain, C15) using the guided capture tool `bin/k3dm-wcb-capture`.

Parent capture plan: [`docs/plans/v1.51.0-web-console-b-captures.md`](../plans/v1.51.0-web-console-b-captures.md).
Kit design and specification: [`docs/plans/web-console-b-capture-kit.md`](../plans/web-console-b-capture-kit.md).

---

## Where and when

- **Mac:** `m4` only (dev node at the desk). The m5 views required by the plan are already captured ([`docs/captures/2026-11-19-web-console/c6-m5.txt`](../captures/2026-11-19-web-console/README.md)).
- **Seat:** Operator at m4's own keyboard, using plain Terminal windows. Do not run over SSH (the login Keychain is typically locked there, plan C7) and do not run inside `tmux` or `screen` (capture plan safety rule: no capture where an agent reads the screen). Subcommands `api`, `stage`, `browser-up`, `c8`, `c9`, `collect`, and `c14-plain` refuse when `$TMUX` or `$STY` is set or an ancestor process is `tmux` or `screen`.
- **Browser:** iPad in Safari on home Wi-Fi (decision K1; cellular is an optional later repeat).
- **No reboot of m4 between sitting 1 and `down`:** macOS clears `/private/tmp` on reboot. If unprivileged scratch `(1)` (`/private/tmp/k3dm-captures-<date>/`) is lost while root scratch `(2)` (`/private/var/db/k3dm-capture-<date>/`) exists, the subcommands that look up the scratch directories refuse with `refused: operator scratch is missing`. `down` still runs: use it, then start again from sitting 1.

---

## Sittings

| Sitting | Captures | Operator actions | Time |
|---|---|---|---|
| 1 | setup, C1, C3, C8 tunnel object, C2 API schema | create the read-only capture token and store it in the Keychain; create the throwaway Access SSH app, its policy and the remotely managed throwaway tunnel from the how-to checklist; save the connector token to the scratch file; run `api`; run `stage` (sudo once) | ~45 min |
| 2 | C5 (three profiles), C4 (two logins), C15 (two logins), C8 (a)–(d), C2 dashboard half, C9 | keep three Terminal windows open on m4 (the root driver started with one `sudo`, `browser-up`, the connector); log in from the iPad and follow the recorder; between logins nothing is changed by hand; at the end run `c8` and the C9 steps the kit prompts | ~2–2.5 h |
| 3 | C13(c), C7, C14 plain terminal | run `root-checks` and `c14-plain` | ~30 min |
| end | — | run `collect`, read and approve each file; run `down`; delete the throwaway apps, tunnel and capture token in the dashboard | ~15 min |

Sitting 2 may be split at any profile boundary: `browser-up` resumes at the first profile without a `done-*` marker file.

---

## Step-by-step: Sitting 1

### 1. Dashboard setup checklist

1. **Create read-only capture token:**
   In Cloudflare Dashboard (`My Profile > API Tokens > Create Token > Custom token` / `Start from scratch`):
   Under **Cloudflare One / Zero Trust**, tick **Read** only on:
   - Account | Access: Apps and Policies | Read
   - Account | Access: Organizations, Identity Providers, and Groups | Read
   - Account | Access: SSH Auditing | Read (the SSH certificate authorities one; not mTLS or SAML)
   - Account | Cloudflare Tunnel | Read
   The counter shows 4. No DNS needed. Keep the default 7-day expiry (it covers all sittings; deleted at the end).
   The summary must show four lines, all `Read`.

2. **Store capture token in Keychain:**
   Store the token in the macOS login Keychain without displaying or echoing it:
   ```sh
   security add-generic-password -a <login> -s k3dm-cloudflare-access-capture-token -w
   ```
   (Type or paste the token at the secure password prompt). Verify presence by exit code only:
   ```sh
   security find-generic-password -s k3dm-cloudflare-access-capture-token >/dev/null && echo "Token present"
   ```

3. **Configure One-time PIN, Email Routing, and create throwaway Access SSH application:**
   In Cloudflare Dashboard:
   - Configure Email Routing (Email → Email Routing): create a custom address `<login>@<your-domain>` forwarding to your personal mailbox (the prefix before `@` must equal your m4 login name).
   - In Zero Trust (Integrations → Identity providers → Add), add **One-time PIN** as a login method.
   - In Zero Trust Dashboard (`Access > Applications > Add an application > Self-Hosted`):
     - Application Name: `wcb-capture`
     - Application Domain / Public Hostname: `capture.<your-domain>`
     - Application Type: SSH (browser-based terminal on, protocol SSH)
     - Session Duration: `6 hours`
     - Identity Providers: turn off "Accept all", choose **One-time PIN only** (never choose GitHub: terminal logs in as email prefix, which must match m4 login)
     - Policy: name `wcb-capture-allow`, Action `Allow`, `6 hours`, rule type `Include`, Selector `Emails`: `<login>@<your-domain>` (press Enter so it becomes a chip)
     - Additional Settings: Short-lived Certificate CA enabled for this app

4. **Create remotely managed throwaway tunnel:**
   In Zero Trust Dashboard (`Networks > Tunnels > Add a tunnel > Cloudflare managed`):
   - Tunnel Name: `k3dm-capture-tunnel`
   - Public Hostname: `capture.<your-domain>`
   - Service Type: `SSH`
   - Service URL: `ssh://127.0.0.1:42723`
   - Save tunnel. Copy the connector installation token (the token string itself, not the installation command line).

5. **Save connector token to scratch:**
   Create the unprivileged scratch directory `(1)` for today's date if not already created, and save the connector token mode `0600`:
   ```sh
   DATE=$(date +%Y-%m-%d)
   mkdir -m 0700 -p "/private/tmp/k3dm-captures-${DATE}"
   cat > "/private/tmp/k3dm-captures-${DATE}/tunnel-token"
   # (Paste connector token, press Return, then Ctrl-D)
   chmod 0600 "/private/tmp/k3dm-captures-${DATE}/tunnel-token"
   ```

### 2. Run `api`

Run the read-only Cloudflare API collector:
```sh
bin/k3dm-wcb-capture api
```
The command prompts for:
- `ACCOUNT_ID` (32 hex characters)
- `APP_ID` (32 hex characters or UUID)
- `TUNNEL_ID` (32 hex characters or UUID)
- Public hostname (e.g. `capture.<your-domain>`)
- Team name

It queries the C1 endpoints, C3 CA endpoint, and C8 tunnel object, validates the retrieved CA public key, and saves raw and filtered captures to `(1)/raw/` and `(1)/filtered/`.

### 3. Run `stage`

Ensure your working directory has a clean git status:
```sh
bin/k3dm-wcb-capture stage
```
The command:
- Checks `git status --porcelain` on the kit source files.
- Reads files with `git show <commit>:<path>`, displaying the commit and blob IDs.
- Prompts the operator to confirm matching origin on GitHub and type `yes`.
- Prompts for `sudo` to install root driver files into `/private/var/db/k3dm-capture-<date>/` mode `0755`/`0644`.
- Prints the exact command to start the root driver in Sitting 2.

---

## Step-by-step: Sitting 2

Sitting 2 requires three plain Terminal windows open on `m4`.

### 1. The three Terminal windows

- **Window 1 (Root driver):**
  Run the exact command printed by `stage`:
  ```sh
  sudo /Library/Developer/CommandLineTools/usr/bin/python3 -IS /private/var/db/k3dm-capture-<date>/rootd.py --scratch /private/tmp/k3dm-captures-<date> --login <login> --expect ...
  ```
  The driver validates file ownership and expected blob IDs, takes `rootd.lock`, and listens for supervisor requests.

- **Window 2 (Supervisor):**
  Start the supervisor:
  ```sh
  bin/k3dm-wcb-capture browser-up
  ```
  It verifies CA installation, prints the connector launch line for Window 3, and drives the profile sequence.

- **Window 3 (Connector):**
  Run `cloudflared` in the foreground with scratch `HOME`:
  ```sh
  HOME=/private/tmp/k3dm-captures-<date>/cfhome cloudflared tunnel --no-autoupdate --loglevel debug --logfile /private/tmp/k3dm-captures-<date>/connector.log run --token-file /private/tmp/k3dm-captures-<date>/tunnel-token
  ```
  > [!NOTE]
  > While the throwaway connector runs, part A's `make web-console-sshd-check` or `bin/k3dm-web-console-sshd check` may report its tunnel item as indeterminate because `ps` sees a running `cloudflared` process. This is expected and harmless during Sitting 2.

> [!NOTE]
> **Restart / stop / redo:**
> - **Restart** (never `down`, which deletes the scratch directory with connector token and terms): Ctrl-C all three windows, `git pull`, `stage` (reuses the token), start window 1 with the new line it prints, `browser-up`, start window 3 with the line it prints.
> - **Stopping:** close all three windows; a window left open burns rounds by the 1 h timeout.
> - **Redo a burned round:** move `<scratch>/browser/result-<round>` (and `sshd-<round>.txt`) aside, then `browser-up`.

### 2. Browser logins on the iPad

Always open a **Private Safari tab** on the iPad connected to home Wi-Fi and navigate to:
`https://capture.<your-domain>`

Log in choosing **One-time PIN**, enter `<login>@<your-domain>` (the email prefix must equal your m4 login name), and enter the OTP from your forwarded email.
Never choose GitHub (the browser terminal logs in as the Access identity's email prefix; GitHub would log in with the GitHub email prefix, causing SSH to be refused by m4). Never enter a key or password at a fallback prompt.

Follow the recorder prompts displayed in the browser terminal:
- **Attended start:** Only `c5` requires pressing Return within 120 seconds to begin. Subsequent local logins and steps start automatically.
- **Previous-session question:** For all profiles after `c5`, the recorder asks what Safari showed when the previous session ended (error page, reconnected automatically, blank, or other). Select the corresponding option.
- **`c5`:** Follow terminal checks: Ctrl-C, Ctrl-Z, Ctrl-\, 60-second unprompted window (switch tabs and back), terminal attribute query replies, and an idle hold.
- **`c5-exit`:** Finishes by itself (verifies non-zero exit code 3).
- **`c5-notty`:** Verifies behaviour with `PermitTTY no`.
- **`c4-login1`:** Certificate inspection via `AuthorizedPrincipalsCommand` and `$SSH_USER_AUTH`.
- **`c4-login2`:** Default certificate mapping without principals command.
- **`c15-a` & `c15-b`:** Host-key verification and rekey comparison (answers whether Safari displayed fingerprint, warning, or nothing).

**Window 2 behaviour and typing rule:**
Window 2 prints `skipping <round> (<word>)`, `recorded <round> = <word>`, and ignores a `result` typed before a login reaches sshd unless typed as `result <round> <word>`.
Type a command in window 2 only when the card says so:
- `c5-notty` (Cloudflare shows "unable to open channel, ensure PermitTTY") → `result other`
- `c4-login2` refused → `result refused`

Between logins, nothing is changed by hand on m4; the supervisor and root driver manage transitions.

### 3. C8 probe requests

After the browser profiles complete, run:
```sh
bin/k3dm-wcb-capture c8
```
1. Close all open iPad tabs pointing to `capture.<your-domain>`.
2. Re-run `bin/k3dm-wcb-capture stage` and restart the root driver window so it uses the updated allowlist. H1 is the existing Access app hostname. Follow prompts in order: (a) creates H2, an uncovered hostname, with `ssh://127.0.0.1:42723` and Protect with Access ON using H1 AUD; the kit waits for the post-change reload. (b2) is the H1 token positive control on H2. For (c), turn protection OFF only when prompted; the kit waits for reload before probing, then asks you to turn it back ON and waits again. For (d), create H3 with a second Access app and a route whose service is `http_status:404`; in a second plain Terminal window run `HOME=<cfhome> cloudflared access login https://H3`, then return to the kit. The kit probes H2 with the H3 token. Requests (a), (c), and (d) use the no-login probe; they do not open a browser. Follow the request prompts:
   - **(a):** H2 has Access required ON; request without a JWT.
   - **(b):** Access required `true`, valid JWT for the app.
   - **(c):** H2 protection OFF, request without JWT, then turn protection back ON when prompted.
   - **(d):** The kit asks whether to run it. If yes, create H3 with its own Access app and `http_status:404` route, log in from a second plain Terminal using `HOME=<cfhome> cloudflared access login https://H3`, then return to the kit.

> [!NOTE]
> For c8 "Access required", configure the tunnel route's **Protect with Access** setting (Networking → Tunnels → tunnel → Routes → edit → Additional application settings → Access): team name is prefilled, paste the AUD tag from the Access app (press Enter to make a chip, Save).
> The kit waits for each connector reload before sending the related request. If protection cannot be confirmed back ON, follow the on-screen warning immediately; the kit also submits `down`.

### 4. C2 dashboard half

A self-hosted app has no disable switch; the only switch is "Allow access through browser-based RDP, SSH, or VNC sessions" under application settings.
Toggle browser-based sessions off, run:
```sh
bin/k3dm-wcb-capture api --after-disable
```
Then turn it back on, selecting protocol **SSH** (turning it back on defaults or requires selecting protocol SSH).

### 5. C9 end-to-end and revoke ordering

> [!WARNING]
> c9 deletes the app and tunnel hostname as timed steps — never delete them by hand before c9!

Run:
```sh
bin/k3dm-wcb-capture c9
```
Follow the timestamped steps:
1. Confirm initial login with `<login>@<your-domain>` via One-time PIN on iPad works (`c9-hold` profile).
2. **K2 (d) dummy-email test:**
   - In Cloudflare Dashboard, temporarily edit the throwaway Access app's allow rule: change the allowed email to dummy email `nobody@example.invalid`.
   - On the iPad, open a **private Safari tab** to `https://capture.<your-domain>` and attempt login.
   - Confirm and record Access denial.
   - **Restore:** Change the allow rule back to `<login>@<your-domain>` immediately.
3. In Cloudflare Dashboard, click **Revoke existing sessions**. Record whether the open session survives and whether a fresh login requires re-authentication.
4. Stop driver (`c9-stop` boots out label). Record session fate and verify port 42723 is free.
5. Re-run `up-c9-hold`. Delete the throwaway application in Cloudflare Dashboard. Record open session fate and fresh attempt refusal.
6. Remove the public hostname entry from the tunnel in Cloudflare Dashboard. Record DNS resolution and fresh attempt results.

---

## Step-by-step: Sitting 3

Sitting 3 runs local checks on `m4` in a plain Terminal. Sitting 3 needs window 1 (rootd) running; window 3 and the iPad are not needed.

```sh
bin/k3dm-wcb-capture root-checks
bin/k3dm-wcb-capture c14-plain
```

- **`root-checks`:**
  - Local logins (c13, c7) need no Return; root-checks accepts the first host key itself.
  - Rootd survives a refused request (one `refused` line) but still stops on safety failures.
  - **C13(c):** Generates two throwaway user key pairs as you in `(1)/ca/`; the root driver creates two scratch CA keys in `(2)/c13/` (they never leave it), signs each user key, and puts CA-1 in `TrustedUserCAKeys`. It swaps the file to CA-2 without restarting sshd (the sshd PID is logged before and after), checks that cert 2 succeeds and cert 1 fails, swaps back and checks both again. The local `ssh` client runs as you, never under `sudo`.
  - **C7:** Runs profile `c7` with local `ssh` client and throwaway key to observe Keychain access from an SSH session and verify that root-only scratch directory `/private/var/db/k3dm-capture-<date>/denied` is denied.
- **`c14-plain`:**
  - Verifies `/dev/tty` availability inside `sudo` in a plain terminal (outside tmux/screen). Asks the operator whether "ok" appeared on the terminal before printing the exit code, rather than checking captured stdout.

---

## End of session and cleanup checklist

### 1. Collect capture artifacts

Run:
```sh
bin/k3dm-wcb-capture collect
```
Review each scanned and filtered capture file. Type `y` to accept clean files. The tool copies accepted files to `docs/captures/<date>-web-console-b/` and writes a summary `README.md`. It does not commit or stage.

### 2. Teardown local scratch resources

Run:
```sh
bin/k3dm-wcb-capture down
```
This boots out `com.k3d-manager.capture-sshd`, confirms port 42723 is free and removes `/private/var/db/k3dm-capture-<date>/`. It removes `/private/tmp/k3dm-captures-<date>/` only after `collect` has run or you choose to discard the captures, and is safe to run again.

### 3. Cloudflare dashboard cleanup checklist

Complete the following cleanup steps in Cloudflare Zero Trust:
- [ ] Delete primary throwaway Access app (`capture.<your-domain>`).
- [ ] Delete the H2 and H3 routes, and the H3 Access app if created for C8 (d).
- [ ] Delete throwaway Cloudflare Tunnel (`k3dm-capture-tunnel`).
- [ ] Delete or revoke the read-only capture API token.
- [ ] Delete Email Routing custom address / rule `<login>@<your-domain>`.
- [ ] Delete the throwaway `wcb-capture-*` policies. **Keep the One-time PIN login method while any other Access app uses it** (`stock-demo` does, 2026-12-18); deleting it locks out that app's users.
- [ ] Delete Keychain item on `m4`:
  ```sh
  security delete-generic-password -s k3dm-cloudflare-access-capture-token
  ```
- [ ] Confirm no stray policy or DNS entry remains for `<your-domain>`.
