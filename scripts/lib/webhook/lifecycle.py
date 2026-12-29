#!/usr/bin/env python3
"""Long-running cluster orchestration for k3dm-webhook."""

import datetime
import base64
import os
import re
import signal
import threading
import time
import traceback

from webhook.config import JOB_DIR, REPO_ROOT
from webhook import proc
from webhook.proc import _spawn_capture_text
from webhook.log import get_logger
from webhook.failure_notes import write_failure_note
from webhook import notify_routes
from webhook.redact import mask_env_values, scrub_credentials, tildify_home
from webhook import commands
from webhook import console_only

__all__ = [
    "_run_cleanup", "_run_make_target", "_run_upgrade", "_run_cluster",
    "_run_cluster_resume", "_run_cluster_refresh", "_run_hostinger_refresh",
    "configure_runtime",
]

_log_runtime = None
_notify_job = None
_push_metrics = lambda *args, **kwargs: None
_analyze_stall = lambda lines: ""
_analyze_failure = lambda lines: ""
_redact_secrets = lambda text: text
_spawn_job = None
_helpers = {}
_LOG = get_logger("webhook.lifecycle")
_MAKE_KILL_GRACE_SECONDS = 30


def _make_target_argv(argv_tail):
    """Encode free-text Q before it crosses GNU Make's shell recipe boundary."""
    make_args = list(argv_tail)
    if make_args and make_args[0] == "find-similar-docs":
        transported = []
        for value in make_args[1:]:
            if value.startswith("Q="):
                encoded = base64.b64encode(value[2:].encode("ascii")).decode("ascii")
                transported.append(f"Q_B64={encoded}")
            else:
                transported.append(value)
        return [make_args[0], *transported]
    return make_args


def configure_runtime(log, notify_job, push_metrics, analyze_stall, analyze_failure,
                      redact_secrets, spawn_job, helpers):
    """Inject entrypoint-owned runtime hooks and orchestration state."""
    global _log_runtime, _notify_job, _push_metrics, _analyze_stall
    global _analyze_failure, _redact_secrets, _spawn_job, _helpers
    _log_runtime = log
    _notify_job = notify_job
    _push_metrics = push_metrics
    _analyze_stall = analyze_stall
    _analyze_failure = analyze_failure
    _redact_secrets = redact_secrets
    _spawn_job = spawn_job
    _helpers = helpers
    globals().update({
        "_posix_spawn_job": spawn_job,
        "_current_label": helpers["current_label"],
        "_cluster_name": helpers["cluster_name"],
        "_patch_label": helpers["patch_label"],
        "_running_procs": helpers["running_procs"],
        "_running_procs_lock": helpers["running_procs_lock"],
        "_record_acg_state": helpers["record_acg_state"],
        "_run_post_provision_check": helpers["run_post_provision_check"],
        "_running_cluster_job": helpers["running_cluster_job"],
    })


def _posix_spawn_capture(cmd, timeout, cwd=None, env=None):
    _rc, output, timed_out = _spawn_capture_text(cmd, cwd=cwd, env=env, timeout=timeout)
    return output.strip(), timed_out


def _read_job_tail(output_path, n=3):
    try:
        with open(output_path, "rb") as _f:
            _f.seek(0, os.SEEK_END)
            _size = _f.tell()
            _f.seek(max(0, _size - 16384))
            _text = _f.read(16384).decode("utf-8", errors="replace")
        _lines = _text.splitlines()
        return [line.rstrip() for line in _lines[-n:] if line.strip()]
    except OSError:
        return []


_CLUSTER_OUTPUT_MAX_CHARS = 1400
_SLACK_RESPONSE_URL_RE = re.compile(r"https?://hooks\.slack\.com/\S+", re.IGNORECASE)


def _sanitize_cluster_output(text, redact):
    """Apply registered-secret and credential-shape scrubbing to command output."""
    text = scrub_credentials(redact(text))
    text = mask_env_values(text)
    text = _SLACK_RESPONSE_URL_RE.sub("[SLACK_RESPONSE_URL_REDACTED]", text)
    return tildify_home(text)


