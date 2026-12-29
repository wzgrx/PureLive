#!/usr/bin/env python3
"""Tamper-Evident QA Gate Verifier CLI for PureLive (`qa_gate_verifier.py`).

Defeats lazy/weak-model cheating, fake stubs, copy-pasted evidence, tampered
thresholds, out-of-order phase skipping, missing files, blank/transparent
screenshots, silent/DC-offset/truncated WAVs, fatal logcat crashes, failed
apksigner output, contradicting metrics JSON, and unapproved skips.

Exits 0 (`GATE_PASSED`) or 1 (`GATE_BLOCKED` with exact failing step IDs).
Zero external dependencies (Python 3.10+ stdlib only).
"""

from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import json
import math
import re
import sys
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Mapping, Sequence

_HERE = Path(__file__).resolve().parent
if str(_HERE) not in sys.path:
    sys.path.insert(0, str(_HERE))

try:
    from .evidence_checks import (
        contains_cheat_marker,
        inspect_apksigner_artifact,
        inspect_bilingual_srt,
        inspect_generic_text_artifact,
        inspect_jsonl_trace,
        inspect_log_file,
        inspect_png_screenshot,
        inspect_wav_audio,
        reject_json_constant,
        resolve_safe_evidence_path,
        sha256_file,
    )
    from .matrix_generator import (
        build_canonical_plan,
        canonical_json,
        sha256_text,
    )
except ImportError:
    from evidence_checks import (
        contains_cheat_marker,
        inspect_apksigner_artifact,
        inspect_bilingual_srt,
        inspect_generic_text_artifact,
        inspect_jsonl_trace,
        inspect_log_file,
        inspect_png_screenshot,
        inspect_wav_audio,
        reject_json_constant,
        resolve_safe_evidence_path,
        sha256_file,
    )
    from matrix_generator import (
        build_canonical_plan,
        canonical_json,
        sha256_text,
    )

HEX64_RE = re.compile(r"^[0-9a-f]{64}$")
ALLOWED_TERMINAL_STATUSES = frozenset({"passed", "blocked_env"})
VALID_TIERS = frozenset({"all", "tier0", "tier1", "tier2"})
TRIVIAL_NOOP_COMMANDS = frozenset({"true", ":", "pass", "noop", "echo ok", "exit 0"})
INTEGER_METRIC_UNITS = frozenset({"count", "code", "iters"})
VISUAL_GOLDEN_FACTOR_KEYS = (
    "F01_client_form_factor",
    "F07_subtitle_display_mode",
    "F08_layout_viewport",
    "F09_subtitle_style_profile",
)
IMMUTABLE_TOP_KEYS = (
    "schema_version",
    "generator_version",
    "project",
    "target_branch",
    "canonical_android_package",
    "canonical_android_cert_sha256",
    "singbox_version",
    "factors_sha256",
    "plan_digest",
    "phases",
    "hard_gates",
)
IMMUTABLE_TASK_KEYS = (
    "step_id",
    "tier",
    "phase",
    "title",
    "execution_lane",
    "env_tag",
    "required",
    "factors",
    "required_artifacts",
    "required_metrics",
    "command_template",
    "pass_criteria",
    "min_wav_duration_sec",
)

# In-process cache keyed strictly on freshly hashed factors.json content (SHA-256).
_CANONICAL_PLAN_CACHE: dict[str, dict[str, Any]] = {}


def _load_canonical_plan_cached(factors_path: Path) -> dict[str, Any]:
    raw_sha = hashlib.sha256(factors_path.read_bytes()).hexdigest()
    cached = _CANONICAL_PLAN_CACHE.get(raw_sha)
    if cached is not None:
        return cached
    plan, _proof = build_canonical_plan(factors_path)
    _CANONICAL_PLAN_CACHE[raw_sha] = plan
    return plan


@dataclass
class VerificationResult:
    """Structured audit outcome of a ledger verification run."""

    passed: bool
    verdict: str
    total_in_scope: int
    passed_count: int
    blocked_env_apple_count: int
    failed_steps: dict[str, list[str]] = field(default_factory=dict)
    global_errors: list[str] = field(default_factory=list)


