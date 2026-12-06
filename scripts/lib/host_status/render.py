"""Safe text and JSON renderers for host status."""
import json


SCHEMA_KEYS = {"observed_at", "role", "services"}


def render_table(report):
    lines = [f"Hub host status at {report['observed_at']} (role: {report['role']})",
             "SERVICE             STATE           PID     EXIT  MARKER_AGE  PROBE          READY"]
    for item in report["services"]:
        lines.append("{name:<19} {state:<15} {pid!s:<7} {exit!s:<5} {age!s:<11} {probe!s:<14} {ready!s}".format(
            name=item["name"], state=item["state"], pid=item["pid"], exit=item["last_exit_code"],
            age=item["marker_age_seconds"], probe=item["probe_status"], ready=item["ready_connections"]))
    return "\n".join(lines)


def render_json(report):
    return json.dumps(report, indent=2, sort_keys=True) + "\n"
