# Web Console B captures — the short card

One page for the sittings. Every command runs on **m4**, in a plain Terminal (not tmux or screen), from the
k3d-manager folder on branch `k3d-manager-v1.47.0`. Details and reasons: [the full how-to](web-console-b-captures.md).
Never paste a token into chat or a command line; the kit asks for it hidden.

## Sitting 1 (~20 min, no iPad)

In the Cloudflare dashboard:

0. **Once per account:** if Zero Trust shows "Welcome … Get started", activate **Zero Trust Free** ($0; it asks
   for a card on file and an authorization for usage above the free limits). A random team name is created for you.
   Add **GitHub** as a login method: Zero Trust → Integrations → Identity providers → Add → GitHub (needs a GitHub
   OAuth app: Settings → Developer settings → OAuth Apps; callback URL shown by Cloudflare). Done 2026-11-28 except
   GitHub.
1. **Token:** profile icon → My Profile → API Tokens → Create Token → **Start from scratch**. Account: yours.
   Under **Cloudflare One / Zero Trust** tick **Read** only on: `Access: Apps and Policies`,
   `Access: Organizations, Identity Providers, and Groups`, `Access: SSH Auditing` (the SSH certificate authorities
   one; not mTLS or SAML), and `Cloudflare Tunnel` — the counter shows 4. No DNS needed. Keep the default 7-day
   expiry (it covers all sittings; deleted at the end). The summary must show four lines, all `Read`. Create, and
   keep the page open: the token is shown once.
2. **App:** Zero Trust → **Access controls** (click to expand) → **Applications** → Add → **Self-hosted**.
   Destinations: subdomain `capture`, domain **`3ai-talk.org`** (not `k3dm.workers.dev`: a tunnel cannot publish under
   workers.dev), no path. Browser-based sessions **On**, protocol **SSH**. Access policies → Create new policy: name
   `wcb-capture-allow`, Allow, 6 hours, Include → Emails → your GitHub email (press Enter so it becomes a chip).
   Authentication: turn off "Accept all", choose **GitHub only**. **Details** (bottom): Name **`wcb-capture`**
   (replace the auto-filled `capture`), session 6 hours. Create. Done 2026-11-28 (login method still the built-in one
   until GitHub is added).
3. **Tunnel:** **Networking → Tunnels** → Create → Cloudflared → name **`k3dm-capture-tunnel`** → Save. On the
   install page **run nothing** (never `cloudflared service install`); Continue stays grey until a connector runs, so
   leave the page. Open the tunnel → Routes → **Add route** → Published application: subdomain `capture`, domain
   `3ai-talk.org`, no path, Service URL **`ssh://localhost:42723`** (port required; 22 is your real sshd). This
   creates the DNS CNAME. Done 2026-11-28.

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

On the iPad, Safari → `https://capture.<your-domain>` and follow the screen: press Return to start each profile,
answer what Safari showed when the last session ended. Change nothing on m4 between logins. Stop at any profile and
resume later with `browser-up`.

Then, in window 2: `bin/k3dm-wcb-capture c8` (follow the four prompts), switch the app off in the dashboard and run
`bin/k3dm-wcb-capture api --after-disable` (no questions), then `bin/k3dm-wcb-capture c9` (timed dashboard steps).

## Sitting 3 (~30 min)

`bin/k3dm-wcb-capture root-checks`, then `bin/k3dm-wcb-capture c14-plain`.

## End (~15 min)

1. `bin/k3dm-wcb-capture collect`: read each file, `y` to keep.
2. `bin/k3dm-wcb-capture down`.
3. In the dashboard delete: the `wcb-capture` app (and `capture-other` if made), the `k3dm-capture-tunnel` tunnel,
   the capture token.
4. `security delete-generic-password -s k3dm-cloudflare-access-capture-token`
