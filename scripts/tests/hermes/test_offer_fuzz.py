"""Fixed-seed random histories through the real _poll_cycle; the oracle states every guarantee of the repair offers. FUZZ_SEEDS=2000 for a long run."""
import contextlib
import io
import json
import os
import random
import re
from collections import Counter, defaultdict
from datetime import timedelta

import pytest
from offer_world import (CI_FAILED, CI_RUN_7, CI_RUN_8, DRIFT_A, DRIFT_B, ESO_BAD, GIB, SEALED, SENSORS, UNSEALED,
                         World, hermes, repairs)

DRIFT_N = {"drifted": [{"namespace": "x", "pod": "p", "pod_ip": "10.0.0.3", "node_ip": "10.0.0.9",
                        "owner_kind": "ReplicaSet"}]}
MENU = {
    "hostnet_drift": [("healthy", {"drifted": []}), ("degraded", DRIFT_A), ("degraded", DRIFT_B), ("unknown", {}),
                      ("degraded", DRIFT_N)],
    "ci": [("healthy", {}), ("degraded", CI_RUN_7), ("degraded", CI_RUN_8), ("degraded", CI_FAILED),
           ("healthy", {"pending": 1}), ("unknown", {})],
    "kine": [("healthy", {}), ("degraded", {"compaction_failed": True}),
             ("degraded", {"state_db_bytes": 9 * GIB, "slow_sql_count": 0, "compaction_recent": True,
                           "compaction_failed": False, "stale_acg_registration": True}), ("unknown", {})],
    "reachability": [("healthy", {}), ("degraded", {"verdict": "single-service",
                                                    "failed_hosts": ["prometheus.3ai-talk.org"]}),
                     ("degraded", {"verdict": "edge-down", "failed_hosts": ["a.example.test"]}), ("unknown", {})],
    "values_branch": [("healthy", {}), ("degraded", {"expected": "deploy/hub",
                                                     "stale": [{"app": "sample-app", "revision": "main"}]}),
                      ("degraded", {"expected": "deploy/hub", "stale": [{"app": "other", "revision": "main"}]}),
                      ("unknown", {})],
    "superseded_jobs": [("healthy", {}), ("degraded", {"context": "ctx", "jobs": [{"namespace": "monitoring",
                                                                                   "name": "job-1"}]}),
                        ("degraded", {"context": "ctx", "jobs": [{"namespace": "monitoring", "name": "job-2"}]}),
                        ("unknown", {})],
    "eso": [("healthy", {}), ("degraded", {}), ("unknown", {})],
    "vault_seal": [("healthy", UNSEALED), ("degraded", SEALED), ("unknown", {})],
    "data_layer": [("healthy", {}), ("degraded", {}), ("unknown", {})],
}
WEIGHTS = {"hostnet_drift": 4, "ci": 4, "kine": 3, "reachability": 2, "values_branch": 2, "superseded_jobs": 2,
           "eso": 2, "vault_seal": 1, "data_layer": 1}
PROFILE = os.environ.get("FUZZ_PROFILE", "full")
SEEDS = int(os.environ.get("FUZZ_SEEDS", "100"))
STEPS = int(os.environ.get("FUZZ_STEPS", "60"))
FIRST = int(os.environ.get("FUZZ_FIRST", "0"))
DIRECT_SEEDS = int(os.environ.get("FUZZ_DIRECT_SEEDS", "60"))


