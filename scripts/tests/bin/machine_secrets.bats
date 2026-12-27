#!/usr/bin/env bats
bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  # shellcheck source=../test_helpers.bash
  source "${ROOT}/scripts/tests/test_helpers.bash"
  TMP="$BATS_TEST_TMPDIR"
  mkdir -p "$TMP/bin" "$TMP/home"
  export PATH="$TMP/bin:$PATH" HOME="$TMP/home" K3DM_SECRETS_PASSPHRASE_FILE="$TMP/pass"
  printf 'test passphrase\n' > "$K3DM_SECRETS_PASSPHRASE_FILE"
  export SECURITY_LOG="$TMP/security.log" FIXTURE="$TMP/items" UNLOCK_FAIL_FILE="$TMP/unlock-fail"
  export OPENSSL_LOG="$TMP/openssl.log" REAL_OPENSSL="$(command -v openssl)"
  : > "$SECURITY_LOG"
  : > "$FIXTURE"
  cat > "$TMP/bin/security" <<'SH'
#!/usr/bin/env bash
printf 'argv:' >> "$SECURITY_LOG"
printf ' <%s>' "$@" >> "$SECURITY_LOG"
printf '\n' >> "$SECURITY_LOG"
case "$1" in
  show-keychain-info)
    [[ -z "${LOCAL_LOCKED_KEYCHAIN:-}" ]] || { printf 'User interaction is not allowed.\n' >&2; exit 36; }
    printf 'keychain settings for %s\n' "$2"
    ;;
  unlock-keychain)
    IFS= read -r unlock_value
    printf 'unlock-keychain <%s>\n' "$*" >> "$SECURITY_LOG"
    [ ! -e "$UNLOCK_FAIL_FILE" ] || exit 1
    [[ "$unlock_value" == fixture-password ]]
    ;;
  dump-keychain)
    while IFS=$'\t' read -r svc acct value; do
      printf 'keychain: "/fixture.keychain-db"\nversion: 256\nclass: "genp"\nattributes:\n    0x00000007 <blob>="%s"\n    "acct"<blob>="%s"\n    "svce"<blob>="%s"\n' "$svc" "$acct" "$svc"
    done < "$FIXTURE"
    ;;
  find-generic-password)
    svc='' acct=''
    while (($#)); do case "$1" in -s) svc="$2"; shift 2 ;; -a) acct="$2"; shift 2 ;; *) shift ;; esac; done
    if [[ -n "$acct" ]] && awk -F '\t' -v s="$svc" -v a="$acct" '$1==s && $2==a {found=1} END {exit !found}' "$FIXTURE"; then
      awk -F '\t' -v s="$svc" -v a="$acct" '$1==s && $2==a {print "password: 0x" $3}' "$FIXTURE" >&2
      exit 0
    fi
    exit 44
    ;;
  -i)
    while IFS= read -r line; do
      printf '%s\n' "$line" >> "$SECURITY_LOG.stdin"
      read -r -a words <<< "$line"
      [[ "${words[0]}" == add-generic-password ]] && printf '%s\t%s\t%s\n' "${words[3]}" "${words[5]}" 00 >> "$FIXTURE"
    done
    exit 0
    ;;
esac
SH
  chmod +x "$TMP/bin/security"
  cat > "$TMP/bin/openssl" <<'SH'
#!/usr/bin/env bash
printf 'openssl argv:' >> "$OPENSSL_LOG"
printf ' <%s>' "$@" >> "$OPENSSL_LOG"
printf '\n' >> "$OPENSSL_LOG"
exec "$REAL_OPENSSL" "$@"
SH
  chmod +x "$TMP/bin/openssl"
  SCRIPT="${MACHINE_SECRETS_SOURCE:-$ROOT/bin/k3dm-machine-secrets}"
}

@test "N2: failed local keychain unlock exits before ssh" {
  make_fake_ssh
  export LOCAL_LOCKED_KEYCHAIN=1
  : > "$UNLOCK_FAIL_FILE"
  tty_run $'fixture-password\nfixture-password' "$SCRIPT" pull --from old-mac.local --role hub
  [[ "$output" != *'Operation not permitted'* ]] || skip 'sandbox cannot read a silent password from its pseudo-terminal'
  [ "$status" -ne 0 ]
  [[ "$output" == *"could not unlock this Mac"* ]]
  [ ! -s "$SSH_LOG" ]
  run ! grep -Fq 'fixture-password' "$SECURITY_LOG" "$SSH_LOG"
}

