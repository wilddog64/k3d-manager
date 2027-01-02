#!/usr/bin/env bats

bats_require_minimum_version 1.5.0
load codex_dispatch_helpers
eval "$(declare -f setup | sed '1s/setup/setup_helper/')"

setup() {
  setup_helper
  unset K3DM_DISPATCH_PRIOR_ART
  export STUB_ARGV="$BATS_TEST_TMPDIR/codex.argv" STUB_ENV="$BATS_TEST_TMPDIR/codex.env"
  export PA_ARGV="$BATS_TEST_TMPDIR/prior.argv" PA_OUT='{"state":"ok","results":[]}' PA_RC=0
  export K3DM_DISPATCH_PRIOR_ART_BIN="$BATS_TEST_TMPDIR/prior-art-stub"
  cat >"$K3DM_DISPATCH_PRIOR_ART_BIN" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$@" >"$PA_ARGV"
[[ -z "${PA_HOOK:-}" ]] || sh -c "$PA_HOOK"
[[ -z "${PA_PID:-}" ]] || printf '%s\n' "$$" >"$PA_PID"
[[ -z "${PA_SLEEP:-}" ]] || sleep "$PA_SLEEP"
printf '%s' "$PA_OUT"
exit "${PA_RC:-0}"
STUB
  chmod +x "$K3DM_DISPATCH_PRIOR_ART_BIN"
  [ "${K3DM_WORKTREE_ROOT#"$BATS_TEST_TMPDIR"/}" != "$K3DM_WORKTREE_ROOT" ]
  [ -f "$FIXTURE/docs/plans/v9.9.9-demo.md" ]
  [ -x "$K3DM_DISPATCH_PRIOR_ART_BIN" ]
}

dispatch() { approve_start "$@" || return 1; (cd "$FIXTURE" && "$BATS_TEST_DIRNAME/../../../bin/k3dm-codex-dispatch" "$@"); }
refresh_spec() { git -C "$FIXTURE" add docs/plans/v9.9.9-demo.md; git -C "$FIXTURE" commit -m 'update test spec' >/dev/null; git -C "$FIXTURE" push >/dev/null 2>&1; }

event() { jq -c "select(.event==\"prior_art\" and .slug==\"$1\")" "$K3DM_WORKTREE_ROOT/ledger.jsonl" | tail -1; }
await_worker() { for _ in {1..50}; do [ -f "$STUB_ARGV" ] && return 0; sleep 0.1; done; [ -f "$STUB_ARGV" ]; }

@test "prior art: ok results are recorded and given to the worker as advice" {
  cat >"$FIXTURE/docs/plans/v9.9.9-demo.md" <<'EOF'
# Demo

**Intent approved:** operator, 2026-12-06

## Problem
fixture problem text

## Files

| File |
|---|
| `a.txt` |
EOF
  refresh_spec
  export PA_OUT='{"state":"ok","results":[{"path":"docs/plans/v9.9.9-demo.md","score":0.9},{"path":"docs/bugs/one.md","score":0.8,"title":"One"},{"path":"docs/bugs/two.md","score":0.7,"corpus_indexed_at":"2026-12-06T21:00:00Z"}],"corpus_indexed_at":"2026-12-06T20:00:00Z"}'
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug t1 >/dev/null
  await_worker
  event t1 | jq -e '.state=="ok" and .reason==null and (.candidates|length)==2 and .corpus_indexed_at=="2026-12-06T21:00:00Z" and .k==6' >/dev/null
  grep -q 'Prior art (advisory' "$K3DM_WORKTREE_ROOT/v9.9.9/t1.run/prompt.md"
  grep -q 'docs/bugs/one.md' "$K3DM_WORKTREE_ROOT/v9.9.9/t1.run/prompt.md"
  run ! grep -q 'fixture problem text\|"query"' "$K3DM_WORKTREE_ROOT/ledger.jsonl"
}

@test "prior art: unavailable results continue and no credential explains itself" {
  export PA_OUT='{"state":"unavailable","reason":"no_credential"}' PA_RC=1
  run --separate-stderr dispatch start --spec docs/plans/v9.9.9-demo.md --slug t2
  sleep 1
  [ "$status" -eq 0 ] && [ -f "$STUB_ARGV" ]
  event t2 | jq -e '.state=="unavailable" and .reason=="no_credential" and .candidates==[]' >/dev/null
  [[ "$stderr" == *'tmux started over ssh?'* ]]
  run ! grep -q 'Prior art' "$K3DM_WORKTREE_ROOT/v9.9.9/t2.run/prompt.md"
}

@test "prior art: malformed output and missing client become internal" {
  export PA_OUT='not json'
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug t3a >/dev/null
  event t3a | jq -e '.state=="unavailable" and .reason=="internal"' >/dev/null
  export K3DM_DISPATCH_PRIOR_ART_BIN="$BATS_TEST_TMPDIR/missing"
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug t3b >/dev/null
  event t3b | jq -e '.state=="unavailable" and .reason=="internal"' >/dev/null
  export K3DM_DISPATCH_PRIOR_ART_TIMEOUT=abc
  run --separate-stderr dispatch start --spec docs/plans/v9.9.9-demo.md --slug t3c
  [ "$status" -eq 0 ]
  event t3c | jq -e '.state=="unavailable" and .reason=="internal"' >/dev/null
  [[ "$stderr" != *Traceback* ]]
  [ -f "$STUB_ARGV" ]
}