def _cluster_output_excerpt(output_path, redact):
    """Return a short, credential-redacted tail suitable for Slack."""
    tail = "\n".join(_read_job_tail(output_path, n=12))
    if not tail:
        return "(no command output)"
    tail = _sanitize_cluster_output(tail, redact)
    if len(tail) > _CLUSTER_OUTPUT_MAX_CHARS:
        tail = "…\n" + tail[-(_CLUSTER_OUTPUT_MAX_CHARS - 2):]
    return tail


def _cluster_progress_excerpt(output_path, redact):
    """Return a bounded, redacted progress tail."""
    tail = "\n".join(_read_job_tail(output_path))
    if not tail:
        return "—"
    tail = _sanitize_cluster_output(tail, redact)
    if len(tail) > _CLUSTER_OUTPUT_MAX_CHARS:
        tail = "…\n" + tail[-(_CLUSTER_OUTPUT_MAX_CHARS - 2):]
    return tail


_STALL_TICKS_THRESHOLD = 3


def _cluster_job_timeout(action):
    _defaults = {"up": 3300, "down": 1500}
    _env = {"up": "K3DM_CLUSTER_UP_TIMEOUT", "down": "K3DM_CLUSTER_DOWN_TIMEOUT"}
    try:
        return int(os.environ.get(_env.get(action, ""), _defaults.get(action, 1500)))
    except ValueError:
        return _defaults.get(action, 1500)


def _run_cleanup(job_id, provider):
    """Remove stale SSH tunnel and kubeconfig context after a failed cluster-up."""
    _notify_job(job_id, f"🧹 *Cleanup triggered* ({provider}) — removing stale SSH tunnel and kubeconfig context")
    try:
        _spawn_capture_text(["pkill", "-f", "autossh"], timeout=10)
        _spawn_capture_text(["kubectl", "config", "delete-context", "ubuntu-k3s"], timeout=20)
        _notify_job(job_id, f"✅ *Cleanup complete* ({provider}) — stale connections removed")
    except Exception as exc:
        _notify_job(job_id, f"⚠️ *Cleanup error* ({provider}): {exc}")
def _run_make_target(job_id, argv_tail, timeout, actor, via="webhook", quiet=False):
    """Run one allowlisted /k3dm make target and post the tail of its output."""
    label = " ".join(argv_tail)
    job_dir = JOB_DIR / job_id
    if (job_dir / "notify_route").exists():
        label = notify_routes.escape_label(label)
    log_file = job_dir / "make.log"
    start = time.monotonic()
    progress_timer = None

    def _post_progress():
        elapsed = int((time.monotonic() - start) / 60)
        tail = _sanitize_cluster_output("\n".join(_read_job_tail(log_file)), _redact_secrets) or "—"
        if (job_dir / "notify_route").exists():
            tail = notify_routes.escape_code_block(tail)
        _notify_job(job_id, f"⏳ *make {label}* still running — {elapsed}m elapsed — job `{job_id}`\n```{tail}```")

    def _wait(pid):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            try:
                waited, status = os.waitpid(pid, os.WNOHANG)
            except ChildProcessError:
                _LOG.warning("job=%s child ended without a known result", job_id)
                return 1, False
            if waited == pid:
                return (os.WEXITSTATUS(status) if os.WIFEXITED(status) else -os.WTERMSIG(status)), False
            time.sleep(0.1)
        proc.stop_group(pid, _MAKE_KILL_GRACE_SECONDS)
        return 124, True

    try:
        log_file.touch()
        if not quiet:
            _notify_job(job_id, f"🛠️ *make {label}* started by {actor} — job `{job_id}`")
        cmd = ["make", "--no-print-directory", *_make_target_argv(argv_tail)]
        env = {**os.environ, "K3DM_JUNIT_XML": str(job_dir / "junit.xml"),
               "K3DM_NONINTERACTIVE": "1", "K3DM_E2E_VIA": via}
        _LOG.debug("make job %s argv=%r", job_id, cmd)
        if not quiet:
            progress_timer = threading.Timer(120, _post_progress)
            progress_timer.daemon = True
            progress_timer.start()
        pid = _spawn_job(cmd, log_file, cwd=REPO_ROOT, env=env)
        commands.record_pid(job_dir, pid)
        commands.set_status(job_dir, "running", kind="child", pid=pid)
        rc, timed_out = _wait(pid)
        output = log_file.read_text(errors="replace") if log_file.exists() else ""
        if len(output.encode()) > 1024 * 1024:
            output = output.encode()[-1024 * 1024:].decode(errors="replace")
            log_file.write_text(output)
        lines = output.rstrip().splitlines()
        tail = _sanitize_cluster_output("\n".join(lines[-40:]), _redact_secrets)[-3000:]
        if (job_dir / "notify_route").exists():
            tail = notify_routes.escape_code_block(tail)
        if timed_out:
            status, icon, verdict = "failed", "⏱️", f"timed out after {timeout}s"
        elif rc == 0:
            status, icon, verdict = "success", "✅", "succeeded"
        else:
            status, icon, verdict = "failed", "❌", f"failed (rc {rc})"
        _LOG.info("job=%s make=%s status=%s rc=%s", job_id, label, status, rc)
        commands.set_status(job_dir, status)
        (job_dir / "exit_code").write_text(str(rc))
        if argv_tail == ["test-all"] and "[k3dm-test-metrics] metrics pushed:" not in output:
            publish_test_metrics = _helpers.get("publish_test_metrics")
            if publish_test_metrics:
                try:
                    publish_test_metrics(job_id, log_file, rc, int(time.monotonic() - start))
                except Exception as exc:
                    _LOG.warning("job=%s test metrics publication failed: %s", job_id, type(exc).__name__)
        if status == "failed":
            write_failure_note(job_dir, job_id, f"make {label}", timeout if timed_out else rc,
                               timed_out=timed_out, redact=_redact_secrets)
        if not quiet:
            _notify_job(job_id, f"{icon} *make {label}* {verdict} — job `{job_id}`\n```{tail or '(no output)'}```")
    finally:
        if progress_timer:
            progress_timer.cancel()
        if quiet:
            _helpers["quiet_lookup_slots"].release()
        else:
            _helpers["make_job_lock"].release()