def compute_receipt_hash(
    step_id: str, execution: Mapping[str, Any], *, plan_digest: str = ""
) -> str:
    """Compute canonical SHA-256 hash binding one step receipt to the plan & chain."""
    payload = {
        "plan_digest": plan_digest,
        "step_id": step_id,
        "status": execution.get("status"),
        "exec_seq": execution.get("exec_seq"),
        "executed_at_utc": execution.get("executed_at_utc"),
        "prev_receipt_hash": execution.get("prev_receipt_hash"),
        "command_run": execution.get("command_run"),
        "artifacts": execution.get("artifacts"),
        "metrics": execution.get("metrics"),
        "notes": execution.get("notes"),
    }
    return sha256_text(canonical_json(payload))


def seal_task_execution(
    step_id: str,
    *,
    plan_digest: str,
    status: str,
    exec_seq: int,
    executed_at_utc: str,
    prev_receipt_hash: str,
    command_run: str,
    artifacts: list[dict[str, Any]],
    metrics: dict[str, Any],
    notes: str = "",
) -> dict[str, Any]:
    """Build a properly plan-bound & hash-chained execution receipt for one task."""
    execution: dict[str, Any] = {
        "status": status,
        "exec_seq": exec_seq,
        "executed_at_utc": executed_at_utc,
        "prev_receipt_hash": prev_receipt_hash,
        "receipt_hash": None,
        "command_run": command_run,
        "artifacts": artifacts,
        "metrics": metrics,
        "notes": notes,
    }
    execution["receipt_hash"] = compute_receipt_hash(
        step_id, execution, plan_digest=plan_digest
    )
    return execution


def _parse_utc_iso(ts: Any) -> dt.datetime | None:
    if not isinstance(ts, str) or not ts.strip():
        return None
    raw = ts.strip()
    if raw.endswith("Z"):
        raw = raw[:-1] + "+00:00"
    try:
        parsed = dt.datetime.fromisoformat(raw)
    except ValueError:
        return None
    if parsed.tzinfo is None:
        return None
    utc = parsed.astimezone(dt.timezone.utc)
    if utc.year < 2024 or utc.year > 2035:
        return None
    return utc


def _check_metric_against_gate(
    key: str, val: Any, gate: Mapping[str, Any]
) -> str | None:
    op = str(gate["op"])
    unit = str(gate.get("unit", ""))
    if op == "eq_str":
        if not isinstance(val, str):
            return f"METRIC_BAD_TYPE({key}): expected str, got {type(val).__name__}"
        norm_val = val.strip().lower().replace(":", "")
        norm_exp = str(gate["value"]).strip().lower().replace(":", "")
        if norm_val != norm_exp:
            return f"METRIC_STR_MISMATCH({key}): got {norm_val!r} != {norm_exp!r}"
        return None

    if isinstance(val, bool) or not isinstance(val, (int, float)):
        return f"METRIC_BAD_TYPE({key}): expected finite number, got {type(val).__name__}"
    if unit in INTEGER_METRIC_UNITS and not isinstance(val, int):
        return f"METRIC_INTEGER_REQUIRED({key}): got non-integer {val!r}"
    try:
        fval = float(val)
    except (OverflowError, ValueError):
        return f"METRIC_OVERFLOW({key}): value out of float range"
    if not math.isfinite(fval):
        return f"METRIC_NON_FINITE({key}): {val!r}"

    if op == "eq":
        target = float(gate["value"])
        if fval != target:
            return f"METRIC_GATE_FAIL({key}): {fval} != {target}"
    elif op == "lte":
        ceil = float(gate["value"])
        if fval > ceil:
            return f"METRIC_GATE_FAIL({key}): {fval} > {ceil}"
    elif op == "gte":
        floor = float(gate["value"])
        if fval < floor:
            return f"METRIC_GATE_FAIL({key}): {fval} < {floor}"
    elif op == "between":
        lo = float(gate["min"])
        hi = float(gate["max"])
        if not (lo <= fval <= hi):
            return f"METRIC_GATE_FAIL({key}): {fval} not in [{lo}, {hi}]"
    else:
        return f"UNKNOWN_GATE_OP({key}): {op}"
    return None


