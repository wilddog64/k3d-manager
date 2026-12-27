#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

setup() {
  export TEST_ROOT="$BATS_TEST_TMPDIR/ldap-import" HOME="$BATS_TEST_TMPDIR/home"
  export STUB_BIN="$TEST_ROOT/bin" CALLS="$TEST_ROOT/calls.log"
  mkdir -p "$STUB_BIN" "$HOME" "$TEST_ROOT"
  : > "$CALLS"
  cat > "$TEST_ROOT/users.csv" <<'CSV'
username,givenName,surname,email,uidNumber,gidNumber,groups
jane,Jane,Doe,jane@example.test,10101,10000,developers
CSV
  cat > "$STUB_BIN/kubectl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$CALLS"
case "$*" in
  'get pod '*) printf 'openldap-0\n' ;;
  'get secret '*) printf 'cGFzcw==\n' ;;
esac
STUB
  chmod +x "$STUB_BIN/kubectl"
  export PATH="$STUB_BIN:$PATH"
}

run_import() {
  run "$PWD/bin/ldap-bulk-import" --import -o "$TEST_ROOT/out.ldif" "$TEST_ROOT/users.csv" "$@"
}

@test "ldap bulk import defaults to identity" {
  unset LDAP_NAMESPACE
  run_import
  [ "$status" -eq 0 ]
  grep -q '^get pod -n identity ' "$CALLS"
  grep -q '^get secret -n identity ' "$CALLS"
}

@test "ldap bulk import reads LDAP_NAMESPACE" {
  export LDAP_NAMESPACE=directory-test
  run_import
  [ "$status" -eq 0 ]
  grep -q '^get pod -n directory-test ' "$CALLS"
}

@test "ldap bulk import -n overrides LDAP_NAMESPACE" {
  export LDAP_NAMESPACE=directory-test
  run_import -n explicit-test
  [ "$status" -eq 0 ]
  grep -q '^get pod -n explicit-test ' "$CALLS"
}
