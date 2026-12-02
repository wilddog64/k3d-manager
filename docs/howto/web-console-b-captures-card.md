# Web Console B captures — the short card

One page for the sittings. Every command runs on **m4**, in a plain Terminal (not tmux or screen), from the
k3d-manager folder on branch `k3d-manager-v1.47.0`. Details and reasons: [the full how-to](web-console-b-captures.md).
Never paste a token into chat or a command line; the kit asks for it hidden.

## Sitting 1 (~20 min, no iPad)

In the Cloudflare dashboard:

0. **Once per account:** if Zero Trust shows "Welcome … Get started", activate **Zero Trust Free** ($0; it asks
   for a card on file and an authorization for usage above the free limits). A random team name is created for you.
   Add **One-time PIN** as a login method: Zero Trust → Integrations → Identity providers → Add → One-time PIN.
   In Cloudflare Dashboard, configure Email Routing (Email → Email Routing): create a custom address
   `<login>@<your-domain>` forwarding to your personal mailbox (the prefix before `@` must equal your m4 login name).
1. **Token:** profile icon → My Profile → API Tokens → Create Token → **Start from scratch**. Account: yours.
   Under **Cloudflare One / Zero Trust** tick **Read** only on: `Access: Apps and Policies`,
   `Access: Organizations, Identity Providers, and Groups`, `Access: SSH Auditing` (the SSH certificate authorities
   one; not mTLS or SAML), and `Cloudflare Tunnel` — the counter shows 4. No DNS needed. Keep the default 7-day
   expiry (it covers all sittings; deleted at the end). The summary must show four lines, all `Read`. Create, and
   keep the page open: the token is shown once.
2. **App:** Zero Trust → **Access controls** (click to expand) → **Applications** → Add → **Self-hosted**.
   Destinations: subdomain `capture`, domain `<your-domain>` (not `<account>.workers.dev`: a tunnel cannot publish under
   workers.dev), no path. Browser-based sessions **On**, protocol **SSH**. Access policies → Create new policy: name
   `wcb-capture-allow`, Allow, 6 hours, Include → Emails → `<login>@<your-domain>` (press Enter so it becomes a chip).
   Authentication: turn off "Accept all", choose **One-time PIN only**. **Details** (bottom): Name **`wcb-capture`**
   (replace the auto-filled `capture`), session 6 hours. Create.
3. **Tunnel:** **Networking → Tunnels** → Create → Cloudflared → name **`k3dm-capture-tunnel`** → Save. On the
   install page **run nothing** (never `cloudflared service install`); Continue stays grey until a connector runs, so
   leave the page. Open the tunnel → Routes → **Add route** → Published application: subdomain `capture`, domain
   `<your-domain>`, no path, Service URL **`ssh://127.0.0.1:42723`** (port required; 22 is your real sshd). This
   creates the DNS CNAME.

In Terminal:

4. `bin/k3dm-wcb-capture api`
   - It asks for the **account ID**: the 32 characters in the dashboard address bar (`dash.cloudflare.com/<id>/…`).
   - If the capture token is not in the Keychain, it offers to store it: answer `y`, copy the token from step 1's
     page, paste at macOS's hidden prompt.
   - It finds the app, tunnel, hostname and team itself and prints `resolved` lines. If one says `not resolved`, it
     asks for that one value (see the how-to for where to find it).
   - `Capture gateway CA too? [y/N]`: Enter.
5. Copy the **tunnel connector token** from step 3's page now (copying the account ID replaced it in the clipboard).
6. `bin/k3dm-wcb-capture stage`
   - Type `yes` when the commit matches the GitHub branch tip.
   - Paste the connector token at the hidden prompt. It asks for sudo once.
   - **Save the `sudo …rootd.py …` line it prints** for sitting 2.

## Sitting 2 (~90 min, iPad on home Wi-Fi)

Three Terminal windows on m4:

1. Window 1: the saved `sudo …rootd.py …` line from stage.
2. Window 2: `bin/k3dm-wcb-capture browser-up`. It prints the connector line for window 3.
3. Window 3: paste the connector line it printed.

**Login on iPad:** Always open a **Private Safari tab** to `https://capture.<your-domain>`. Choose **One-time PIN**,
enter `<login>@<your-domain>` (the email prefix must equal your m4 login name), retrieve OTP from forwarded email.
Never choose GitHub (the GitHub email's prefix will not match m4 login, causing SSH to be refused). Never enter a
key or password at a fallback prompt. Follow the screen: answer what Safari showed when the last session ended.
Change nothing on m4 between logins.

> [!NOTE]
> **Restart / stop:**
> - **Restart** (never `down`, which deletes the scratch directory with the connector token and terms): Ctrl-C all
>   three windows, `git pull`, `stage` (reuses the token), start window 1 with the new line it prints, `browser-up`,
>   start window 3 with the line it prints.
> - **Stopping:** close all three windows; a window left open burns rounds by the 1 h timeout.
> - **Redo a burned round:** move `<scratch>/browser/result-<round>` (and `sshd-<round>.txt`) aside, then `browser-up`.

**Window 2 typing rule:** Type a command in window 2 only when this card says so:
- `c5-notty` (Cloudflare shows "unable to open channel, ensure PermitTTY") → `result other`
- `c4-login2` refused → `result refused`

Then, in window 2:
- `bin/k3dm-wcb-capture c8` (follow prompts). For "Access required", configure the tunnel route's **Protect with Access**
  (Networking → Tunnels → tunnel → Routes → edit → Additional application settings → Access): team name prefilled,
  paste the AUD tag from the Access app (press Enter to make a chip, Save). Re-run `stage` and restart the root driver first. H2 is created at (a) with Access ON; H3 uses its own app and an `http_status:404` route. At (d), use a second plain Terminal for `HOME=<cfhome> cloudflared access login https://H3`. Turn H2 protection back ON when prompted. Clean up H2/H3 routes and the H3 app.
- **C2:** A self-hosted app has no disable switch. Toggle "Allow access through browser-based RDP, SSH, or VNC sessions"
  off and run `bin/k3dm-wcb-capture api --after-disable` (no questions). When turning it back on, select protocol **SSH**.
- `bin/k3dm-wcb-capture c9` (timed dashboard steps). **Warning:** c9 deletes the app and tunnel hostname as timed
  steps — never delete them by hand before c9!

## Sitting 3 (~30 min)

Sitting 3 needs window 1 (rootd) running; window 3 and the iPad are not needed.
Run `bin/k3dm-wcb-capture root-checks`, then `bin/k3dm-wcb-capture c14-plain`.

## End (~15 min)

1. `bin/k3dm-wcb-capture collect`: read each file, `y` to keep.
2. `bin/k3dm-wcb-capture down`.
3. In the dashboard delete: the `wcb-capture` app, H2 and H3 routes, the H3 app if made, the `k3dm-capture-tunnel` tunnel,
   the capture token, the Email Routing rule `<login>@<your-domain>`, and the One-time PIN policy entry / identity provider.
4. `security delete-generic-password -s k3dm-cloudflare-access-capture-token`