@test "M1/M2/N1: locked local keychain unlocks once before streaming; unlocked keychain does not prompt" {
  make_fake_ssh
  printf 'k3dm-cloudflare-api-token\tk3dm\t746f6b656e\n' > "$FIXTURE"
  export LOCAL_LOCKED_KEYCHAIN=1
  tty_run $'fixture-password\nfixture-password' "$SCRIPT" pull --from old-mac.local --role hub --force
  [[ "$output" != *'Operation not permitted'* ]] || skip 'sandbox cannot read a silent password from its pseudo-terminal'
  [ "$status" -eq 0 ] || { printf 'status=%s output=%s\\n' "$status" "$output"; cat "$SECURITY_LOG" "$SSH_LOG"; return 1; }
  [[ "$output" == *"Login password for this Mac"* ]]
  [ "$(grep -c '^argv: <unlock-keychain>' "$SECURITY_LOG")" -eq 2 ]
  [[ "$output" == *'exported k3dm-cloudflare-api-token k3dm'* ]]
  grep -Fq 'add-generic-password -U -s k3dm-cloudflare-api-token -a k3dm -X 746f6b656e' "$SECURITY_LOG.stdin"
  run ! grep -Fq 'fixture-password' "$SECURITY_LOG" "$SSH_LOG"
  export LOCAL_LOCKED_KEYCHAIN=''
  : > "$SECURITY_LOG"
  tty_run fixture-password "$SCRIPT" pull --from old-mac.local --role hub
  [ "$status" -eq 0 ]
  [[ "$output" != *"Login password for this Mac's keychain"* ]]
}

tty_run() {
  command -v script >/dev/null || skip 'script(1) is required for a pseudo-terminal'
  local input="$1"; shift
  local wrapper="$TMP/tty-wrapper"
  printf '#!/usr/bin/env bash\nexec' > "$wrapper"
  printf ' %q' "$@" >> "$wrapper"
  printf '\n' >> "$wrapper"
  chmod +x "$wrapper"
  printf '%s\n' "$input" > "$TMP/tty-input"
  if [[ "$(uname -s)" == Darwin ]]; then
    run bash -c "{ /bin/sleep 1; cat '$TMP/tty-input'; /bin/sleep 2; } | script -q /dev/null '$wrapper'"
  else
    run bash -c "{ /bin/sleep 1; cat '$TMP/tty-input'; /bin/sleep 2; } | script -qec '$wrapper' /dev/null"
  fi
  [[ "$output" != *'Operation not permitted'* ]] || skip 'sandbox pseudo-terminal does not permit terminal reads'
}

make_fake_ssh() {
  export SSH_LOG="$TMP/ssh.log" SSH_FAIL_FILE="$TMP/ssh-fail" K3DM_SECRETS_REMOTE_BASH="$(command -v bash)"
  : > "$SSH_LOG"
  mkdir -p "$HOME/src/gitrepo/personal"
  ln -s "$ROOT" "$HOME/src/gitrepo/personal/k3d-manager"
  cat > "$TMP/bin/ssh" <<'SH'
#!/usr/bin/env bash
printf 'argv:' >> "$SSH_LOG"
printf ' <%s>' "$@" >> "$SSH_LOG"
printf '\n' >> "$SSH_LOG"
[ ! -e "$SSH_FAIL_FILE" ] || { printf 'ssh: connect to host refused\n' >&2; exit 255; }
cd "$HOME" && exec bash -c "${!#}"
SH
  chmod +x "$TMP/bin/ssh"
}

encrypt_v2() {
  local out="$1" records digest
  records="$(cat)"
  if [[ -n "$records" ]]; then digest="$(printf '%s\n' "$records" | "$REAL_OPENSSL" dgst -sha256)"
  else digest="$(printf '%s' '' | "$REAL_OPENSSL" dgst -sha256)"; fi
  digest="${digest##* }"
  { printf '# k3dm-machine-secrets v2\n'; [[ -z "$records" ]] || printf '%s\n' "$records"; printf '# sha256 %s\n' "$digest"; } |
    "$REAL_OPENSSL" enc -aes-256-cbc -pbkdf2 -iter 200000 -salt -pass "file:$K3DM_SECRETS_PASSPHRASE_FILE" -out "$out"
}

@test "M6/N6: pull streams records through ssh into the import with no secret in any argv" {
  make_fake_ssh
  printf 'k3dm-cloudflare-api-token\tk3dm\t746f6b656e\n' > "$FIXTURE"
  tty_run fixture-password "$SCRIPT" pull --from old-mac.local --role hub --force
  [ "$status" -eq 0 ]
  [[ "$output" == *'exported k3dm-cloudflare-api-token k3dm'* ]]
  grep -Fq 'add-generic-password -U -s k3dm-cloudflare-api-token -a k3dm -X 746f6b656e' "$SECURITY_LOG.stdin"
  grep -Fq '<old-mac.local>' "$SSH_LOG"
  grep -Fq 'export --role hub --stream --unlock' "$SSH_LOG"
  grep -q '^unlock-keychain .*login.keychain-db' "$SECURITY_LOG"
  [[ "$output" != *'fixture-password'* ]]
  [[ "$output" != *'746f6b656e'* ]]
  run ! grep -Fq 'fixture-password' "$SSH_LOG" "$SECURITY_LOG"
  run ! grep -Fq '746f6b656e' "$SSH_LOG" "$SECURITY_LOG"
}