def _inspect_artifact_by_role(
    role: str,
    path: Path,
    lane: str,
    canonical_cert_sha: str,
    *,
    min_wav_duration_sec: float = 2.0,
) -> tuple[bool, tuple[str, ...], dict[str, object] | None]:
    if role == "screenshot_png":
        res = inspect_png_screenshot(path)
        return res.ok, res.errors, res.metadata
    if role == "audio_wav":
        res = inspect_wav_audio(
            path, min_duration_sec=min_wav_duration_sec, require_non_silent=True
        )
        return res.ok, res.errors, res.metadata
    if role == "silence_wav":
        res = inspect_wav_audio(
            path, min_duration_sec=min_wav_duration_sec, require_non_silent=False
        )
        return res.ok, res.errors, res.metadata
    if role == "logcat_txt":
        res = inspect_log_file(path, lane=lane, is_logcat=True)
        return res.ok, res.errors, res.metadata
    if role == "runtime_log":
        res = inspect_log_file(path, lane=lane, is_logcat=False)
        return res.ok, res.errors, res.metadata
    if role == "qa_trace_jsonl":
        res = inspect_jsonl_trace(path)
        return res.ok, res.errors, res.metadata
    if role == "bilingual_srt":
        res = inspect_bilingual_srt(path)
        return res.ok, res.errors, res.metadata
    if role == "apksigner_txt":
        res = inspect_apksigner_artifact(path, canonical_cert_sha)
        return res.ok, res.errors, res.metadata
    if role == "metrics_json":
        res = inspect_generic_text_artifact(path, expect_json=True)
        return res.ok, res.errors, res.metadata
    if role in {"command_log", "abi_report", "stress_report"}:
        res = inspect_generic_text_artifact(path)
        return res.ok, res.errors, res.metadata
    return False, (f"UNKNOWN_ARTIFACT_ROLE({role})",), None


def _corroborate_command(ct: Mapping[str, Any], cmd_run: str) -> str | None:
    """Verify `command_run` matches the canonical task (all 12 factors for Tier-1)."""
    stripped = cmd_run.strip()
    if len(stripped) < 8 or stripped.lower() in TRIVIAL_NOOP_COMMANDS:
        return "MISSING_OR_TRIVIAL_COMMAND_RUN"
    cheat = contains_cheat_marker(stripped)
    if cheat:
        return f"COMMAND_CHEAT_MARKER({cheat})"
    if ct["tier"] == "tier1":
        if str(ct["step_id"]) not in stripped:
            return f"COMMAND_MISSING_STEP_ID({ct['step_id']})"
        for fval in ct["factors"].values():
            if str(fval) not in stripped:
                return f"COMMAND_MISSING_FACTOR_VALUE({fval})"
    return None


def _is_clean_pending_stub(ex: Mapping[str, Any]) -> bool:
    return (
        ex.get("exec_seq") is None
        and ex.get("executed_at_utc") is None
        and ex.get("prev_receipt_hash") is None
        and ex.get("receipt_hash") is None
        and not ex.get("artifacts")
        and not ex.get("metrics")
        and (ex.get("command_run") in (None, ""))
    )


