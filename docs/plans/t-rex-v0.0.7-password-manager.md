# t-rex v0.0.7: fill a password from a password manager (stub)

**Status:** STUB — 2026-12-22 (Claude): wish recorded, release proposed by Claude (v0.0.5 and v0.0.6 are full); no design, not reviewed, no Acceptance, not to be dispatched
**Operator, 2026-12-22:** "another feature I like to add to t-rex: an iTerm like password manager: opt+cmd f to trigger it. I wonder if we can use Apple Watch to authenticate, and optional use MFA"
**Repo:** `wilddog64/t-rex` (private)
**Depends on:** child C of [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md) (`secret` state of a pane), prefix keys (A2b-3b)

## Wish

A key opens a list of names. The user picks one and confirms with the Apple Watch or Touch ID. t-rex types the password into the focused pane. It never shows the password.

**Key and purpose (operator, 2026-12-22):** "how about ctrl+a f? it is for me as easy to enter sudo, ssh, and other senstive info". So: prefix `f`. The key is free today (`src/client/keys.rs`, `dbf6142`; the `f` of copy mode works
only inside copy mode). The list holds passwords for `sudo` and `ssh`, and other secret texts, so an entry is a name and a secret, not always a login.

## Facts (2026-12-22)

1. iTerm2 has this function itself, with the same key: Option+Command+F opens its Password Manager ([issue 10682](https://gitlab.com/gnachman/iterm2/-/work_items/10682)). So the key does not reach t-rex. iTerm2 types
   into its own session, so the text should reach the focused pane of t-rex. **Not tested yet.**
2. A terminal does not send the Command key to a program. The operator chose prefix `f`. A key mapping in iTerm2 can also send it.
3. Apple has a policy for Touch ID or Watch: `deviceOwnerAuthenticationWithBiometricsOrCompanion`, macOS 15 and later
   ([Apple](https://developer.apple.com/documentation/localauthentication/lapolicy/deviceownerauthenticationwithbiometricsorcompanion.md)). Our Macs run 27.3.1. A nearby paired Watch is necessary. To prove with a small test program.
4. A Keychain item that itself demands Touch ID needs a program signed with an App ID entitlement and a provisioning profile
   ([Apple forum](https://developer.apple.com/forums/thread/759481)). Without this, t-rex can only ask for Touch ID first and then read a normal item. Then the check is in t-rex and not in the Keychain, so another program of the same user can go around it.
5. The approval is only possible on the Mac where the user sits (screen, Watch nearby). In a session over ssh the client side must do it, not the server side.
6. `ssh host` in a pane keeps the local state `raw`, so t-rex cannot see a remote password prompt (`t-rex-v0.0.2-panes.md`, known gap).

## Rules (security, from the existing plans)

- The user starts each fill. t-rex never fills by itself, and no agent, message or protocol request can start it.
- The password never goes to a log, the screen, an argument, the environment, a file, or a view that an agent can read. Memory is cleared after use.
- The name of the target pane, its program and its host are shown before the approval. When the pane is not at a known password prompt, t-rex says so and asks again.
- No Enter after the password unless the user sets this.
- t-rex does not make its own password store. It reads an existing one.

## Open, for the operator

1. What MFA means here: a second check before t-rex fills a password, or t-rex also fills one-time codes. One-time codes in the same store as the password make the two factors one: who opens the store has both.
2. Which store: the macOS Keychain, or the password manager that the operator uses.
3. If the iTerm2 function works well inside t-rex (fact 1), is an own function still necessary? It is for terminals without it, for example on Windows.

## Open, technical (Claude)

- Prove which cases need no password at all, so that the list stays short: `sudo` on the Mac where the user sits can use Touch ID (`pam_tid.so` in `/etc/pam.d/sudo_local`), and an ssh key can get its passphrase from the Keychain. Both are
  outside t-rex and need the operator's yes. Over ssh, `sudo` on the other Mac still needs the password: this is the main case for prefix `f`.
- That main case is also the one where t-rex cannot see the password prompt (fact 6). The user must see the target and confirm it.
- Test fact 1 with a dummy password in a pane with `read -s`, also with two panes and over ssh.
- Test fact 3 with a small signed and unsigned program, with the lid closed, and with the Watch away.