@test "M9: a failed ssh connection exits non-zero and prints the file fallback" {
  make_fake_ssh
  : > "$SSH_FAIL_FILE"
  printf 'k3dm-cloudflare-api-token\tk3dm\t746f6b656e\n' > "$FIXTURE"
  tty_run fixture-password "$SCRIPT" pull --from old-mac.local --role hub
  [ "$status" -ne 0 ]
  [[ "$output" == *'Fallback: run make machine-secrets-export ROLE=hub on old-mac.local'* ]]
  run ! grep -q '^add-generic-password' "$SECURITY_LOG.stdin" 2>/dev/null
}

@test "M9: a wrong old-Mac password exits non-zero and imports nothing" {
  make_fake_ssh
  printf 'k3dm-cloudflare-api-token\tk3dm\t746f6b656e\n' > "$FIXTURE"
  tty_run wrong-password "$SCRIPT" pull --from old-mac.local --role hub --force
  [ "$status" -ne 0 ]
  [[ "$output" == *'could not unlock the keychain'* ]]
  [[ "$output" == *'Fallback:'* ]]
  run ! grep -q '^add-generic-password' "$SECURITY_LOG.stdin" 2>/dev/null
}

@test "N7: stream export refuses to write records to a terminal" {
  printf 'k3dm-cloudflare-api-token\tk3dm\t746f6b656e\n' > "$FIXTURE"
  tty_run '' "$SCRIPT" export --role hub --stream
  [ "$status" -ne 0 ]
  [[ "$output" == *'refusing to write secret records to a terminal'* ]]
  [[ "$output" != *'746f6b656e'* ]]
}

@test "M8: an item that needs GUI approval is named and the rest still stream" {
  printf 'k3dm-cloudflare-api-token\tk3dm\t746f6b656e\nk3dm-webhook-token\tk3dm\t6869\n' > "$FIXTURE"
  cat > "$TMP/bin/security-wrap" <<'SH'
#!/usr/bin/env bash
if [[ "$1" == find-generic-password && " $* " == *' k3dm-webhook-token '* ]]; then
  printf 'security: SecKeychainSearchCopyNext: User interaction is not allowed.\n' >&2; exit 36
fi
exec "$(dirname "$0")/security-real" "$@"
SH
  mv "$TMP/bin/security" "$TMP/bin/security-real"
  mv "$TMP/bin/security-wrap" "$TMP/bin/security"
  chmod +x "$TMP/bin/security"
  grep -q '^k3dm-webhook-token|' "$ROOT/scripts/etc/machine/secrets.hub.list" || skip 'k3dm-webhook-token is not in the hub manifest'
  run bash -c "printf 'fixture-password\\n' | '$SCRIPT' export --role hub --stream --unlock"
  [ "$status" -eq 0 ]
  [[ "$output" == *'skipped (needs approval on the old Mac) k3dm-webhook-token'* ]]
  [[ "$output" == *$'k3dm-cloudflare-api-token\tk3dm\t746f6b656e'* ]]
}

@test "machine secrets: make targets name the transfer script" {
  run make -n -C "$ROOT" machine-secrets-export ROLE=hub
  [ "$status" -eq 0 ]
  [[ "$output" == *'bin/k3dm-machine-secrets export --role "hub"'* ]]
  run make -n -C "$ROOT" machine-secrets-import FILE=/tmp/example.enc FORCE=1
  [ "$status" -eq 0 ]
  [[ "$output" == *'bin/k3dm-machine-secrets import --in "/tmp/example.enc" --force'* ]]
}

@test "control role export and pull accept only the control secret manifest" {
  grep -Fqx 'gemini-cli-api-key|k3dm|Local find-similar-docs query embedding|operator: see docs/howto/find-prior-art.md' "$ROOT/scripts/etc/machine/secrets.control.list"
  [ "$(grep -vc '^#\|^$' "$ROOT/scripts/etc/machine/secrets.control.list")" -eq 1 ]
  make_fake_ssh
  printf 'gemini-cli-api-key\tk3dm\t746f6b656e\nk3dm-cloudflare-api-token\tk3dm\t68696464656e\n' > "$FIXTURE"
  tty_run fixture-password "$SCRIPT" pull --from old-mac.local --role control --force
  [ "$status" -eq 0 ]
  grep -Fq 'add-generic-password -U -s gemini-cli-api-key -a k3dm -X 746f6b656e' "$SECURITY_LOG.stdin"
  run ! grep -Fq 'k3dm-cloudflare-api-token' "$SECURITY_LOG.stdin"
  grep -Fq '<old-mac.local>' "$SSH_LOG"
  grep -Fq 'export --role control --stream --unlock' "$SSH_LOG"
}

@test "control role stream filters control secrets with a hub positive control" {
  printf 'gemini-cli-api-key\tk3dm\t746f6b656e\nk3dm-cloudflare-api-token\tk3dm\t68696464656e\n' > "$FIXTURE"
  run "$SCRIPT" export --role control --stream
  [ "$status" -eq 0 ]
  [[ "$output" == *$'gemini-cli-api-key\tk3dm\t746f6b656e'* ]]
  [[ "$output" != *'k3dm-cloudflare-api-token'* ]]
  run "$SCRIPT" export --role hub --stream
  [ "$status" -eq 0 ]
  [[ "$output" == *$'k3dm-cloudflare-api-token\tk3dm\t68696464656e'* ]]
}

