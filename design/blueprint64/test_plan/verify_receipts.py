"""Validate PureLive evidence files and lock incomplete milestones."""
import argparse
from datetime import datetime
import hashlib
import json
import math
from pathlib import Path
import re
import subprocess

SHORTCUT = re.compile(
    r"\b(mock|fake|stub|simulated_only|dry_run|dry-run|skip_runtime|bypass|dummy_stream)\b", re.I
)
EMULATOR = re.compile(r"\b(emulator|simulator|virtual|mock|fake)\b", re.I)
HEX64 = re.compile(r"^[0-9a-fA-F]{64}$")
AI = re.compile(r"(?<![a-z])(?:ai|assistant|agent|codex|astra|neon|bot)(?![a-z])|机器人|人工智能|智能体", re.I)
T4_PID_KEYS = ("pid", "real_host_pid", "host_os_pid", "process_pid")
T5_DEVICE_KEYS = ("device_id", "device_serial")
T5_AUX_INT_KEYS = ("media_pts_ms", "media_pts", "window_hwnd")
T5_AUX_SHA256_KEYS = ("apk_sha256", "app_sha256", "package_sha256", "binary_sha256", "package_digest")
T5_AUX_STR_KEYS = ("package_id", "window_title", "device_model", "os_build")
IDENTITY = ("ticket_id", "tier", "milestone")
MIN_PREDICATE_KEYS = {"ssim", "exit_loop_runs", "mutation_kill_pct", "pairwise_coverage_pct"}
GLOBAL_MIN_PREDICATES = {"ssim": 0.995, "mutation_kill_pct": 80.0, "pairwise_coverage_pct": 100.0}
ZERO_PREDICATES = {
    "render_overflow", "tofu_glyphs", "orphan_procs",
    "wer_crashes", "silence_hallucinations", "unresolved_diffs",
}
GLOBAL_MAX_PREDICATES = {
    "p99_frame_ms": 16.6, "frame_p99_ms": 16.6, "test_ratio": 1.2,
    "crash_rate_pct": 0.0, "janky_frame_pct": 1.0,
    "mem_drift_mb_30m": 30.0, "failover_ms": 1500.0,
}


def git_head():
    try:
        return subprocess.check_output(["git", "rev-parse", "HEAD"], text=True,
                                       stderr=subprocess.DEVNULL).strip()
    except (OSError, subprocess.CalledProcessError):
        return None


def _schema(r):
    if not isinstance(r, dict):
        return False
    for key in (*IDENTITY, "status", "git_sha", "command", "timestamp"):
        if not isinstance(r.get(key), str) or not r[key].strip():
            return False
    try:
        ts = r["timestamp"]
        datetime.fromisoformat(ts.removesuffix("Z") + ("+00:00" if ts.endswith("Z") else ""))
    except ValueError:
        return False
    return (r["status"] in ("PASSED", "FAILED", "WAIVED", "WAIVED_BY_HUMAN")
            and type(r.get("exit_code")) is int and isinstance(r.get("metrics"), dict)
            and isinstance(r.get("artifacts"), list) and isinstance(r.get("evidence_tags"), list)
            and all(isinstance(v, str) for v in r["evidence_tags"])
            and all(isinstance(r.get(k, ""), str) for k in ("stdout_excerpt", "notes"))
            and isinstance(r.get("waiver", {}), dict)
            and all(isinstance(a, dict) and type(a.get("bytes")) is int
                    and all(isinstance(a.get(k), str) and a[k].strip()
                            for k in ("name", "path", "sha256")) for a in r["artifacts"]))


def _artifacts(ticket, artifacts, root, reject):
    root = Path(root).resolve()
    for role in sorted(set(ticket["required_artifacts"]) - {a["name"] for a in artifacts}):
        reject("ARTIFACT_MISSING", role)
    for item in artifacts:
        name = item["name"]
        try:
            path = (root / item["path"]).resolve(strict=True)
            if not path.is_relative_to(root) or not path.is_file():
                reject("ARTIFACT_MISSING", name)
                continue
            digest = hashlib.sha256()
            size = 0
            with path.open("rb") as stream:
                while chunk := stream.read(1024 * 1024):
                    digest.update(chunk)
                    size += len(chunk)
        except (ValueError, OSError, RuntimeError):
            reject("ARTIFACT_MISSING", name)
            continue
        if not size:
            reject("ARTIFACT_EMPTY", name)
        if size != item["bytes"]:
            reject("ARTIFACT_SIZE_MISMATCH", name)
        if digest.hexdigest() != item["sha256"].lower():
            reject("ARTIFACT_HASH_MISMATCH", name)


def _number(value):
    return type(value) is int or (type(value) is float and math.isfinite(value))