def _run_upgrade(job_id, chart_version, stage):
    job_dir = JOB_DIR / job_id
    _out_file = job_dir / "output"

    def _write_log(msg):
        with open(_out_file, "a") as _f:
            _f.write(msg + "\n")

    def _finish(status):
        commands.set_status(job_dir, status)

    try:
        commands.set_status(job_dir, "running", kind="in_process")
        env_label = "dev" if stage == "acg" else "infra"

        # Idempotency check
        current = _current_label(env_label)
        if current == chart_version:
            _write_log(f"{stage}: already at {chart_version} — no-op")
            _finish("success")
            return

        if stage == "acg":
            if _inherited_preview_text():
                raise RuntimeError(_inherited_preview_text())
            running = _helpers["running_cluster_job"]()
            if running:
                _write_log(f"⚠️ Cluster job already running: `{running[0]}` ({running[1]}) — wait for it to finish")
                _finish("refused")
                return
            (job_dir / "action").write_text("up")
            _write_log("Running make up...")
            try:
                pid = _posix_spawn_job(["make", "up", "CLUSTER_PROVIDER=k3s-aws"], _out_file, cwd=REPO_ROOT,
                                       env=console_only.scrub_env(dict(os.environ)))
            except Exception:
                (job_dir / "action").unlink(missing_ok=True)
                raise
            commands.record_pid(job_dir, pid)
            commands.set_status(job_dir, "running", kind="child", pid=pid)
            _, _status = os.waitpid(pid, 0)
            _rc = os.WEXITSTATUS(_status) if os.WIFEXITED(_status) else -os.WTERMSIG(_status)
            try:
                os.killpg(pid, signal.SIGTERM)
            except (ProcessLookupError, OSError):
                pass
            if _rc != 0:
                raise RuntimeError(f"make up exited {_rc}")
            _write_log("make up complete")

        cluster_ref = _cluster_name(env_label)
        if not cluster_ref:
            raise RuntimeError(f"No cluster secret found for environment={env_label}")

        _patch_label(cluster_ref, chart_version)
        _write_log(f"Patched {cluster_ref}: argocd-chart-version={chart_version}")
        _finish("success")

    except Exception as exc:
        _write_log(f"ERROR: {exc}")
        _finish("failed")