@test "M8: stream export unlocks from stdin and emits records only on stdout" {
  printf 'k3dm-cloudflare-api-token\tk3dm\t746f6b656e\n' > "$FIXTURE"
  run bash -c "printf 'fixture-password\\n' | '$SCRIPT' export --role hub --stream --unlock"
  [ "$status" -eq 0 ]
  [[ "$output" == *$'k3dm-cloudflare-api-token\tk3dm\t746f6b656e'* ]]
  [[ "$output" == *'exported k3dm-cloudflare-api-token k3dm'* ]]
  run ! grep -F 'fixture-password' "$SECURITY_LOG"
}

@test "N8: failed stream unlock emits no records" {
  printf 'k3dm-cloudflare-api-token\tk3dm\t746f6b656e\n' > "$FIXTURE"
  : > "$UNLOCK_FAIL_FILE"
  run bash -c "printf 'fixture-password\\n' | '$SCRIPT' export --role hub --stream --unlock"
  [ "$status" -ne 0 ]
  [[ "$output" == *'could not unlock the keychain'* ]]
  [[ "$output" != *$'k3dm-cloudflare-api-token\tk3dm\t746f6b656e'* ]]
}

@test "SS-E1: framed stream imports all records only after digest validation" {
  : > "$FIXTURE"
  records=$'svc-one\tacct-one\t74657374\nsvc-two\tacct-two\t6869\n'
  digest="$(printf '%s' "$records" | "$REAL_OPENSSL" dgst -sha256)"; digest="${digest##* }"
  printf '# k3dm-machine-secrets v2\n%s# sha256 %s\n' "$records" "$digest" |
    "$SCRIPT" import --in - --force
  [ "$(grep -c '^add-generic-password' "$SECURITY_LOG.stdin")" -eq 2 ]
  grep -Fq 'add-generic-password -U -s svc-one -a acct-one -X 74657374' "$SECURITY_LOG.stdin"
  grep -Fq 'add-generic-password -U -s svc-two -a acct-two -X 6869' "$SECURITY_LOG.stdin"
}

@test "SS-E1: incomplete, headerless, empty and changed streams write nothing" {
  records=$'svc-one\tacct-one\t74657374\nsvc-two\tacct-two\t6869\n'
  digest="$(printf '%s' "$records" | "$REAL_OPENSSL" dgst -sha256)"; digest="${digest##* }"
  for payload in \
    $'# k3dm-machine-secrets v2\nsvc-one\tacct-one\t7465' \
    "# k3dm-machine-secrets v2
${records%%svc-two*}" \
    "# k3dm-machine-secrets v2
${records%$'\n'}" \
    "# k3dm-machine-secrets v2
$records" \
    "$records# sha256 $digest"; do
    : > "$SECURITY_LOG.stdin"
    run bash -c 'printf "%s" "$1" | "$2" import --in - --force' _ "$payload" "$SCRIPT"
    [ "$status" -ne 0 ]
    [[ "$output" == *'the transfer was not complete; nothing was changed. Run the command again. If it happens again: update k3d-manager on the old Mac'* ]]
    [[ "$output" != *7465* && "$output" != *6869* && "$output" != *"${digest:0:12}"* ]]
    [ ! -s "$SECURITY_LOG.stdin" ]
  done
  : > "$SECURITY_LOG.stdin"
  run "$SCRIPT" import --in - --force </dev/null
  [ "$status" -ne 0 ]
  [[ "$output" == *'no records received'* ]]
  [[ "$output" != *'the transfer was not complete'* ]]
  [ ! -s "$SECURITY_LOG.stdin" ]
  changed="${records/74657374/746f7374}"
  : > "$SECURITY_LOG.stdin"
  run bash -c 'printf "%s" "$1" | "$2" import --in - --force' _ "# k3dm-machine-secrets v2
${changed}# sha256 ${digest}
" "$SCRIPT"
  [ "$status" -ne 0 ]
  [[ "$output" != *746f* && "$output" != *6869* && "$output" != *"${digest:0:12}"* ]]
  [ ! -s "$SECURITY_LOG.stdin" ]
}

@test "SS-E1: stream export frames records and digest; digest failure emits no records" {
  printf 'k3dm-cloudflare-api-token\tk3dm\t74657374\n' > "$FIXTURE"
  run "$SCRIPT" export --role hub --stream
  [ "$status" -eq 0 ]
  [[ "$output" == *$'# k3dm-machine-secrets v2\nk3dm-cloudflare-api-token\tk3dm\t74657374\n# sha256 '* ]]
  body=$'k3dm-cloudflare-api-token\tk3dm\t74657374\n'
  digest="$(printf '%s' "$body" | "$REAL_OPENSSL" dgst -sha256)"; digest="${digest##* }"
  [[ "$output" == *"# sha256 $digest"* ]]
  cat > "$TMP/bin/openssl" <<'SH'
#!/usr/bin/env bash
if [[ "$1" == dgst ]]; then exit 1; fi
exec "$REAL_OPENSSL" "$@"
SH
  chmod +x "$TMP/bin/openssl"
  run "$SCRIPT" export --role hub --stream
  [ "$status" -ne 0 ]
  [[ "$output" == *'could not encrypt'* ]]
  [[ "$output" != *'74657374'* ]]
}