class Model:
    def __init__(self, world, state_ref, guard, rng):
        self.w, self.ref, self.guard, self.rng = world, state_ref, guard, rng
        self.v = []          # violations: (rule, step, detail)
        self.log = []        # history lines
        self.cards = {}      # nonce -> info
        self.step = 0
        self.runs = []       # dict(time, key, argv, auto, step)
        self.cleared_at = defaultdict(lambda: -1)   # key -> last step fault sensors all healthy
        self.resolved_at = -1
        self.cleared_free = defaultdict(lambda: -1)   # ruling 9: clean healthy reading with no incident open
        self.told = {}
        self.poll_failed = False
        self.snap = None

    # ---- helpers
    def records(self):
        return [self.w.record(name) for name in SENSORS]

    def ident(self, key, recs=None):
        return repairs._records_digest(recs or self.records(), repairs.REPAIRS[key]["reads"])

    def statuses(self, key, which="reads"):
        recs = self.records()
        names = repairs.REPAIRS[key]["reads"] if which == "reads" else getattr(repairs, "FAULT_SENSORS", {k: v["reads"] for k, v in repairs.REPAIRS.items()})[key]
        return {n: next(r for r in recs if r["sensor"] == n) for n in names}

    def fault_clear(self, key):
        return all(r["status"] == "healthy" and not r["data"].get("pending")
                   for r in self.statuses(key, "fault").values())

    def any_unknown(self, key):
        return any(r["status"] == "unknown" for r in self.statuses(key).values())

    def bad(self, rule, detail):
        self.v.append((rule, self.step, detail))
        self.log.append(f"   !! {rule}: {detail}")

    # ---- post hook
    def on_post(self, kind, text, blocks, ok):
        state = self.ref[0]
        pend = state.get("pending_repairs", {})
        active = state.get("incident_active")
        self.log.append(f"   post[{kind}{'' if ok else ' FAILED'}] {text[:230]!r}")
        if not ok:
            self.poll_failed = True
        recs = {r["sensor"]: r for r in self.records()}
        if "Nothing to approve" in text and pend:
            self.bad("SAYS_NOTHING_TO_APPROVE_WITH_OFFERS", f"{list(pend)} :: {text[:160]}")
        if "incident resolved" in text and active:
            self.bad("SAYS_RESOLVED_WHILE_ACTIVE", text[:160])
        if "Hermes incident open (" in text and not active:
            self.bad("SAYS_OPEN_WHILE_NOT_ACTIVE", text[:160])
        m = re.search(r"Cleared: ([^.]*)\.", text)
        if m and m.group(1) != "none":
            for name in m.group(1).split(", "):
                r = recs.get(name)
                if not r or r["status"] != "healthy" or r["data"].get("pending"):
                    self.bad("SAYS_CLEARED_BUT_NOT", f"{name} is {r and r['status']} :: {text[:200]}")
        if "fault still holds" in text:
            aid = re.search(r"(r\d+-[0-9a-f]{8})", text).group(1)
            key = aid.split("-")[0]
            ran = [r for r in self.runs if r["action_id"] == aid and not r["auto"]]
            if not ran:
                self.bad("UNFIXED_NOTE_WITHOUT_RUN", aid)
            else:
                if self.w.now - ran[-1]["time"] < timedelta(minutes=15) and ran[-1]["step"] >= 0:
                    self.bad("UNFIXED_NOTE_EARLY", aid)
                if self.cleared_at[key] > ran[-1]["step"]:
                    self.bad("UNFIXED_NOTE_AFTER_FAULT_CLEARED_AND_RETURNED", aid)
                if ok:
                    if self.told.get(aid) == ran[-1]["step"]:
                        self.bad("UNFIXED_NOTE_TWICE", aid)
                    self.told[aid] = ran[-1]["step"]
            if not repairs.REPAIRS[key]["precondition"](self.records(), state.get("correlation_history", []), state):
                self.bad("UNFIXED_NOTE_WHILE_FAULT_NOT_HOLDING", aid)
        if kind == "interactive":
            for aid, nonce in self.w.buttons({"blocks": blocks}).items():
                offer = pend.get(aid)
                key = aid.split("-")[0]
                if not offer or offer.get("nonce") != nonce:
                    self.bad("CARD_FOR_NON_CURRENT_OFFER", f"{aid}|{nonce}")
                    continue
                if not offer.get("confirmed", True):
                    self.bad("CARD_FOR_UNCONFIRMED", aid)
                if key in ("r1", "r4") and not active and not offer.get("replacement"):
                    self.bad("R1_R4_CARD_OUTSIDE_INCIDENT", aid)
                if nonce in self.cards and self.cards[nonce]["ok"] and not self.crashed_recently:
                    self.bad("DUPLICATE_CARD_SAME_NONCE", f"{aid}|{nonce}")
                if ok or nonce not in self.cards:
                    self.cards[nonce] = {"action_id": aid, "key": key, "step": self.step, "time": self.w.now,
                                         "ident": self.ident(key), "rev": dict(self.w.stale_revision),
                                         "command": offer["command"], "ok": ok, "last_same": self.w.now,
                                         "in_state": True, "text": text}
        if kind == "summary" and "repair offered" in text and "Approve with:" in text:
            aid = re.search(r"approve (r\d+-[0-9a-f]{8})", text).group(1)
            offer = pend.get(aid)
            key = aid.split("-")[0]
            if not offer or not offer.get("confirmed", True):
                self.bad("TEXT_CARD_FOR_NON_CURRENT_OR_UNCONFIRMED", aid)
            else:
                nonce = "T" + offer["nonce"]
                if nonce in self.cards and self.cards[nonce]["ok"] and not self.crashed_recently:
                    self.bad("DUPLICATE_TEXT_CARD_SAME_NONCE", aid)
                if ok or nonce not in self.cards:
                    self.cards[nonce] = {"action_id": aid, "key": key, "step": self.step, "time": self.w.now,
                                         "ident": self.ident(key), "rev": dict(self.w.stale_revision),
                                         "command": offer["command"], "ok": ok, "last_same": self.w.now,
                                         "in_state": True, "text": text, "textcard": True}
        m = re.search(r"Open repair offers \((each has its own card)?[^)]*\): ([^\n]*)\.", text)
        if m:
            ids = re.findall(r"(r\d+-[0-9a-f]{8})", m.group(2))
            want = sorted(a for a, o in pend.items() if o.get("confirmed", True))
            if sorted(ids) != want:
                self.bad("OPEN_OFFER_LIST_WRONG", f"{ids} vs {want}")
            if m.group(1):
                for aid in ids:
                    c = self.cards.get(pend[aid]["nonce"])
                    if not c or not c["ok"]:
                        self.bad("CLAIMS_CARD_NOT_DELIVERED", aid)

    crashed_recently = False