def _inherited_preview_text():
    for name in ("DRY_RUN", "K3DM_DEPLOY_DRY_RUN"):
        if os.environ.get(name, "") not in ("", "0"):
            return f"{name} is set in the webhook's environment, so this command would run as a preview and still change the cluster; nothing ran. Unset {name} and restart the webhook."
    return None


def _run_cluster(job_id, action, provider="aws", trust_vault_ca=False):
    _refusal = console_only.cluster_refusal(action, provider, trust_vault_ca) or _inherited_preview_text()
    if _refusal is not None:
        commands.set_status(JOB_DIR / job_id, "refused")
        _notify_job(job_id, _refusal)
        return
    if action == "down":
        trust_vault_ca = False
    running = _helpers["running_cluster_job"]()
    if running and running[0] != job_id:
        _notify_job(job_id, f"⚠️ Cluster job already running: `{running[0]}` ({running[1]}) — wait for it to finish")
        return
    job_dir = JOB_DIR / job_id
    _out_file = job_dir / "output"
    _provider_map = {"aws": "k3s-aws", "gcp": "k3s-gcp", "az": "k3s-az", "hostinger": "k3s-hostinger"}
    _cluster_provider = _provider_map.get(provider, "k3s-aws")
    _start = datetime.datetime.now(datetime.timezone.utc).timestamp()
    _progress_timer = None
    _last_line_count = 0
    _stall_tick_count = 0
    _stall_analyzed = False
    _exit_status = 1

    def _write_log(msg):
        with open(_out_file, "a") as _f:
            _f.write(msg + "\n")

    def _post_progress():
        nonlocal _progress_timer, _last_line_count, _stall_tick_count, _stall_analyzed
        elapsed = int((datetime.datetime.now(datetime.timezone.utc).timestamp() - _start) / 60)
        tail_text = _cluster_progress_excerpt(_out_file, _redact_secrets)
        _notify_job(job_id, f"⏳ *cluster-{action}* ({provider}) still running — {elapsed}m elapsed — job `{job_id}`\n```{tail_text}```")
        try:
            with open(_out_file) as _output_stream:
                current_count = sum(1 for _ in _output_stream)
        except OSError:
            current_count = 0
        if current_count == _last_line_count:
            _stall_tick_count += 1
        else:
            _stall_tick_count = 0
            _stall_analyzed = False
        _last_line_count = current_count
        if _stall_tick_count >= _STALL_TICKS_THRESHOLD and not _stall_analyzed:
            _stall_analyzed = True
            try:
                _all_lines = _out_file.read_text(errors="replace").splitlines()
            except OSError:
                _all_lines = []
            analysis = _analyze_stall(_all_lines)
            _notify_job(
                job_id,
                f"⚠️ *Stall detected* — no new output for {_stall_tick_count * 2}m "
                f"(job `{job_id}`)\n*AI:* {analysis}\n"
                f'To kill: POST `/api/v1/cluster` `{{"action":"kill","job_id":"{job_id}"}}`'
            )
        _progress_timer = threading.Timer(120, _post_progress)
        _progress_timer.daemon = True
        _progress_timer.start()

    def _finish(status):
        recorded_status = "success" if status == "nothing" else status
        if _progress_timer:
            _progress_timer.cancel()
        with _running_procs_lock:
            _running_procs.pop(job_id, None)
        commands.set_status(job_dir, recorded_status)
        elapsed_secs = int(datetime.datetime.now(datetime.timezone.utc).timestamp() - _start)
        if trust_vault_ca:
            summary = "✅ trust-vault-ca is done" if status == "success" else f"❌ trust-vault-ca failed. Log: job {job_id}"
        elif status == "success":
            summary = f"✅ {provider} is {'up' if action == 'up' else 'down'}"
        elif status == "nothing":
            summary = f"ℹ️ {provider}: nothing to tear down, no {provider.upper()} sandbox is set up"
        else:
            verb = "brought up" if action == "up" else "torn down"
            summary = f"❌ {provider} could not be {verb}. Log: job {job_id}"
        _notify_job(job_id, summary)
        if not trust_vault_ca:
            _push_metrics(action, provider, recorded_status, elapsed_secs, job_id)

    try:
        if action == "up" and trust_vault_ca:
            cmd = ["./bin/cluster-up", "--trust-vault-ca"]
        elif action == "up":
            cmd = ["make", "up", f"CLUSTER_PROVIDER={_cluster_provider}"]
        else:
            cmd = console_only.down_argv(provider)
        _write_log(f"Running {' '.join(cmd)}...")
        _spawn_env = dict(os.environ)
        if action == "down":
            _spawn_env = console_only.scrub_env(_spawn_env)
        if trust_vault_ca:
            _spawn_env["K3DM_ALLOW_GUI_SECURITY_AGENT"] = "1"
        pid = _posix_spawn_job(cmd, _out_file, cwd=REPO_ROOT, env=_spawn_env)
        with _running_procs_lock:
            _running_procs[job_id] = pid
        commands.record_pid(job_dir, pid)
        commands.set_status(job_dir, "running", kind="child", pid=pid)
        _notify_job(job_id, f"🚀 *cluster-{action}* ({provider}) started — job `{job_id}`")
        _progress_timer = threading.Timer(120, _post_progress)
        _progress_timer.daemon = True
        _progress_timer.start()
        timeout = 120 if trust_vault_ca else _cluster_job_timeout(action)
        deadline = time.monotonic() + timeout
        timed_out = False
        while time.monotonic() < deadline:
            waited, _status = os.waitpid(pid, os.WNOHANG)
            if waited == pid:
                _rc = os.WEXITSTATUS(_status) if os.WIFEXITED(_status) else -os.WTERMSIG(_status)
                _exit_status = str(_rc)
                break
            time.sleep(0.1)
        else:
            timed_out = True
            _exit_status = "timeout"
            try:
                os.killpg(pid, signal.SIGTERM)
            except (ProcessLookupError, OSError):
                pass
            grace_deadline = time.monotonic() + 30
            while time.monotonic() < grace_deadline:
                waited, _status = os.waitpid(pid, os.WNOHANG)
                if waited == pid:
                    break
                time.sleep(0.1)
            else:
                os.killpg(pid, signal.SIGKILL)
                os.waitpid(pid, 0)
            _write_log(f"ERROR: cluster-{action} timed out after {timeout}s — killed")
        try:
            os.killpg(pid, signal.SIGTERM)
        except (ProcessLookupError, OSError):
            pass
        if timed_out:
            raise RuntimeError(f"cluster-{action} timed out after {timeout}s")
        if _rc != 0:
            raise RuntimeError(f"{' '.join(cmd)} exited {_rc}")
        if action == "down" and provider == "gcp" and not trust_vault_ca:
            try:
                _output = _out_file.read_text(errors="replace").splitlines()
            except OSError:
                _output = []
            if "cluster-down: nothing to tear down: k3s-gcp" in _output:
                (job_dir / "exit_code").write_text("0")
                _finish("nothing")
                return
        _write_log(f"{action} complete")
        if action == "up" and not trust_vault_ca:
            _record_acg_state(provider)
            threading.Thread(
                target=_run_post_provision_check,
                args=(job_id, provider),
                daemon=True
            ).start()
        (job_dir / "exit_code").write_text("0")
        _finish("success")
    except Exception as exc:
        tb = traceback.format_exc()
        _write_log(f"ERROR: {exc}\n{tb}")
        if "timed out" in str(exc):
            _exit_status = 124
        elif str(_exit_status) == "0":
            _exit_status = 1
        (job_dir / "exit_code").write_text(str(_exit_status))
        write_failure_note(job_dir, job_id, f"cluster-{action}", _exit_status,
                           timed_out=_exit_status == 124, redact=_redact_secrets)
        try:
            _all_lines = _out_file.read_text(errors="replace").splitlines() if _out_file.exists() else []
            analysis = _sanitize_cluster_output(_analyze_failure(_all_lines), _redact_secrets)
            (job_dir / "analysis").write_text(analysis)
        except Exception as analysis_exc:
            _write_log(f"WARN: failure analysis skipped: {analysis_exc}")
        _finish("failed")
        if action == "up" and not trust_vault_ca:
            threading.Thread(
                target=_run_cleanup,
                args=(job_id, provider),
                daemon=True,
            ).start()