@test "N10: pull rejects invalid host or repo before ssh or terminal access" {
  run "$SCRIPT" pull --from 'bad;host' --role hub
  [ "$status" -eq 2 ]
  [[ "$output" == *'invalid host or repository'* ]]
  run "$SCRIPT" pull --from old-mac --role hub --repo 'bad;path'
  [ "$status" -eq 2 ]
  [[ "$output" == *'invalid host or repository'* ]]
}

@test "M4: setup Make target forwards FROM and check ignores it" {
  run make -n -C "$ROOT" machine-setup ROLE=hub FROM=m4-air.local
  [ "$status" -eq 0 ]
  [[ "$output" == *'bin/k3dm-machine-setup --role "hub" --from "m4-air.local"'* ]]
  run make -n -C "$ROOT" machine-check ROLE=hub FROM=m4-air.local
  [ "$status" -eq 0 ]
  [[ "$output" != *'--from'* ]]
  run make -n -C "$ROOT" machine-setup ROLE=hub FROM=m4-air.local SECRETS=skip
  [ "$status" -eq 0 ]
  [[ "$output" == *'--from "m4-air.local" --secrets "skip"'* ]]
}

@test "machine secrets: export encrypts every matching account without plaintext output" {
  printf 'k3dm-vault-unseal-dr\tsecrets/vault:count\t70617373\nk3dm-vault-unseal-dr\tsecrets/vault:shard1\t6f6e65\nk3dm-cloudflare-api-token\tk3dm\t746f6b656e\n' > "$FIXTURE"
  out="$TMP/export.enc"
  run "$SCRIPT" export --role hub --out "$out"
  [ "$status" -eq 0 ]
  [ "$(stat -c %a "$out" 2>/dev/null || stat -f %Lp "$out")" = 600 ]
  [[ "$output" == *'exported k3dm-vault-unseal-dr secrets/vault:count'* ]]
  [[ "$output" == *'exported k3dm-vault-unseal-dr secrets/vault:shard1'* ]]
  [[ "$output" != *'74617373'* ]]
  run ! grep -F '74617373' "$SECURITY_LOG"
  run "$SCRIPT" export --role hub --out "$out"
  [ "$status" -ne 0 ]
  [[ "$output" == *'refusing to overwrite'* ]]
}

@test "machine secrets: import writes secret command only to security stdin" {
  : > "$FIXTURE"
  encrypted="$TMP/import.enc"
  printf 'svc\tacct\t74657374\n' | encrypt_v2 "$encrypted"
  run "$SCRIPT" import --in "$encrypted"
  [ "$status" -eq 0 ] || { printf 'import status=%s output=%s\n' "$status" "$output"; return 1; }
  [ ! -e "$encrypted" ]
  grep -F 'add-generic-password -U -s svc -a acct -X 74657374' "$SECURITY_LOG.stdin"
  run ! grep -F '74657374' "$SECURITY_LOG"
}

@test "M2: present records skip by default and force writes each record once" {
  printf 'svc\tpresent\t1111\n' > "$FIXTURE"
  encrypted="$TMP/m2.enc"
  printf 'svc\tpresent\t2222\nsvc\tnew\t3333\n' | encrypt_v2 "$encrypted"
  run "$SCRIPT" import --in "$encrypted"
  [ "$status" -eq 0 ] || { printf 'status=%s output=%s\n' "$status" "$output"; return 1; }
  [[ "$output" == *'skipped (present) svc present'* ]]
  [[ "$output" == *'copied svc new'* ]]
  [ "$(grep -c '^add-generic-password' "$SECURITY_LOG.stdin")" -eq 1 ]
  : > "$SECURITY_LOG.stdin"
  encrypted="$TMP/m2-force.enc"
  printf 'svc\tpresent\t2222\n' | encrypt_v2 "$encrypted"
  run "$SCRIPT" import --in "$encrypted" --force
  [ "$status" -eq 0 ]
  [[ "$output" == *'copied svc present'* ]]
  [ "$(grep -c '^add-generic-password' "$SECURITY_LOG.stdin")" -eq 1 ]
}

@test "machine secrets: wrong passphrase does not modify keychain or delete file" {
  encrypted="$TMP/wrong.enc"
  printf 'svc\tacct\t74657374\n' | encrypt_v2 "$encrypted"
  printf 'wrong passphrase\n' > "$TMP/wrong-pass"
  export K3DM_SECRETS_PASSPHRASE_FILE="$TMP/wrong-pass"
  run "$SCRIPT" import --in "$encrypted"
  [ "$status" -ne 0 ]
  [[ "$output" == *'could not decrypt'* ]]
  [ -e "$encrypted" ]
  run ! grep -q 'add-generic-password' "$SECURITY_LOG.stdin"
}