@test "prior art: timeout still starts worker" {
  export PA_SLEEP=30 PA_PID="$BATS_TEST_TMPDIR/prior.pid" K3DM_DISPATCH_PRIOR_ART_TIMEOUT=2
  start=$SECONDS
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug t4 >/dev/null
  [ $((SECONDS-start)) -lt 15 ]
  event t4 | jq -e '.state=="unavailable" and .reason=="timeout"' >/dev/null
  for _ in {1..50}; do [ -f "$STUB_ARGV" ] && break; sleep 0.1; done
  [ -f "$STUB_ARGV" ]
  sleep 2
  run ! kill -0 "$(cat "$PA_PID")"
}

@test "prior art: review and verify roles skip client" {
  for role in review verify; do
    dispatch start --spec docs/plans/v9.9.9-demo.md --slug "t5-$role" --role "$role" --parent parent >/dev/null
    event "t5-$role" | jq -e --arg r "role_$role" '.state=="skipped" and .reason==$r and .duration_ms==0' >/dev/null
  done
  [ ! -e "$PA_ARGV" ]
}

@test "prior art: query uses problem text then title fallback" {
  cat >"$FIXTURE/docs/plans/v9.9.9-demo.md" <<'EOF'
# Demo title
**Intent approved:** operator, 2026-12-06
## Problem
first paragraph

second paragraph
## Files

| File |
|---|
| `a.txt` |
EOF
  refresh_spec
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug t6 >/dev/null
  [ "$(tail -1 "$PA_ARGV")" = 'first paragraph second paragraph' ]
  run ! grep -q 'first paragraph' "$K3DM_WORKTREE_ROOT/ledger.jsonl"
}

@test "prior art: empty results are ok without prompt block" {
  export PA_OUT='{"state":"ok","results":[]}'
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug t7 >/dev/null
  event t7 | jq -e '.state=="ok" and .candidates==[]' >/dev/null
  run ! grep -q 'Prior art' "$K3DM_WORKTREE_ROOT/v9.9.9/t7.run/prompt.md"
}

@test "prior art: off switch is silent" {
  export K3DM_DISPATCH_PRIOR_ART=0
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug t8 >/dev/null
  [ "$(jq -r 'select(.slug=="t8")|.event' "$K3DM_WORKTREE_ROOT/ledger.jsonl" | head -1)" = start ]
  [ -z "$(event t8)" ]
  [ ! -e "$PA_ARGV" ]
}

@test "prior art: candidates are bounded and prompt text stays literal" {
  export PWN="$BATS_TEST_TMPDIR/pwned"
  payload='$(touch "$PWN") `touch "$PWN.bt"`'
  export PA_OUT="$(jq -cn --arg title "$payload" '{state:"ok",results:[{path:"docs/one.md",score:0.8,title:$title,url:"https://x",token:"t"},{path:"docs/bool.md",score:true},{path:"docs/bad\u0007.md",score:0.99},{path:"docs/two.md",score:0.7},{path:"docs/three.md",score:0.6},{path:"docs/four.md",score:0.5},{path:"docs/five.md",score:0.4},{path:"docs/six.md",score:0.3},{path:"docs/seven.md",score:0.2}]}')"
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug t9 >/dev/null
  event t9 | jq -e '(.candidates|length)==5 and (.candidates|map(.path)==["docs/one.md","docs/two.md","docs/three.md","docs/four.md","docs/five.md"]) and all(.candidates[]; .path!="docs/bool.md" and .path!="docs/bad\u0007.md") and ((([.candidates[]|keys[]]|unique)-["path","score","title"])==[])' >/dev/null
  grep -Fq -- "$payload" "$K3DM_WORKTREE_ROOT/v9.9.9/t9.run/prompt.md"
  [ ! -e "$PWN" ]
  [ ! -e "$PWN.bt" ]
}

@test "prior art: ledger and prompt failures do not block dispatch" {
  export PA_OUT='{"state":"ok","results":[{"path":"docs/one.md","score":0.8}]}'
  if [ "$(id -u)" -ne 0 ]; then
    export PA_HOOK="chmod 0444 '$K3DM_WORKTREE_ROOT/v9.9.9/t10-prompt.run/prompt.md'"
    run --separate-stderr dispatch start --spec docs/plans/v9.9.9-demo.md --slug t10-prompt
    [ "$status" -eq 0 ]
    [[ "$stderr" == *'prior-art block not added'* ]]
    await_worker
    [ "$(event t10-prompt | jq -r '.state')" = ok ]
    run ! grep -q 'Prior art' "$K3DM_WORKTREE_ROOT/v9.9.9/t10-prompt.run/prompt.md"
    unset PA_HOOK
  fi
  export PA_HOOK="rm -f '$K3DM_WORKTREE_ROOT/ledger.jsonl'; mkdir '$K3DM_WORKTREE_ROOT/ledger.jsonl'"
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug t10-ledger >/dev/null
  [ -f "$STUB_ARGV" ] && [ -d "$K3DM_WORKTREE_ROOT/ledger.jsonl" ]
}