def verify_ledger(
    ledger_path: Path,
    evidence_dir: Path,
    factors_path: Path,
    *,
    tier_filter: str = "all",
    unlock_phase: str | None = None,
    host_profile: str = "non-apple",
    expected_factors_sha256: str | None = None,
) -> VerificationResult:
    """Run full tamper-evident verification against canonical plan & disk artifacts."""
    global_errors: list[str] = []
    failed_steps: dict[str, list[str]] = {}

    def add_step_error(sid: str, msg: str) -> None:
        failed_steps.setdefault(sid, []).append(msg)

    if tier_filter not in VALID_TIERS:
        global_errors.append(f"INVALID_TIER_FILTER: {tier_filter!r}")
        return VerificationResult(False, "GATE_BLOCKED", 0, 0, 0, failed_steps, global_errors)
    if unlock_phase is not None and tier_filter != "all":
        global_errors.append(
            f"CONFLICTING_SCOPE_FILTERS: cannot combine unlock_phase={unlock_phase!r} with tier_filter={tier_filter!r}"
        )
        return VerificationResult(False, "GATE_BLOCKED", 0, 0, 0, failed_steps, global_errors)
    if not evidence_dir.exists() or not evidence_dir.is_dir():
        global_errors.append(f"EVIDENCE_DIR_MISSING: {evidence_dir}")
        return VerificationResult(False, "GATE_BLOCKED", 0, 0, 0, failed_steps, global_errors)

    # 1. Independently rebuild canonical plan from factors.json (zero trust in ledger spec).
    canonical_ledger = _load_canonical_plan_cached(factors_path)
    if expected_factors_sha256 is not None:
        exp_norm = expected_factors_sha256.strip().lower()
        if canonical_ledger["factors_sha256"] != exp_norm:
            global_errors.append(
                f"FACTORS_SHA256_MISMATCH: {canonical_ledger['factors_sha256']} != {exp_norm}"
            )

    try:
        ledger = json.loads(
            ledger_path.read_text(encoding="utf-8"),
            parse_constant=reject_json_constant,
        )
    except (OSError, json.JSONDecodeError, ValueError) as exc:
        global_errors.append(f"LEDGER_PARSE_ERROR: {exc}")
        return VerificationResult(False, "GATE_BLOCKED", 0, 0, 0, failed_steps, global_errors)

    if not isinstance(ledger, dict):
        global_errors.append("LEDGER_NOT_JSON_OBJECT")
        return VerificationResult(False, "GATE_BLOCKED", 0, 0, 0, failed_steps, global_errors)

    # 2. Verify cryptographic plan integrity & ALL immutable metadata/task fields.
    for top_key in IMMUTABLE_TOP_KEYS:
        if ledger.get(top_key) != canonical_ledger.get(top_key):
            global_errors.append(f"PLAN_TAMPERED: {top_key} mismatch")

    phases: list[str] = list(canonical_ledger["phases"])
    phase_index = {p: idx for idx, p in enumerate(phases)}
    hard_gates: dict[str, Any] = canonical_ledger["hard_gates"]
    canonical_cert_sha = str(canonical_ledger["canonical_android_cert_sha256"])
    canonical_plan_digest = str(canonical_ledger["plan_digest"])

    if unlock_phase is not None:
        if unlock_phase not in phase_index:
            global_errors.append(f"UNKNOWN_UNLOCK_PHASE: {unlock_phase}")
            return VerificationResult(False, "GATE_BLOCKED", 0, 0, 0, failed_steps, global_errors)
        if phase_index[unlock_phase] == 0:
            global_errors.append(
                f"INVALID_UNLOCK_PHASE: {unlock_phase} has no preceding phases to verify"
            )
            return VerificationResult(False, "GATE_BLOCKED", 0, 0, 0, failed_steps, global_errors)

    raw_tasks = ledger.get("tasks")
    if not isinstance(raw_tasks, list):
        global_errors.append("PLAN_TAMPERED: tasks missing or not a list")
        return VerificationResult(False, "GATE_BLOCKED", 0, 0, 0, failed_steps, global_errors)

    canon_tasks = canonical_ledger["tasks"]
    if len(raw_tasks) != len(canon_tasks):
        global_errors.append(
            f"PLAN_TAMPERED: task count {len(raw_tasks)} != canonical {len(canon_tasks)}"
        )
        return VerificationResult(False, "GATE_BLOCKED", 0, 0, 0, failed_steps, global_errors)

    ledger_by_id: dict[str, dict[str, Any]] = {}
    for idx, (rt, ct) in enumerate(zip(raw_tasks, canon_tasks)):
        if not isinstance(rt, dict):
            global_errors.append(f"PLAN_TAMPERED: task[{idx}] not an object")
            continue
        sid = str(ct["step_id"])
        for k in IMMUTABLE_TASK_KEYS:
            if rt.get(k) != ct.get(k):
                add_step_error(sid, f"PLAN_TAMPERED: immutable field {k!r} altered")
        ledger_by_id[sid] = rt

    in_scope_ids: set[str] = set()
    unlock_idx = phase_index[unlock_phase] if unlock_phase is not None else None
    for ct in canon_tasks:
        sid = str(ct["step_id"])
        if unlock_idx is not None:
            if phase_index[ct["phase"]] < unlock_idx:
                in_scope_ids.add(sid)
        else:
            if tier_filter == "all" or ct["tier"] == tier_filter:
                in_scope_ids.add(sid)

    if not in_scope_ids:
        global_errors.append("EMPTY_VERIFICATION_SCOPE")
        return VerificationResult(False, "GATE_BLOCKED", 0, 0, 0, failed_steps, global_errors)

    # 3. Audit receipt hash chain, clean pending stubs & sequential phase ordering.
    executed_entries: list[tuple[int, str, dict[str, Any], dict[str, Any]]] = []
    for ct in canon_tasks:
        sid = str(ct["step_id"])
        rt = ledger_by_id.get(sid)
        if rt is None:
            continue
        ex = rt.get("execution")
        if not isinstance(ex, dict):
            if sid in in_scope_ids:
                add_step_error(sid, "EXECUTION_MISSING")
            continue
        status = ex.get("status")
        if not isinstance(status, str):
            add_step_error(sid, f"FORBIDDEN_STATUS_TYPE({type(status).__name__})")
            continue
        if status == "pending":
            if not _is_clean_pending_stub(ex):
                add_step_error(sid, "DIRTY_PENDING_EXECUTION")
            if sid in in_scope_ids:
                add_step_error(sid, "STEP_NOT_EXECUTED(pending)")
            continue
        if status not in ALLOWED_TERMINAL_STATUSES:
            add_step_error(sid, f"FORBIDDEN_STATUS({status!r})")
            continue
        seq = ex.get("exec_seq")
        if isinstance(seq, bool) or not isinstance(seq, int) or seq < 1:
            add_step_error(sid, f"INVALID_EXEC_SEQ({seq!r})")
            continue
        executed_entries.append((seq, sid, ct, ex))

    executed_entries.sort(key=lambda item: (item[0], item[1]))
    seen_seqs: set[int] = set()
    expected_prev_hash = "GENESIS"
    last_receipt_hash = "GENESIS"
    max_phase_seen = -1
    max_ts_seen: dt.datetime | None = None

    for idx_pos, (seq, sid, ct, ex) in enumerate(executed_entries, start=1):
        if seq in seen_seqs:
            add_step_error(sid, f"DUPLICATE_EXEC_SEQ({seq})")
        seen_seqs.add(seq)
        if seq != idx_pos:
            add_step_error(sid, f"NON_CONTIGUOUS_EXEC_SEQ: got {seq}, expected {idx_pos}")

        p_idx = phase_index[ct["phase"]]
        if p_idx < max_phase_seen:
            add_step_error(
                sid,
                f"PHASE_ORDER_VIOLATION: {ct['phase']} executed after later phase",
            )
        else:
            max_phase_seen = p_idx

        ts_dt = _parse_utc_iso(ex.get("executed_at_utc"))
        if ts_dt is None:
            add_step_error(sid, f"INVALID_TIMESTAMP({ex.get('executed_at_utc')!r})")
        else:
            if max_ts_seen is not None and (max_ts_seen - ts_dt).total_seconds() > 5.0:
                add_step_error(
                    sid,
                    f"TIMESTAMP_BACKWARD_JUMP: {ex.get('executed_at_utc')} < max previous timestamp",
                )
            if max_ts_seen is None or ts_dt > max_ts_seen:
                max_ts_seen = ts_dt

        prev_h = ex.get("prev_receipt_hash")
        rec_h = ex.get("receipt_hash")
        if prev_h != expected_prev_hash:
            add_step_error(
                sid,
                f"HASH_CHAIN_BROKEN: prev_receipt_hash={prev_h!r} != expected {expected_prev_hash!r}",
            )
        computed_h = compute_receipt_hash(sid, ex, plan_digest=canonical_plan_digest)
        if not isinstance(rec_h, str) or not HEX64_RE.match(rec_h) or rec_h != computed_h:
            add_step_error(sid, "RECEIPT_HASH_MISMATCH")
        expected_prev_hash = computed_h
        last_receipt_hash = computed_h

    if executed_entries:
        if ledger.get("receipt_chain_head") != last_receipt_hash:
            global_errors.append(
                f"RECEIPT_CHAIN_HEAD_MISMATCH: ledger={ledger.get('receipt_chain_head')!r} != {last_receipt_hash!r}"
            )
    elif ledger.get("receipt_chain_head") != "GENESIS":
        global_errors.append(
            f"RECEIPT_CHAIN_HEAD_MISMATCH: empty ledger head={ledger.get('receipt_chain_head')!r} != 'GENESIS'"
        )

    if max_phase_seen > 0:
        for ct in canon_tasks:
            sid = str(ct["step_id"])
            p_idx = phase_index[ct["phase"]]
            if p_idx < max_phase_seen:
                rt = ledger_by_id.get(sid)
                ex = rt.get("execution") if isinstance(rt, dict) else None
                if not isinstance(ex, dict) or ex.get("status") == "pending":
                    add_step_error(
                        sid,
                        f"PHASE_SKIP_VIOLATION: earlier phase {ct['phase']} left pending while {phases[max_phase_seen]} executed",
                    )

    # 4. Per-task deep evidence, metric, cross-file corroboration & anti-duplicate audit.
    seen_file_hashes: dict[str, tuple[str, str, tuple[str, ...]]] = {}
    seen_pixel_hashes: dict[str, tuple[str, str, tuple[str, ...]]] = {}
    passed_count = 0
    blocked_env_apple_count = 0

    for ct in canon_tasks:
        sid = str(ct["step_id"])
        rt = ledger_by_id.get(sid)
        if rt is None or not isinstance(rt.get("execution"), dict):
            continue
        ex = rt["execution"]
        status = ex.get("status")
        in_scope = sid in in_scope_ids
        if not isinstance(status, str) or status == "pending":
            continue
        if status not in ALLOWED_TERMINAL_STATUSES:
            continue

        lane = str(ct["execution_lane"])
        visual_sig = tuple(str(ct["factors"].get(k, "")) for k in VISUAL_GOLDEN_FACTOR_KEYS)
        min_wav_sec = float(ct.get("min_wav_duration_sec", 2.0))

        if status == "blocked_env":
            if host_profile == "non-apple" and ct["env_tag"] == "macos-runner-required":
                notes = ex.get("notes")
                if not isinstance(notes, str) or len(notes.strip()) < 8:
                    add_step_error(sid, "BLOCKED_ENV_MISSING_REASON")
                elif contains_cheat_marker(notes):
                    add_step_error(sid, "NOTES_CONTAINS_CHEAT_MARKER")
                elif ex.get("artifacts") or ex.get("metrics"):
                    add_step_error(sid, "BLOCKED_ENV_MUST_NOT_CARRY_ARTIFACTS_OR_METRICS")
                elif in_scope:
                    blocked_env_apple_count += 1
            else:
                add_step_error(
                    sid,
                    f"UNAPPROVED_BLOCKED_ENV: env_tag={ct['env_tag']}, host_profile={host_profile}",
                )
            continue

        cmd_run = ex.get("command_run")
        if not isinstance(cmd_run, str):
            add_step_error(sid, "MISSING_OR_TRIVIAL_COMMAND_RUN")
        else:
            cmd_err = _corroborate_command(ct, cmd_run)
            if cmd_err is not None:
                add_step_error(sid, cmd_err)

        notes = ex.get("notes", "")
        if not isinstance(notes, str):
            add_step_error(sid, "INVALID_NOTES_TYPE")
        else:
            cheat = contains_cheat_marker(notes)
            if cheat:
                add_step_error(sid, f"NOTES_CHEAT_MARKER({cheat})")

        raw_arts = ex.get("artifacts")
        if not isinstance(raw_arts, list):
            add_step_error(sid, "ARTIFACTS_NOT_LIST")
            raw_arts = []

        present_roles: set[str] = set()
        step_paths: set[Path] = set()
        step_hashes: set[str] = set()
        srt_first_start_ms: int | None = None
        metrics_json_payload: dict[str, Any] | None = None

        for a_idx, art in enumerate(raw_arts):
            if not isinstance(art, dict):
                add_step_error(sid, f"ARTIFACT[{a_idx}]_NOT_OBJECT")
                continue
            role = art.get("role")
            rel_path = art.get("path")
            rec_sha = art.get("sha256")
            rec_size = art.get("size_bytes")
            if not isinstance(role, str) or not role:
                add_step_error(sid, f"ARTIFACT[{a_idx}]_MISSING_ROLE")
                continue
            if role in present_roles:
                add_step_error(sid, f"DUPLICATE_ARTIFACT_ROLE_IN_STEP({role})")
                continue
            present_roles.add(role)

            if not isinstance(rel_path, str):
                add_step_error(sid, f"ARTIFACT({role})_INVALID_PATH")
                continue
            safe_path = resolve_safe_evidence_path(evidence_dir, rel_path)
            if safe_path is None:
                add_step_error(sid, f"ARTIFACT({role})_PATH_TRAVERSAL_OR_SYMLINK({rel_path})")
                continue
            if not safe_path.exists() or not safe_path.is_file():
                add_step_error(sid, f"ARTIFACT({role})_MISSING_FILE({rel_path})")
                continue

            actual_sha, actual_size = sha256_file(safe_path)
            if safe_path in step_paths or actual_sha in step_hashes:
                add_step_error(sid, f"SAME_STEP_DUPLICATE_ARTIFACT({role})")
            step_paths.add(safe_path)
            step_hashes.add(actual_sha)

            if not isinstance(rec_sha, str) or rec_sha.lower() != actual_sha:
                add_step_error(
                    sid,
                    f"ARTIFACT({role})_SHA256_MISMATCH: expected {rec_sha!r}, actual {actual_sha}",
                )
            if isinstance(rec_size, bool) or rec_size != actual_size:
                add_step_error(
                    sid,
                    f"ARTIFACT({role})_SIZE_MISMATCH: expected {rec_size!r}, actual {actual_size}",
                )

            allow_fixture_reuse = role == "silence_wav"
            prev_file = seen_file_hashes.get(actual_sha)
            if not allow_fixture_reuse and prev_file is not None and prev_file[0] != sid:
                prev_sid, prev_lane, prev_vis = prev_file
                same_golden_visual = (
                    role == "screenshot_png"
                    and lane == "flutter-widget-golden"
                    and prev_lane == "flutter-widget-golden"
                    and any(visual_sig)
                    and visual_sig == prev_vis
                )
                if not same_golden_visual:
                    add_step_error(
                        sid,
                        f"DUPLICATE_EVIDENCE_HASH({role}): identical to {prev_sid}",
                    )
            elif not allow_fixture_reuse:
                seen_file_hashes[actual_sha] = (sid, lane, visual_sig)

            ok, art_errs, meta = _inspect_artifact_by_role(
                role,
                safe_path,
                lane,
                canonical_cert_sha,
                min_wav_duration_sec=min_wav_sec,
            )
            if not ok:
                for err in art_errs:
                    add_step_error(sid, f"ARTIFACT({role})_{err}")
            if role == "bilingual_srt" and meta and isinstance(meta.get("first_start_ms"), int):
                srt_first_start_ms = int(meta["first_start_ms"])
            if role == "metrics_json" and meta and isinstance(meta.get("parsed_json"), dict):
                metrics_json_payload = meta["parsed_json"]
            if role == "screenshot_png" and meta and "pixel_sha256" in meta:
                px_sha = str(meta["pixel_sha256"])
                prev_px = seen_pixel_hashes.get(px_sha)
                if prev_px is not None and prev_px[0] != sid:
                    prev_sid, prev_lane, prev_vis = prev_px
                    same_golden_visual = (
                        lane == "flutter-widget-golden"
                        and prev_lane == "flutter-widget-golden"
                        and any(visual_sig)
                        and visual_sig == prev_vis
                    )
                    if not same_golden_visual:
                        add_step_error(
                            sid,
                            f"DUPLICATE_SCREENSHOT_PIXELS: identical image content to {prev_sid}",
                        )
                else:
                    seen_pixel_hashes[px_sha] = (sid, lane, visual_sig)

        for req_role in ct["required_artifacts"]:
            if req_role not in present_roles:
                add_step_error(sid, f"MISSING_REQUIRED_ARTIFACT({req_role})")

        metrics = ex.get("metrics")
        if not isinstance(metrics, dict):
            add_step_error(sid, "METRICS_NOT_OBJECT")
            metrics = {}

        for req_m in ct["required_metrics"]:
            if req_m not in hard_gates:
                add_step_error(sid, f"UNCONFIGURED_REQUIRED_METRIC({req_m})")
            elif req_m not in metrics:
                add_step_error(sid, f"MISSING_REQUIRED_METRIC({req_m})")

        for m_key, m_val in metrics.items():
            if m_key in hard_gates:
                gate_err = _check_metric_against_gate(m_key, m_val, hard_gates[m_key])
                if gate_err is not None:
                    add_step_error(sid, gate_err)

        # Cross-corroborate `metrics_json` artifact against receipt `metrics`!
        if metrics_json_payload is not None:
            for k, file_val in metrics_json_payload.items():
                if k in metrics and file_val != metrics[k]:
                    add_step_error(
                        sid,
                        f"METRICS_JSON_CONTRADICTS_RECEIPT({k}): file={file_val!r} != receipt={metrics[k]!r}",
                    )
                if k in hard_gates:
                    gate_err = _check_metric_against_gate(k, file_val, hard_gates[k])
                    if gate_err is not None:
                        add_step_error(sid, f"METRICS_JSON_{gate_err}")

        # Enforce actual parsed SRT zero-origin ceiling whenever bilingual_srt is present.
        if (
            srt_first_start_ms is not None
            and srt_first_start_ms > float(hard_gates["srt_first_cue_origin_drift_ms"]["max"])
        ):
            add_step_error(
                sid,
                f"SRT_ACTUAL_ORIGIN_DRIFT_FAIL: first_start_ms={srt_first_start_ms} > {hard_gates['srt_first_cue_origin_drift_ms']['max']}",
            )

        if in_scope and sid not in failed_steps:
            passed_count += 1

    ok_overall = (not global_errors) and (not failed_steps)
    verdict = "GATE_PASSED" if ok_overall else "GATE_BLOCKED"
    return VerificationResult(
        passed=ok_overall,
        verdict=verdict,
        total_in_scope=len(in_scope_ids),
        passed_count=passed_count,
        blocked_env_apple_count=blocked_env_apple_count,
        failed_steps=failed_steps,
        global_errors=global_errors,
    )