@test "N1: secret and hex are absent from child argv" {
  printf 'k3dm-cloudflare-api-token\tk3dm\t74657374\n' > "$FIXTURE"
  exported="$TMP/n1-export.enc"
  run "$SCRIPT" export --role hub --out "$exported"
  [ "$status" -eq 0 ]
  run ! grep -F '74657374' "$SECURITY_LOG" "$OPENSSL_LOG"
  run ! grep -F 'test passphrase' "$SECURITY_LOG" "$OPENSSL_LOG"
  : > "$FIXTURE"
  encrypted="$TMP/n1.enc"
  printf 'svc\tacct\t74657374\n' | encrypt_v2 "$encrypted"
  run "$SCRIPT" import --in "$encrypted" --force
  [ "$status" -eq 0 ]
  run ! grep -F '74657374' "$SECURITY_LOG" "$OPENSSL_LOG"
  run ! grep -F 'test passphrase' "$SECURITY_LOG" "$OPENSSL_LOG"
  run ! grep -E '[0-9a-f]{64}' "$SECURITY_LOG" "$OPENSSL_LOG"
}

@test "N2: secret and hex are absent from command output and side files" {
  : > "$FIXTURE"
  encrypted="$TMP/n2.enc"
  printf 'svc\tacct\t74657374\n' | encrypt_v2 "$encrypted"
  run "$SCRIPT" import --in "$encrypted" --force
  [ "$status" -eq 0 ]
  [[ "$output" != *'74657374'* && "$output" != *'test'* ]]
  run ! grep -F '74657374' "$SECURITY_LOG"
}

@test "N3: empty and unsafe records never reach security stdin" {
  : > "$FIXTURE"
  encrypted="$TMP/n3.enc"
  printf 'svc\tacct\t\nunsafe name\tacct\t74657374\nsvc\tacct\t\n' | encrypt_v2 "$encrypted"
  run "$SCRIPT" import --in "$encrypted" --force
  [ "$status" -ne 0 ]
  [[ "$output" == *'rejected (bad name)'* ]]
  run ! grep -F 'add-generic-password' "$SECURITY_LOG.stdin"
}

@test "N5: export does not leave plaintext records on disk" {
  printf 'k3dm-cloudflare-api-token\tk3dm\t74657374\n' > "$FIXTURE"
  encrypted="$TMP/n5.enc"
  mkdir -p "$TMP/script-tmp"
  TMPDIR="$TMP/script-tmp" run "$SCRIPT" export --role hub --out "$encrypted"
  [ "$status" -eq 0 ]
  [[ "$output" == *'exported k3dm-cloudflare-api-token k3dm'* ]]
  [[ "$output" != *'74657374'* ]]
  leaks="$(grep -rlF -e 74657374 "$TMP" 2>/dev/null | grep -vxF -e "$FIXTURE" -e "$K3DM_SECRETS_PASSPHRASE_FILE" || true)"
  [ -z "$leaks" ] || { printf "leak: %s\n" "$leaks"; return 1; }
}

@test "machine secrets: manifest, setup hint and migration guide cover the workflow" {
  grep -Fqx 'k3dm-cloudflare-api-token|k3dm|Cloudflare Worker API token|operator: see docs/howto/machine-setup.md' "$ROOT/scripts/etc/machine/secrets.hub.list"
  run ! grep -Fq 'k3dm-cloudflare-api-token|k3dm|Cloudflare Worker API token|bin/k3dm-worker-setup' "$ROOT/scripts/etc/machine/secrets.hub.list"
  grep -Fq 'Moving from another Mac? Rerun with FROM=<old Mac hostname>' "$ROOT/bin/k3dm-machine-setup"
  grep -Fq 'Copy secrets from the old machine' "$ROOT/docs/howto/machine-setup.md"
  grep -Fq 'iCloud does not sync' "$ROOT/docs/howto/machine-setup.md"
  grep -Fq 'SECRETS=skip' "$ROOT/docs/howto/machine-setup.md"
  grep -Fq "this Mac's login Keychain password if that Keychain is locked" "$ROOT/docs/howto/machine-setup.md"
}

@test "machine secrets: export with no listed item fails and writes no file" {
  printf 'svc-other\tacct\t6869\n' > "$FIXTURE"
  project="$TMP/project"
  mkdir -p "$project/bin" "$project/scripts/etc/machine"
  cp "$SCRIPT" "$project/bin/k3dm-machine-secrets"
  printf 'svc-wanted|*|fixture|operator: fixture\n' > "$project/scripts/etc/machine/secrets.hub.list"
  run "$project/bin/k3dm-machine-secrets" export --role hub --out "$TMP/none.enc"
  [ "$status" -ne 0 ]
  [[ "$output" == *'nothing exported'* ]]
  [ ! -e "$TMP/none.enc" ]
}

@test "machine secrets: import of a file with no records fails and keeps the file" {
  printf '' | encrypt_v2 "$TMP/empty.enc"
  run "$SCRIPT" import --in "$TMP/empty.enc"
  [ "$status" -ne 0 ]
  [ -e "$TMP/empty.enc" ]
  [ ! -e "$SECURITY_LOG.stdin" ]
}