def run_history(seed, tmp_path, monkeypatch, steps=STEPS, profile=PROFILE):
    rng = random.Random(seed)
    guard = rng.random() < 0.3 and profile != "noguard"
    if guard:
        monkeypatch.setenv("K3DM_HERMES_AUTO_KINE_GUARD", "1")
    else:
        monkeypatch.delenv("K3DM_HERMES_AUTO_KINE_GUARD", raising=False)
    world = World(monkeypatch, tmp_path)
    ref = [{}]
    model = Model(world, ref, guard, rng)
    orig_post = world.post

    def post(kind, text, blocks):
        ok = orig_post(kind, text, blocks)
        model.on_post(kind, text, blocks, ok)
        return ok
    world.post = post
    monkeypatch.setattr(hermes, "post_interactive", lambda _r, text, blocks: world.post("interactive", text, blocks))
    monkeypatch.setattr(hermes, "post_summary", lambda _r, text: world.post("summary", text, None))
    monkeypatch.setenv("K3DM_HERMES_STATE", str(world.path))
    if profile == "nodrain":
        monkeypatch.delenv("K3DM_HERMES_APPROVAL_DRAIN_URL")
    crashp = 0.12 if profile == "crash" else 0
    boom = [False]

    def late(*_a, **_k):
        if boom[0]:
            raise RuntimeError("simulated late crash")
    monkeypatch.setattr(hermes, "_publish_status", late)
    saves, target, run_boom = [0], [None], [False]
    real_save = hermes._save_state
    real_runner = hermes._repair_runner

    def counting_save(path, value):
        saves[0] += 1
        if target[0] == saves[0]:
            raise RuntimeError("simulated crash at save point")
        return real_save(path, value)

    direct, resolves, over = [], [], []
    model.direct, model.resolves, model.over = direct, resolves, over

    def crashing_runner(argv, env, cwd):
        disk = json.loads(world.path.read_text()) if world.path.exists() else {}
        direct.append({"step": model.step, "argv": list(argv), "running": disk.get("running"), "ids": disk.get("attempted_actions"),
                       "cleared": dict(model.cleared_at), "free": dict(model.cleared_free), "interrupted": False})
        out = real_runner(argv, env, cwd)
        if run_boom[0]:
            raise RuntimeError("simulated crash between start and result")
        return out
    real_start = repairs._start

    def watched_start(state, key, action_id, save, automatic=False):
        pending = bool(state.get("running"))
        started = real_start(state, key, action_id, save, automatic)
        if started and pending:
            over.append((model.step, key))
        return started

    def mark_interrupted():
        left = (json.loads(world.path.read_text()) if world.path.exists() else {}).get("running") or {}
        for entry in direct:
            if entry["step"] == model.step and left and left.get("action_id") in json.dumps(entry["running"]):
                entry["interrupted"] = True
    model.mark_interrupted = mark_interrupted
    if profile == "savecrash":
        monkeypatch.setattr(hermes, "_save_state", counting_save)
        monkeypatch.setattr(hermes, "_repair_runner", crashing_runner)
        monkeypatch.setattr(repairs, "_start", watched_start)
    cli_consumed = set()
    if profile == "kine":
        world.set("kine", "degraded", "x", {"compaction_failed": True})
    failp = rng.choice([0, 0, 0.1, 0.3]) if profile != "nofail" else 0
    state = {}
    imp = os.environ.get("FUZZ_IMPORT")
    if imp:
        from datetime import datetime
        data = json.load(open(f"{imp}/{seed}.json"))
        world.path.write_text(json.dumps(data["state"]))
        world.readings = {k: tuple(v) for k, v in data["readings"].items()}
        world.now = datetime.fromisoformat(data["now"])
        world.stale_revision["HEAD"] = "rev-c"
        if data["guard"]:
            monkeypatch.setenv("K3DM_HERMES_AUTO_KINE_GUARD", "1")
        else:
            monkeypatch.delenv("K3DM_HERMES_AUTO_KINE_GUARD", raising=False)
        model.guard = guard = data["guard"]
        held = data["state"].get("repairs_attempted_this_incident", [])
        for entry in data["state"].get("repair_audit", []):
            if entry["key"] in held:
                model.runs.append({"time": world.now, "key": entry["key"], "argv": repairs.shlex.split(entry["command"]),
                                   "auto": bool(entry.get("automatic")), "step": -1, "action_id": entry["action_id"]})
        for aid, nonce in data["cards"]:
            model.cards[nonce] = {"action_id": aid, "key": aid.split("-")[0], "step": -1, "time": world.now,
                                  "ident": "", "rev": {"HEAD": "old", "refs/remotes/origin/deploy/hub": ""},
                                  "command": "", "ok": True, "last_same": world.now, "in_state": False,
                                  "text": "", "dead": "card from before the upgrade", "cleared_seen": True,
                                  "unknown_seen": True}
    for step in range(steps):
        model.step = step
        # --- mutate the world
        for _ in range(rng.choice([0, 1, 1, 1, 2, 3])):
            name = rng.choices(list(WEIGHTS), weights=list(WEIGHTS.values()))[0]
            status, data = rng.choice(MENU[name])
            evidence = ESO_BAD if name == "eso" and status == "degraded" else "x"
            world.set(name, status, evidence, data)
        if rng.random() < 0.04:
            world.stale_revision["HEAD"] = rng.choice(["rev-c", "rev-d"] if os.environ.get("FUZZ_IMPORT") else ["rev-a", "rev-b"])
        if rng.random() < 0.04:
            world.stale_revision["refs/remotes/origin/deploy/hub"] = rng.choice(["deploy-a", "deploy-b"])
        world.run_rc = rng.choice([0, 0, 0, 1])
        minutes = rng.choice([5, 5, 5, 5, 5, 5, 10, 20, 29, 31, 45]) if profile != "kine" else rng.choice([20, 25, 29, 29, 29])
        if profile == "kine" and world.readings["kine"][0] != "degraded" and rng.random() < 0.7:
            world.set("kine", "degraded", "x", {"compaction_failed": True})
        world.fail_next = [rng.random() >= failp for _ in range(12)] if failp else []
        # --- presses
        pressed = {}
        cards = list(model.cards.items())
        if cards and rng.random() < 0.45:
            for nonce, card in rng.sample(cards, k=min(len(cards), rng.choice([1, 1, 2]))) + cards[-1:]:
                if card["action_id"] not in pressed and card["ok"] and not card.get("textcard"):
                    pressed[card["action_id"]] = nonce
        if state.get("pending_repairs") and rng.random() < 0.05:
            aid = rng.choice(list(state["pending_repairs"]))
            pressed.setdefault(aid, "%016x" % rng.getrandbits(64))
        for aid, nonce in pressed.items():
            world.press(aid, nonce)
        swap = None
        if pressed and rng.random() < 0.15:
            name = rng.choices(list(WEIGHTS), weights=list(WEIGHTS.values()))[0]
            status, data = rng.choice(MENU[name])
            swap = (name, status, ESO_BAD if name == "eso" and status == "degraded" else "x", data)
        # --- the poll: state comes from disk as in the real one-shot process
        if world.path.exists():
            state = json.loads(world.path.read_text())
        ref[0] = state
        model.poll_failed = False
        before_runs = len(world.runs)
        was_active = state.get("incident_active", False)
        world.now += timedelta(minutes=minutes)
        model.log.append(f"[{step}] t={world.now.strftime('%d %H:%M')} +{minutes}m rev={world.stale_revision['HEAD']}/"
                         f"{world.stale_revision['refs/remotes/origin/deploy/hub']} rc={world.run_rc} "
                         f"readings={ {k: (v[0], json.dumps(v[2])[:70]) for k, v in world.readings.items() if v[0] != 'healthy' or v[2].get('pending')} } "
                         f"press={pressed} swap={swap and swap[:2]}")
        # oracle bookkeeping before the poll (what this poll will see)
        for key in repairs.REPAIRS:
            if model.fault_clear(key) and not model.any_unknown(key):
                model.cleared_at[key] = step
        for nonce, card in model.cards.items():
            key = card["key"]
            if model.any_unknown(key):
                card["unknown_seen"] = True
            if model.fault_clear(key):
                card["cleared_seen"] = True
                if not model.any_unknown(key):
                    card.setdefault("dead", "fault seen cleared at step %d" % step)
            if model.ident(key) == card["ident"]:
                if world.now - card["last_same"] > timedelta(minutes=30):
                    card.setdefault("dead", "more than 30 minutes without a matching reading (step %d)" % step)
                card["last_same"] = world.now
            elif not model.any_unknown(key):
                card.setdefault("soft", "a different reading seen at step %d" % step)
            if world.stale_revision["HEAD"] != card["rev"]["HEAD"]:
                card.setdefault("dead", "revision changed at step %d" % step)
            if key == "r9" and world.stale_revision["refs/remotes/origin/deploy/hub"] != card["rev"]["refs/remotes/origin/deploy/hub"]:
                card.setdefault("dead", "deploy ref moved at step %d" % step)
        world.before_cycle = {}
        if swap:
            world.before_cycle[2] = lambda: world.set(*swap)
        world.outcomes = []
        world.cycle_calls = 0
        boom[0] = rng.random() < crashp
        saves[0], target[0] = 0, (rng.randint(1, 7) if profile == "savecrash" and rng.random() < 0.3 else None)
        run_boom[0] = profile == "savecrash" and rng.random() < 0.15
        crashed = False
        try:
            with contextlib.redirect_stdout(io.StringIO()):
                hermes._poll_cycle(state, world.path, now=1000.0, status_runner=None)
        except RuntimeError:
            crashed = True
            model.crashed_recently = True
            model.poll_failed = True
            model.log.append("   ** poll crashed before its final save")
            state = json.loads(world.path.read_text()) if world.path.exists() else {}
        model.mark_interrupted()
        # --- after the poll
        for key in repairs.REPAIRS:
            if model.cleared_at[key] == step and not state.get("incident_active"):
                model.cleared_free[key] = step
        if was_active and not state.get("incident_active"):
            model.resolved_at = step; resolves.append(step)
        new_runs = world.runs[before_runs:]
        outcomes = {o["action_id"]: o["outcome"] for o in world.outcomes}
        model.log.append(f"   outcomes={outcomes} runs={new_runs} pending="
                         f"{ {a: (o['nonce'][:4], 'C' if o.get('confirmed', True) else 'U', 'card' if o.get('carded') == o['nonce'] else 'text' if o.get('texted') == o['nonce'] else '-') for a, o in state.get('pending_repairs', {}).items()} } "
                         f"attempted={state.get('repairs_attempted_this_incident')} ids={state.get('attempted_actions')} "
                         f"auto={state.get('automatic_attempts')} active={state.get('incident_active')}")
        for aid, outcome in outcomes.items():
            kept = state.get("pending_repairs", {}).get(aid)
            if (outcome or "").startswith("refused") and kept and pressed.get(aid) == kept.get("nonce") and not crashed:
                model.bad("REFUSED_PRESS_KEPT_NONCE", aid)
        press_runs = [a for a, o in outcomes.items() if o in ("executed", "failed") or (o or "").startswith("skipped: token")]
        n_auto = len(new_runs) - len(press_runs)
        if n_auto not in (0, 1) or (n_auto and not guard):
            model.bad("UNEXPLAINED_RUN", f"{new_runs} vs {outcomes}")
        idx = 0
        if n_auto:
            argv = new_runs[0]
            idx = 1
            prior = [r for r in model.runs if r["argv"] == argv]
            free = (model.cleared_at["r5"] if prior[-1]["step"] < 0 else model.cleared_free["r5"]) > prior[-1]["step"] if prior else False
            if prior and not free and not (prior[-1]["step"] < model.resolved_at <= step):
                model.bad("GUARD_RAN_TWICE_WITHOUT_RESOLVE", f"prior step {prior[-1]['step']} auto={prior[-1]['auto']}")
            model.runs.append({"time": world.now, "key": "r5", "argv": argv, "auto": True, "step": step,
                               "action_id": getattr(repairs, "_action_id", lambda k, a: f"{k}-" + __import__("hashlib").sha1((k + repairs.shlex.join(a)).encode()).hexdigest()[:8])("r5", argv)})
        for aid in press_runs:
            argv = new_runs[idx]
            idx += 1
            key = aid.split("-")[0]
            nonce = pressed.get(aid)
            card = model.cards.get(nonce)
            if not card or not card["ok"]:
                model.bad("RUN_FROM_FOREIGN_OR_UNDELIVERED_NONCE", f"{aid}|{nonce}")
            else:
                if card.get("dead"):
                    model.bad("DEAD_BUTTON_RAN" + ("_after_crash" if model.crashed_recently else ""), f"{aid}|{nonce[:4]} carded step {card['step']}: {card['dead']}")
                elif card.get("soft"):
                    model.bad("SOFT_button_ran_after_other_reading", f"{aid}|{nonce[:4]} carded step {card['step']}: {card['soft']}")
                if model.ident(key) != card["ident"]:
                    model.bad("RAN_ON_READINGS_NOT_SHOWN", f"{aid}")
                if " ".join(argv) != card["command"] and repairs.shlex.join(argv) != card["command"]:
                    model.bad("RAN_OTHER_COMMAND", f"{argv} vs {card['command']}")
                if key in repairs.HIGH_IMPACT and world.now - card["time"] >= timedelta(hours=12):
                    model.bad("HIGH_IMPACT_RAN_AFTER_12H", aid)
            if not repairs.REPAIRS[key]["precondition"](model.records(), state.get("correlation_history", []), state):
                model.bad("RAN_WHILE_PRECONDITION_FALSE", aid)
            prior = [r for r in model.runs if r["argv"] == argv]
            if prior and model.cleared_at[key] <= prior[-1]["step"]:
                if not (prior[-1]["auto"] and prior[-1]["step"] < model.resolved_at):
                    model.bad("REPAIR_RAN_TWICE_FOR_ONE_FAULT", f"{aid} prior step {prior[-1]['step']} auto={prior[-1]['auto']} last clear {model.cleared_at[key]}")
            model.runs.append({"time": world.now, "key": key, "argv": argv, "auto": False, "step": step, "action_id": aid})
        # cards that left the state
        pend = state.get("pending_repairs", {})
        for nonce, card in model.cards.items():
            if not card["in_state"] or not card["ok"]:
                continue
            cur = pend.get(card["action_id"])
            if cur and cur.get("nonce") == nonce.lstrip("T"):
                continue
            card["in_state"] = False
            out = outcomes.get(card["action_id"]) if pressed.get(card["action_id"]) == nonce else None
            consumed = bool(out) and not out.startswith("dropped")
            if n_auto and card["key"] == "r5":
                consumed = True
            if getattr(repairs, "_attempted", lambda st, k, a: k in st.get("repairs_attempted_this_incident", []))(state, card["key"], card["action_id"]) or nonce.lstrip("T") in cli_consumed:
                consumed = True
            card["consumed"] = consumed
        # --- CLI approve between polls
        if pend and rng.random() < (0.3 if profile == "nodrain" else 0.07):
            import sys as _sys
            aid = rng.choice(list(pend))
            offer = dict(pend[aid])
            key = offer["key"]
            buf = io.StringIO()
            monkeypatch.setattr(_sys, "argv", ["k3dm-hermes", "approve", aid])
            n0 = len(world.runs)
            with contextlib.redirect_stdout(buf):
                try:
                    hermes.main()
                except RuntimeError:
                    model.poll_failed = True; state = json.loads(world.path.read_text()); model.mark_interrupted(); continue
            out = json.loads(buf.getvalue().strip().splitlines()[-1])
            model.log.append(f"   CLI approve {aid} -> {out.get('outcome')}")
            ran = world.runs[n0:]
            if not out["outcome"].startswith("refused: a sensor has no data"):
                cli_consumed.add(offer.get("nonce"))
            if ran:
                argv = ran[0]
                if not offer.get("confirmed", True):
                    model.bad("CLI_RAN_UNCONFIRMED", aid)
                if model.ident(key) != offer["records_digest"]:
                    model.bad("CLI_RAN_ON_OTHER_READINGS", aid)
                if key in repairs.HIGH_IMPACT and world.now - repairs._parse_utc(offer["first_offered_at"]) >= timedelta(hours=12):
                    model.bad("HIGH_IMPACT_RAN_AFTER_12H", aid)
                prior = [r for r in model.runs if r["argv"] == argv]
                if prior and model.cleared_at[key] <= prior[-1]["step"]:
                    if not (prior[-1]["auto"] and prior[-1]["step"] < model.resolved_at):
                        model.bad("REPAIR_RAN_TWICE_FOR_ONE_FAULT", f"CLI {aid} prior step {prior[-1]['step']}")
                model.runs.append({"time": world.now, "key": key, "argv": argv, "auto": False, "step": step, "action_id": aid})
        # end-of-poll delivery rules
        if not model.poll_failed:
            for aid, offer in pend.items():
                if not offer.get("confirmed", True):
                    continue
                key = offer["key"]
                shown = offer["nonce"] in (offer.get("carded"), offer.get("texted"))
                exempt = key in ("r1", "r4") and not state.get("incident_active") and not offer.get("replacement")
                if not shown and not exempt and aid in state.get("pending_repairs", {}) and not crashed:
                    model.bad("OPEN_OFFER_NOT_SHOWN", f"{aid} {key}")
                if offer.get("carded") == offer["nonce"] and not (model.cards.get(offer["nonce"]) or {}).get("ok"):
                    model.bad("CARDED_FLAG_WITHOUT_DELIVERED_CARD", aid)
            for name in ("incident_unsent", "auto_unsent"):
                if state.get(name):
                    model.bad("UNSENT_STUCK_AFTER_CLEAN_POLL", name)
    return model


