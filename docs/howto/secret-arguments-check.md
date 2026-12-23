# Secret arguments check

Every program on a computer can read the arguments of the others, so a password must not be an argument.
The pre-commit hook refuses a commit that adds one. `make check-secret-argv` runs the same check on the
files in your working tree, and `make test-pytest` runs it in CI.

## What it refuses

A variable with a secret name (`$DB_PASSWORD`, `${token}`, `$(API_KEY)`) in one of these places: `curl -H`, `-u`
and `-d`; `security add-*-password -w` (there any variable counts); options such as `--password` and `--token`;
`--from-literal`; `vault kv put`, `write` and `login`; `jq --arg`; the `ldap*` tools with `-w` or `-s`; `env NAME=...`;
`kubectl patch -p`; a `sed` script; `psql -c`; and an argument after `sh -c '...'` or `python3 -c '...'`.

The message shows the file, the line number and the rule, never the text of the line. There is no variable to skip the check.

## Repair a refused line

Send the secret on standard input, or through a file descriptor:

```bash
curl -H @<(printf 'Authorization: Bearer %s' "$TOKEN") "$url"
printf '%s' "$PASSWORD" | vault kv put secret/app password=-
```

`scripts/lib/keychain_write.sh` and `bin/cluster-status` show the forms this repository uses.

## The list of open places

`scripts/etc/agent/secret-argv-allowlist` has one line for each known place: fingerprint, path, rule and reason,
separated by tabs. The reason is a file in `docs/bugs/`, or `safe:` and why no secret is there.

- **You repaired a place:** remove its line in the same commit. The check refuses a line with no place.
- **You changed a listed line but did not repair it:** its fingerprint is new. Replace the line;
  `python3 scripts/check-secret-argv.py --print` shows the new one.
- **You want to add a line:** the reviewer must agree. The check cannot judge the reason.

The check reads text only. It does not see a secret in a variable with a neutral name such as `$value`, or a command
that is built over several lines of a script.