def _pos_int(value):
    return type(value) is int and value > 0


def _nonempty_str(value):
    return isinstance(value, str) and bool(value.strip())


def _is_hex64(value):
    return isinstance(value, str) and bool(HEX64.match(value.strip()))


def _clean_runtime_str(value):
    return _nonempty_str(value) and not SHORTCUT.search(value) and not EMULATOR.search(value)


def _runtime(r, tier):
    tags = r["evidence_tags"]
    metrics = r["metrics"]
    text = " ".join([r["command"], r.get("stdout_excerpt", ""), r.get("notes", ""), *tags])
    if SHORTCUT.search(text):
        return False
    # Strictly validate types of any present process/aux identity fields.
    for key in (*T4_PID_KEYS, *T5_AUX_INT_KEYS):
        if key in metrics and not _pos_int(metrics[key]):
            return False
    for key in T5_AUX_SHA256_KEYS:
        if key in metrics and not _is_hex64(metrics[key]):
            return False
    for key in T5_AUX_STR_KEYS:
        if key in metrics and not _clean_runtime_str(metrics[key]):
            return False
    has_pid = any(_pos_int(metrics.get(k)) for k in T4_PID_KEYS)
    device_vals = [metrics.get(k) for k in T5_DEVICE_KEYS if _nonempty_str(metrics.get(k))]
    if any(SHORTCUT.search(v) for v in device_vals):
        return False
    if tier == "T5":
        if not device_vals or any(EMULATOR.search(v) for v in device_vals):
            return False
        has_aux = (
            has_pid
            or any(_pos_int(metrics.get(k)) for k in T5_AUX_INT_KEYS)
            or any(_is_hex64(metrics.get(k)) for k in T5_AUX_SHA256_KEYS)
            or any(_clean_runtime_str(metrics.get(k)) for k in T5_AUX_STR_KEYS)
        )
        return has_aux
    # T4 requires real process or device identity (p99_frame_ms alone is insufficient).
    return has_pid or bool(device_vals)


def _resolve_metric(metrics, key):
    if key in metrics:
        return True, metrics[key]
    if key == "p99_frame_ms" and "frame_p99_ms" in metrics:
        return True, metrics["frame_p99_ms"]
    if key == "frame_p99_ms" and "p99_frame_ms" in metrics:
        return True, metrics["p99_frame_ms"]
    return False, None


def _thresholds(ticket, metrics, reject):
    tier = ticket["tier"]
    runtime = tier in ("T4", "T5")
    predicates = dict(ticket.get("pass_predicates") or {})
    if tier in ("T2", "T3") or runtime:
        predicates.setdefault("render_overflow", 0)
    if tier in ("T0", "T2", "T3"):
        predicates.setdefault("tofu_glyphs", 0)
    if runtime:
        predicates.setdefault("orphan_procs", 0)
        predicates.setdefault("wer_crashes", 0)
        predicates.setdefault("p99_frame_ms", 16.6)
    if tier == "T3":
        predicates.setdefault("ssim", 0.995)
        predicates.setdefault("unresolved_diffs", 0)
    if tier == "T5":
        predicates.setdefault("crash_rate_pct", 0.0)
        predicates.setdefault("unresolved_diffs", 0)

    checked = set()
    for key, limit in predicates.items():
        checked.add(key)
        present, value = _resolve_metric(metrics, key)
        if not present or not _number(value):
            reject("THRESHOLD_VIOLATION", f"missing_or_invalid:{key}")
            continue
        if key in ("p99_frame_ms", "frame_p99_ms") and metrics.get("refresh_hz") == 120:
            limit = min(limit, 8.3)
        if key in ZERO_PREDICATES:
            if value != 0:
                reject("THRESHOLD_VIOLATION", key)
        elif key in MIN_PREDICATE_KEYS:
            if value < limit:
                reject("THRESHOLD_VIOLATION", key)
        else:
            if not 0 <= value <= limit:
                reject("THRESHOLD_VIOLATION", key)

    # Also validate any extra global-invariant threshold metrics present in the receipt.
    # Milestone-scoped limits (exit_loop_runs, soak_mem_growth_mb) come strictly from ticket["pass_predicates"].
    for key in ZERO_PREDICATES:
        if key not in checked and key in metrics:
            if not _number(metrics[key]) or metrics[key] != 0:
                reject("THRESHOLD_VIOLATION", key)
    for key, default_min in GLOBAL_MIN_PREDICATES.items():
        if key not in checked and key in metrics:
            if not _number(metrics[key]) or metrics[key] < default_min:
                reject("THRESHOLD_VIOLATION", key)
    for key, default_limit in GLOBAL_MAX_PREDICATES.items():
        if key not in checked and key in metrics:
            limit = 8.3 if key in ("p99_frame_ms", "frame_p99_ms") and metrics.get("refresh_hz") == 120 else default_limit
            if not _number(metrics[key]) or not 0 <= metrics[key] <= limit:
                reject("THRESHOLD_VIOLATION", key)