def test_fuzz(tmp_path_factory):
    if PROFILE == "savecrash":
        pytest.skip("the crash profile is judged by test_direct, which watches every start itself")
    tally = Counter()
    first = {}
    stats = Counter()
    for seed in range(FIRST, FIRST + SEEDS):
        mp = pytest.MonkeyPatch()
        try:
            model = run_history(seed, tmp_path_factory.mktemp(f"s{seed}"), mp)
        except Exception as exc:  # a crash of the poll is itself a finding
            import traceback
            tally["POLL_CRASH " + type(exc).__name__] += 1
            first.setdefault("POLL_CRASH " + type(exc).__name__, (seed, traceback.format_exc()[-1500:]))
            continue
        finally:
            mp.undo()
        stats["runs"] += len(model.runs); stats["auto"] += sum(r["auto"] for r in model.runs)
        stats["cards"] += len(model.cards)
        for rule, step, detail in model.v:
            tally[rule] += 1
            if rule not in first:
                cut = [i for i, line in enumerate(model.log) if line.startswith(f"[{step}]")][0]
                first[rule] = (seed, f"step {step}: {detail}\n" + "\n".join(model.log[max(0, cut - 14):cut + 8]))
    print("\nSTATS", dict(stats))
    print("TALLY", dict(tally))
    want = os.environ.get("FUZZ_SHOW", "")
    for rule, (seed, text) in first.items():
        if not want or want in rule:
            print(f"\n=== {rule} (seed {seed})\n{text}")
    assert not tally