def _run_cluster_resume(job_id, provider="aws"):
    """Re-run make up with K3DM_RESUME=1 to skip completed checkpoints."""
    _refusal = console_only.cluster_refusal("resume", provider) or _inherited_preview_text()
    if _refusal is not None:
        commands.set_status(JOB_DIR / job_id, "refused")
        _notify_job(job_id, _refusal)
        return
    job_dir = JOB_DIR / job_id
    _out_file = job_dir / "output"
    _provider_map = {"aws": "k3s-aws", "gcp": "k3s-gcp", "az": "k3s-az", "hostinger": "k3s-hostinger"}
    _cluster_provider = _provider_map.get(provider, "k3s-aws")
    _start = datetime.datetime.now(datetime.timezone.utc).timestamp()
    _progress_timer = None
    _exit_status = 1

    def _write_log(msg):
        with open(_out_file, "a") as _f:
            _f.write(msg + "\n")

    _notify_job(job_id, f"🔄 *cluster-resume* ({provider}) started — job `{job_id}`")

    def _post_progress():
        nonlocal _progress_timer
        elapsed = int((datetime.datetime.now(datetime.timezone.utc).timestamp() - _start) / 60)
        tail_text = _cluster_progress_excerpt(_out_file, _redact_secrets)
        _notify_job(job_id, f"⏳ *cluster-resume* ({provider}) still running — {elapsed}m elapsed — job `{job_id}`\n```{tail_text}```")
        _progress_timer = threading.Timer(120, _post_progress)
        _progress_timer.daemon = True
        _progress_timer.start()

    def _finish(status):
        if _progress_timer:
            _progress_timer.cancel()
        with _running_procs_lock:
            _running_procs.pop(job_id, None)
        commands.set_status(job_dir, status)
        elapsed_secs = int(datetime.datetime.now(datetime.timezone.utc).timestamp() - _start)
        summary = f"✅ {provider} is up" if status == "success" else f"❌ {provider} could not be brought up. Log: job {job_id}"
        _notify_job(job_id, summary)
        _push_metrics("resume", provider, status, elapsed_secs, job_id)

    try:
        cmd = ["make", "up", f"CLUSTER_PROVIDER={_cluster_provider}", "K3DM_RESUME=1"]
        _write_log(f"Running {' '.join(cmd)}...")
        _progress_timer = threading.Timer(120, _post_progress)
        _progress_timer.daemon = True
        _progress_timer.start()
        pid = _posix_spawn_job(cmd, _out_file, cwd=REPO_ROOT)
        with _running_procs_lock:
            _running_procs[job_id] = pid
        commands.record_pid(job_dir, pid)
        commands.set_status(job_dir, "running", kind="child", pid=pid)
        _, _status = os.waitpid(pid, 0)
        _rc = os.WEXITSTATUS(_status) if os.WIFEXITED(_status) else -os.WTERMSIG(_status)
        _exit_status = str(_rc)
        try:
            os.killpg(pid, signal.SIGTERM)
        except (ProcessLookupError, OSError):
            pass
        if _rc != 0:
            raise RuntimeError(f"{' '.join(cmd)} exited {_rc}")
        _write_log("resume complete")
        (job_dir / "exit_code").write_text("0")
        _record_acg_state(provider)
        threading.Thread(
            target=_run_post_provision_check,
            args=(job_id, provider),
            daemon=True
        ).start()
        _finish("success")
    except Exception as exc:
        tb = traceback.format_exc()
        _write_log(f"ERROR: {exc}\n{tb}")
        if "timed out" in str(exc):
            _exit_status = 124
        elif str(_exit_status) == "0":
            _exit_status = 1
        (job_dir / "exit_code").write_text(str(_exit_status))
        write_failure_note(job_dir, job_id, "cluster-resume", _exit_status,
                           timed_out=_exit_status == 124, redact=_redact_secrets)
        try:
            _all_lines = _out_file.read_text(errors="replace").splitlines() if _out_file.exists() else []
            analysis = _sanitize_cluster_output(_analyze_failure(_all_lines), _redact_secrets)
            (job_dir / "analysis").write_text(analysis)
        except Exception as analysis_exc:
            _write_log(f"WARN: failure analysis skipped: {analysis_exc}")
        _finish("failed")