@test "M1/M2: v2 export round trips three records and frames their digest" {
  printf 'k3dm-webhook-token\tk3dm\t1111\nk3dm-cloudflare-api-token\tk3dm\t2222\nk3dm-hermes-audit-token\tk3dm\t3333\n' > "$FIXTURE"
  encrypted="$TMP/v2-roundtrip.enc"
  run "$SCRIPT" export --role hub --out "$encrypted"
  [ "$status" -eq 0 ] || { printf 'status=%s output=%s\n' "$status" "$output"; return 1; }
  printf '# openssl: %s\n' "$("$REAL_OPENSSL" version)" >&3
  plaintext="$TMP/plaintext"
  "$REAL_OPENSSL" enc -d -aes-256-cbc -pbkdf2 -iter 200000 -in "$encrypted" -pass "file:$K3DM_SECRETS_PASSPHRASE_FILE" -out "$plaintext"
  IFS= read -r first < "$plaintext"
  [ "$first" = '# k3dm-machine-secrets v2' ]
  digest="$(printf 'k3dm-webhook-token\tk3dm\t1111\nk3dm-cloudflare-api-token\tk3dm\t2222\nk3dm-hermes-audit-token\tk3dm\t3333\n' | "$REAL_OPENSSL" dgst -sha256)"
  digest="${digest##* }"
  grep -Fqx "# sha256 $digest" <(tail -n 1 "$plaintext")
  : > "$FIXTURE"
  run "$SCRIPT" import --in "$encrypted" --force
  [ "$status" -eq 0 ]
  [ "$(grep -c '^add-generic-password' "$SECURITY_LOG.stdin")" -eq 3 ]
  [ ! -e "$encrypted" ]
}

@test "M4: v2 zero-record transfer is refused" {
  printf '' | encrypt_v2 "$TMP/zero.enc"
  run "$SCRIPT" import --in "$TMP/zero.enc"
  [ "$status" -ne 0 ]
  [[ "$output" == *'the transfer file holds no records; it was kept'* ]]
  [ ! -e "$SECURITY_LOG.stdin" ]
}

@test "N1: embedded wrong-key fixture is refused before record parsing" {
  : > "$FIXTURE"
  encrypted="$TMP/wrong-key.enc"
  printf '%s' 'U2FsdGVkX1/Dr7IMjcv7NhmULhHhmETF0kKZNYrpIM+Rhki0MPGkUSj9mZDhfshS' | "$REAL_OPENSSL" base64 -d -A > "$encrypted"
  printf 'wrong passphrase\n' > "$TMP/wrong-pass"
  export K3DM_SECRETS_PASSPHRASE_FILE="$TMP/wrong-pass"
  if ! "$REAL_OPENSSL" enc -d -aes-256-cbc -pbkdf2 -iter 200000 -in "$encrypted" -pass "file:$K3DM_SECRETS_PASSPHRASE_FILE" >/dev/null 2>&1; then return 1; fi
  run "$SCRIPT" import --in "$encrypted"
  [ "$status" -ne 0 ]
  [[ "$output" == *'could not decrypt'* ]]
  [[ "$output" != *'rejected'* ]]
  [ -e "$encrypted" ]
  [ ! -e "$SECURITY_LOG.stdin" ]
}

@test "N3: headerless records are refused before Keychain access" {
  : > "$FIXTURE"
  records=$'svc\tacct\t74657374\n'
  digest="$(printf '%s' "$records" | "$REAL_OPENSSL" dgst -sha256)"; digest="${digest##* }"
  printf '%s# sha256 %s\n' "$records" "$digest" | "$REAL_OPENSSL" enc -aes-256-cbc -pbkdf2 -iter 200000 -salt -pass "file:$K3DM_SECRETS_PASSPHRASE_FILE" -out "$TMP/headerless.enc"
  run "$SCRIPT" import --in "$TMP/headerless.enc"
  [ ! -e "$SECURITY_LOG.stdin" ]
  [ "$status" -ne 0 ]
  [[ "$output" == *'could not decrypt'* ]]
}

@test "N6: valid records and digest with a v1 header are refused" {
  : > "$FIXTURE"
  records=$'svc\tacct\t74657374\n'
  digest="$(printf '%s' "$records" | "$REAL_OPENSSL" dgst -sha256)"; digest="${digest##* }"
  printf '# k3dm-machine-secrets v1\n%s# sha256 %s\n' "$records" "$digest" | "$REAL_OPENSSL" enc -aes-256-cbc -pbkdf2 -iter 200000 -salt -pass "file:$K3DM_SECRETS_PASSPHRASE_FILE" -out "$TMP/v1-header.enc"
  run "$SCRIPT" import --in "$TMP/v1-header.enc"
  [ ! -e "$SECURITY_LOG.stdin" ]
  [ "$status" -ne 0 ]
  [[ "$output" == *'could not decrypt'* ]]
}