def test_direct(tmp_path_factory):
    """Watches every repair start directly, with crashes at saves and between a start and its result."""
    bad, ex, started, again, crashes = Counter(), {}, 0, 0, 0

    def flag(rule, *detail):
        bad[rule] += 1
        ex.setdefault(rule, detail)
    for seed in range(FIRST, FIRST + DIRECT_SEEDS):
        mp = pytest.MonkeyPatch()
        try:
            model = run_history(seed, tmp_path_factory.mktemp(f"d{seed}"), mp, profile="savecrash")
        finally:
            mp.undo()
        crashes += sum("crashed" in line for line in model.log)
        for step, key in model.over:
            flag("STARTED OVER AN UNREPORTED INTERRUPTED RECORD", seed, step, key)
        last, hung = {}, {}
        for entry in model.direct:
            started += 1
            names = json.dumps(entry["running"])
            if not entry["running"] or not any(item in names for item in (entry["ids"] or [])):
                flag("NOT SAVED FIRST", seed, entry["step"], entry["argv"], entry["running"], entry["ids"])
            key = next((k for k in sorted(repairs.REPAIRS, key=len, reverse=True) if f'"{k}-' in names or f'"{k}"' in names), None)
            if key is None:
                flag("NO KEY", seed, entry["step"], entry["argv"], entry["running"])
                continue
            if key in hung and entry["cleared"].get(key, -1) <= hung[key]:
                flag("RAN AFTER AN INTERRUPTED ATTEMPT, FAULT NEVER CLEARED", seed, hung[key], entry["step"], entry["argv"])
            tag = (key, tuple(entry["argv"]))
            prev = last.get(tag)
            if prev is not None:
                again += 1
                step = entry["step"]
                ok = (entry["cleared"].get(key, -1) > prev or entry["free"].get(key, -1) > prev or
                      (key == "r5" and key not in hung and any(prev < s <= step for s in model.resolves)))
                if not ok:
                    flag("RAN AGAIN, FAULT NEVER CLEARED", seed, prev, step, entry["argv"], entry["running"])
            last[tag] = entry["step"]
            if entry["interrupted"]:
                hung[key] = entry["step"]
            else:
                hung.pop(key, None)
    print("DIRECT repairs started", started, "started again", again, "crashes", crashes, "bad", dict(bad))
    assert not bad, ex