def main(argv: Sequence[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Tamper-evident QA gate verifier for PureLive."
    )
    parser.add_argument("--ledger", type=Path, required=True, help="Path to qa_task_ledger.json")
    parser.add_argument("--evidence-dir", type=Path, required=True, help="Root directory containing evidence files")
    parser.add_argument("--factors", type=Path, default=_HERE / "factors.json", help="Path to canonical factors.json")
    parser.add_argument("--tier", choices=("all", "tier0", "tier1", "tier2"), default="all")
    parser.add_argument("--unlock-phase", type=str, default=None, help="Verify all phases strictly before this phase")
    parser.add_argument("--host-profile", choices=("non-apple", "full-with-apple"), default="non-apple")
    parser.add_argument("--expected-factors-sha256", type=str, default=None, help="Optional pinned factors.json SHA-256")
    parser.add_argument("--json-report", type=Path, default=None, help="Optional path to write JSON report")
    args = parser.parse_args(argv)

    res = verify_ledger(
        args.ledger,
        args.evidence_dir,
        args.factors,
        tier_filter=args.tier,
        unlock_phase=args.unlock_phase,
        host_profile=args.host_profile,
        expected_factors_sha256=args.expected_factors_sha256,
    )

    if args.json_report is not None:
        args.json_report.parent.mkdir(parents=True, exist_ok=True)
        args.json_report.write_text(
            json.dumps(
                {
                    "verdict": res.verdict,
                    "passed": res.passed,
                    "total_in_scope": res.total_in_scope,
                    "passed_count": res.passed_count,
                    "blocked_env_apple_count": res.blocked_env_apple_count,
                    "global_errors": res.global_errors,
                    "failed_steps": res.failed_steps,
                },
                ensure_ascii=False,
                indent=2,
            )
            + "\n",
            encoding="utf-8",
            newline="\n",
        )

    print(
        f"{res.verdict} | scope={res.total_in_scope} passed={res.passed_count} "
        f"apple_deferred={res.blocked_env_apple_count} "
        f"failed_steps={len(res.failed_steps)} global_errors={len(res.global_errors)}"
    )
    for err in res.global_errors:
        print(f"  [GLOBAL] {err}")
    for sid in sorted(res.failed_steps)[:50]:
        print(f"  [{sid}] {'; '.join(res.failed_steps[sid])}")
    if len(res.failed_steps) > 50:
        print(f"  ... and {len(res.failed_steps) - 50} more failing steps")

    return 0 if res.passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