def verify_receipt_for_ticket(ticket, receipt, *, expected_git_sha, artifact_root, allow_any_sha=False):
    reasons, details = [], []
    mode = "AUDIT_REPLAY_ONLY" if allow_any_sha else "DEV_LOCAL"

    def reject(code, detail):
        if code not in reasons:
            reasons.append(code)
        details.append(f"{code}: {detail}")

    r = receipt
    status = "REJECTED"
    if isinstance(r, dict) and r.get("status") == "PASSED" and (
            type(r.get("exit_code")) is not int or r["exit_code"] != 0):
        reject("NONZERO_EXIT_CODE", str(r.get("exit_code")))
    if not _schema(r):
        reject("SCHEMA_INVALID", "missing or malformed receipt fields")
    else:
        if any(ticket.get(k) != r[k] for k in IDENTITY):
            reject("TICKET_MISMATCH", r["ticket_id"])
        if not allow_any_sha and r["git_sha"] != expected_git_sha:
            reject("STALE_GIT_SHA", r["git_sha"])
        if r["status"] in ("WAIVED", "WAIVED_BY_HUMAN"):
            if ticket.get("milestone") == "M0" or ticket.get("tier") == "T0":
                reject("WAIVER_FORBIDDEN_STAGE", f"{ticket.get('milestone')}/{ticket.get('tier')}")
            w = r.get("waiver", {})
            reason = w.get("reason")
            signer_meta = " ".join(
                str(v) for k, v in w.items() if k != "reason"
            ) + " " + r.get("notes", "") + " " + str(r.get("signer", ""))
            if (w.get("signed_by") != "HUMAN_MAINTAINER" or not isinstance(reason, str)
                    or len(reason.strip()) < 10 or AI.search(signer_meta)):
                reject("UNAUTHORIZED_AI_WAIVER", "invalid maintainer or reason")
            status = "WAIVED_BY_HUMAN"
        elif r["status"] == "PASSED":
            status = "PASSED"
            _artifacts(ticket, r["artifacts"], artifact_root, reject)
            if ticket["tier"] in ("T4", "T5") and not _runtime(r, ticket["tier"]):
                reject("INVALID_SHORTCUT", "shortcut marker or invalid process/device identity")
            _thresholds(ticket, r["metrics"], reject)
        else:
            reject("FAILED", r["ticket_id"])
    return dict(ok=not reasons, mode=mode, attestation_mode=mode,
                status="REJECTED" if reasons else status, reasons=reasons, details=details)