@test "N4a: a missing trailer is refused before Keychain access" {
  : > "$FIXTURE"
  records=$'svc\tacct\t74657374\n'
  printf '# k3dm-machine-secrets v2\n%s' "$records" | "$REAL_OPENSSL" enc -aes-256-cbc -pbkdf2 -iter 200000 -salt -pass "file:$K3DM_SECRETS_PASSPHRASE_FILE" -out "$TMP/no-trailer.enc"
  run "$SCRIPT" import --in "$TMP/no-trailer.enc"
  [ ! -e "$SECURITY_LOG.stdin" ]
  [ "$status" -ne 0 ]
  [[ "$output" == *'could not decrypt'* ]]
}

@test "N4a (b): a trailer without the '# sha256 ' prefix is refused before Keychain access" {
  : > "$FIXTURE"
  records=$'svc\tacct\t74657374\n'
  digest="$(printf '%s' "$records" | "$REAL_OPENSSL" dgst -sha256)"
  digest="${digest##* }"
  printf '# k3dm-machine-secrets v2\n%s%s\n' "$records" "$digest" |
    "$REAL_OPENSSL" enc -aes-256-cbc -pbkdf2 -iter 200000 -salt -pass "file:$K3DM_SECRETS_PASSPHRASE_FILE" -out "$TMP/unprefixed-trailer.enc"
  run "$SCRIPT" import --in "$TMP/unprefixed-trailer.enc"
  [ ! -s "$SECURITY_LOG.stdin" ]
  [ "$status" -ne 0 ]
  [[ "$output" == *'could not decrypt'* ]]
  [ -e "$TMP/unprefixed-trailer.enc" ]
}

@test "N4b: a well-formed wrong digest is refused before Keychain access" {
  : > "$FIXTURE"
  records=$'svc\tacct\t74657374\n'
  printf '# k3dm-machine-secrets v2\n%s# sha256 %064d\n' "$records" 0 | "$REAL_OPENSSL" enc -aes-256-cbc -pbkdf2 -iter 200000 -salt -pass "file:$K3DM_SECRETS_PASSPHRASE_FILE" -out "$TMP/wrong-digest.enc"
  run "$SCRIPT" import --in "$TMP/wrong-digest.enc"
  [ ! -e "$SECURITY_LOG.stdin" ]
  [ "$status" -ne 0 ]
  [[ "$output" == *'could not decrypt'* ]]
}

@test "N2: ciphertext tampering fails the digest check after a valid positive control" {
  : > "$FIXTURE"
  tamper_records=$'svc\tacct\t74657374\nsvc\tacct2\t74657374\n'
  printf '%s' "$tamper_records" | encrypt_v2 "$TMP/tamper.enc"
  cp "$TMP/tamper.enc" "$TMP/untampered.enc"
  cp "$TMP/tamper.enc" "$TMP/tamper.original"
  python3 -c 'import sys; p=sys.argv[1]; b=bytearray(open(p,"rb").read()); b[48]^=1; open(p,"wb").write(b)' "$TMP/tamper.enc"
  run ! cmp -s "$TMP/tamper.enc" "$TMP/tamper.original"
  "$REAL_OPENSSL" enc -d -aes-256-cbc -pbkdf2 -iter 200000 -in "$TMP/tamper.enc" -pass "file:$K3DM_SECRETS_PASSPHRASE_FILE" -out "$TMP/tampered-plain"
  IFS= read -r first < "$TMP/tampered-plain"
  [ "$first" = '# k3dm-machine-secrets v2' ]
  trailer="$(tail -n 1 "$TMP/tampered-plain")"
  [[ "$trailer" =~ ^#\ sha256\ [0-9a-f]{64}$ ]]
  expected="$(sed '$d' "$TMP/tampered-plain" | sed '1d' | "$REAL_OPENSSL" dgst -sha256)"; expected="${expected##* }"
  [[ "$trailer" != "# sha256 $expected" ]]
  run "$SCRIPT" import --in "$TMP/tamper.enc"
  [ ! -s "$SECURITY_LOG.stdin" ]
  [ "$status" -ne 0 ]
  [[ "$output" == *'could not decrypt'* ]]
  run "$SCRIPT" import --in "$TMP/untampered.enc" --force
  [ "$status" -eq 0 ]
  [ "$(grep -c '^add-generic-password' "$SECURITY_LOG.stdin")" -eq 2 ]
}

@test "N7: export refuses an unavailable digest and creates no output file" {
  cat > "$TMP/bin/openssl" <<'SH'
#!/usr/bin/env bash
if [[ "$1" == dgst ]]; then exit 1; fi
exec "$REAL_OPENSSL" "$@"
SH
  chmod +x "$TMP/bin/openssl"
  printf 'k3dm-cloudflare-api-token\tk3dm\t74657374\n' > "$FIXTURE"
  run "$SCRIPT" export --role hub --out "$TMP/no-digest.enc"
  [ "$status" -ne 0 ]
  [[ "$output" == *'could not encrypt'* ]]
  [ ! -e "$TMP/no-digest.enc" ]
}
