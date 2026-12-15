# Laptop power watch

The power watch sends Slack notices according to the laptop's profile:

- `stationary`: unplugged, battery at 50%, 20%, 15%, and 10%, and plugged back in.
- `mobile`: battery at 10% only.
- `off`: no notices.

It watches the adapter's `ExternalConnected` state rather than the power source: a charge limit can let the battery drain to about 80% while the laptop is still plugged in.

First set up the `k3dm-slack-webhook` Keychain item as described in [platform operations notifications](platform-ops-notifications.md). On each laptop, from the repository, install the appropriate profile:

```sh
# m4 and m5
make install-power-watch PROFILE=stationary
# m2
make install-power-watch PROFILE=mobile
```

To test, unplug the laptop for two minutes and check Slack, then plug it back in. Remove the agent with `make uninstall-power-watch`. A crash or sudden power cut cannot be reported by the laptop itself; an off-host heartbeat is a separate plan.

## 15% extras on m4 and m5

At 15% unplugged, the stationary profile also sends one iMessage and turns on Low Power Mode. It turns Low Power Mode off at 60% on AC. On each of m4 and m5, store the recipient in the Keychain (the command prompts for the value; `-U` replaces an existing item):

```sh
security add-generic-password -U -s k3dm-imessage-recipient -a "$USER" -w
make install-sudoers
```

The sudoers install supplies the two `pmset` rules. Be at the screen for the first iMessage: macOS asks whether `bash` may control Messages. This grant covers any bash script; revoke it under Privacy & Security → Automation.