def _read(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None


def check_saved(ticket, receipts_dir, **options):
    for suffix in (".receipt.json", ".json"):
        path = Path(receipts_dir) / (ticket["ticket_id"] + suffix)
        if path.is_file():
            return verify_receipt_for_ticket(ticket, _read(path), **options)
    return dict(ok=False, mode="DEV_LOCAL", attestation_mode="DEV_LOCAL",
                status="REJECTED", reasons=["MISSING"], details=[])


def check_milestone(tickets, receipts_dir, milestone, *, expected_git_sha, artifact_root,
                    allow_any_sha=False, expected_tickets_sha=None):
    if allow_any_sha:
        return dict(
            ok=False, mode="AUDIT_REPLAY_ONLY", attestation_mode="AUDIT_REPLAY_ONLY",
            milestone=milestone, checked=0,
            reasons=["ALLOW_ANY_SHA_FORBIDDEN_FOR_UNLOCK"],
            blocking=[{"ticket_id": "*", "reasons": ["ALLOW_ANY_SHA_FORBIDDEN_FOR_UNLOCK"]}],
        )
    if not tickets:
        return dict(
            ok=False, mode="DEV_LOCAL", attestation_mode="DEV_LOCAL",
            milestone=milestone, checked=0, reasons=["EMPTY_TICKET_SET"],
            blocking=[{"ticket_id": "*", "reasons": ["EMPTY_TICKET_SET"]}],
        )
    if expected_tickets_sha is not None:
        if __package__:
            from .generate_matrix import tickets_digest
        else:
            from generate_matrix import tickets_digest
        if not isinstance(expected_tickets_sha, str) or tickets_digest(tickets) != expected_tickets_sha.strip().lower():
            return dict(
                ok=False, mode="DEV_LOCAL", attestation_mode="DEV_LOCAL",
                milestone=milestone, checked=0, reasons=["TICKETS_SHA_MISMATCH"],
                blocking=[{"ticket_id": "*", "reasons": ["TICKETS_SHA_MISMATCH"]}],
            )
    blocking = []
    checked = 0
    for t in tickets:
        if t["milestone"] != milestone:
            continue
        if milestone != "M0" and t["priority"] not in ("P0", "P1"):
            continue
        checked += 1
        result = check_saved(t, receipts_dir, expected_git_sha=expected_git_sha,
                             artifact_root=artifact_root, allow_any_sha=False)
        if not result["ok"] or (milestone == "M0" and result["status"] != "PASSED"):
            reasons = list(result["reasons"])
            if milestone == "M0" and result["status"] != "PASSED" and "WAIVER_FORBIDDEN_STAGE" not in reasons:
                reasons.append("WAIVER_FORBIDDEN_STAGE")
            blocking.append({"ticket_id": t["ticket_id"], "reasons": reasons})
    if checked == 0:
        return dict(
            ok=False, mode="DEV_LOCAL", attestation_mode="DEV_LOCAL",
            milestone=milestone, checked=0, reasons=["EMPTY_MILESTONE_PARTITION"],
            blocking=[{"ticket_id": "*", "reasons": ["EMPTY_MILESTONE_PARTITION"]}],
        )
    return dict(ok=not blocking, mode="DEV_LOCAL", attestation_mode="DEV_LOCAL",
                milestone=milestone, checked=checked, blocking=blocking)


def main(argv=None):
    if __package__:
        from .generate_matrix import SUMMARY, default_expected_tickets_sha, read_tickets
    else:
        from generate_matrix import SUMMARY, default_expected_tickets_sha, read_tickets
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tickets", type=Path)
    parser.add_argument("--summary-out", type=Path, default=SUMMARY)
    parser.add_argument("--expected-tickets-sha")
    parser.add_argument("--receipts", type=Path)
    mode_grp = parser.add_mutually_exclusive_group(required=True)
    mode_grp.add_argument("--receipt", type=Path)
    mode_grp.add_argument("--check-milestone", choices=[f"M{i}" for i in range(9)])
    parser.add_argument("--expected-sha")
    parser.add_argument("--allow-any-sha", action="store_true")
    parser.add_argument("--artifact-root", type=Path)
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args(argv)
    mode_str = "AUDIT_REPLAY_ONLY" if args.allow_any_sha else "DEV_LOCAL"
    if args.check_milestone and not args.receipts:
        parser.error("--check-milestone requires --receipts")
    if args.check_milestone and args.allow_any_sha:
        result = dict(
            ok=False, mode="AUDIT_REPLAY_ONLY", attestation_mode="AUDIT_REPLAY_ONLY",
            milestone=args.check_milestone, checked=0,
            reasons=["ALLOW_ANY_SHA_FORBIDDEN_FOR_UNLOCK"],
            blocking=[{"ticket_id": "*", "reasons": ["ALLOW_ANY_SHA_FORBIDDEN_FOR_UNLOCK"]}],
        )
        print(json.dumps(result, indent=None if args.json else 2))
        return 1
    try:
        expected_tickets_sha = args.expected_tickets_sha
        if expected_tickets_sha is None and args.tickets is not None:
            expected_tickets_sha = default_expected_tickets_sha(args.summary_out)
        tickets = read_tickets(args.tickets, expected_tickets_sha=expected_tickets_sha)
    except (OSError, ValueError) as exc:
        code = str(exc) if str(exc) in (
            "EMPTY_TICKET_SET", "TICKETS_SHA_MISMATCH", "SUMMARY_MISSING_OR_UNTRUSTED"
        ) else "TICKETS_LOAD_ERROR"
        result = dict(ok=False, mode=mode_str, attestation_mode=mode_str,
                      status="REJECTED", reasons=[code], details=[])
        print(json.dumps(result, indent=None if args.json else 2))
        return 1
    options = dict(expected_git_sha=args.expected_sha or git_head(), allow_any_sha=args.allow_any_sha,
                   artifact_root=args.artifact_root or args.receipts or args.receipt.parent)
    if args.receipt:
        r = _read(args.receipt)
        key = r.get("ticket_id") if isinstance(r, dict) else None
        ticket = next((t for t in tickets if t["ticket_id"] == key), None)
        if ticket is None:
            code = "TICKET_MISMATCH" if key else "SCHEMA_INVALID"
            result = dict(ok=False, mode=mode_str, attestation_mode=mode_str,
                          status="REJECTED", reasons=[code], details=[])
        else:
            result = verify_receipt_for_ticket(ticket, r, **options)
    else:
        result = check_milestone(tickets, args.receipts, args.check_milestone, **options)
    print(json.dumps(result, indent=None if args.json else 2))
    return int(not result["ok"])


if __name__ == "__main__":
    raise SystemExit(main())