def _run_cluster_refresh(job_id, response_url, thread_ts=None):
    """Run bin/cluster-refresh --no-login-prompt; post result to response_url or thread."""
    job_dir = JOB_DIR / job_id
    if thread_ts and not (job_dir / "thread_ts").exists():
        (job_dir / "thread_ts").write_text(thread_ts)
    lines = []

    def _write_log(msg):
        lines.append(msg + "\n")

    def _finish(status):
        commands.set_status(job_dir, status)
        report = _redact_secrets("".join(lines))
        if len(report) > 3400:
            report = (report[:1600]
                      + "\n… middle of report truncated …\n"
                      + report[-1800:])
        output = f"{report.rstrip()}\n\n— job `{job_id}`\n"
        (job_dir / "output").write_text(output)
        _notify_job(job_id, output)

    try:
        commands.set_status(job_dir, "running", kind="in_process")
        _write_log("🔄 *ACG Refresh* — refreshing credentials + SSH tunnel…")
        import shlex as _shlex_ref
        repo_root = REPO_ROOT
        refresh_bin = repo_root / "bin" / "cluster-refresh"
        refresh_out, refresh_timeout = _posix_spawn_capture(
            ["/bin/bash", "-c",
             f"{_shlex_ref.quote(str(refresh_bin))} --no-login-prompt && echo __WEBHOOK_SUCCESS__"],
            timeout=300,
        )
        if refresh_timeout:
            _write_log("\n❌ *Refresh timed out* after 300s — run `bin/cluster-refresh` manually")
            _finish("failed")
            return
        if "__WEBHOOK_SUCCESS__" in refresh_out:
            acg_probe = _acg_stack_probe("k3s-aws")
            _write_log(acg_probe["refresh_line"] if acg_probe else "\n✅ *Refresh complete* — credentials and access layer refreshed")
        else:
            tail_lines = [l for l in refresh_out.strip().splitlines()[-5:] if l]
            _write_log("\n❌ *Refresh failed*")
            if tail_lines:
                _write_log("```\n{}\n```".format("\n".join(tail_lines)))
        _finish("success")
    except Exception as exc:
        _write_log(f"ERROR: {exc}")
        _finish("failed")
def _run_hostinger_refresh(job_id, response_url, thread_ts=None):
    """Run make refresh for k3s-hostinger (restore kubeconfig + ArgoCD); post result."""
    job_dir = JOB_DIR / job_id
    if thread_ts and not (job_dir / "thread_ts").exists():
        (job_dir / "thread_ts").write_text(thread_ts)
    lines = []

    def _write_log(msg):
        lines.append(msg + "\n")

    def _finish(status):
        commands.set_status(job_dir, status)
        output = f"{_redact_secrets(''.join(lines)).rstrip()}\n\n— job `{job_id}`\n"
        (job_dir / "output").write_text(output)
        _notify_job(job_id, output)

    try:
        commands.set_status(job_dir, "running")
        import shlex as _shlex_hr
        repo_root = REPO_ROOT
        _write_log("🔄 *Hostinger refresh* — restoring kubeconfig + ArgoCD registration…")
        refresh_out, refresh_timeout = _posix_spawn_capture(
            ["/bin/bash", "-c",
             f"cd {_shlex_hr.quote(str(repo_root))} && make refresh CLUSTER_PROVIDER=k3s-hostinger && echo __WEBHOOK_SUCCESS__"],
            timeout=180,
        )
        if refresh_timeout:
            _write_log("\n❌ *Hostinger refresh timed out* after 180s — run `make refresh CLUSTER_PROVIDER=k3s-hostinger` manually")
            _finish("failed")
            return
        if "__WEBHOOK_SUCCESS__" in refresh_out:
            _write_log("\n✅ *Hostinger refresh complete* — `ubuntu-hostinger` context restored")
        else:
            tail_lines = [l for l in refresh_out.strip().splitlines()[-8:] if l]
            _write_log("\n❌ *Hostinger refresh failed*")
            if tail_lines:
                _write_log("```\n{}\n```".format("\n".join(tail_lines)))
        _finish("success")
    except Exception as exc:
        _write_log(f"ERROR: {exc}")
        _finish("failed")
