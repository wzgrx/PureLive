#!/usr/bin/env python3
"""Deterministic PureLive Combinatorial QA Matrix & Ledger Generator.

Reads `factors.json`, constructs the IPOG-C 2-wise + critical 3-wise covering
array, mathematically proves 100.00% valid pair & 3-wise slice coverage, assembles
the complete Tier-0 / Tier-1 / Tier-2 task ledger with cryptographic `plan_digest`,
and emits `qa_task_ledger.json` + `QA_CHECKLIST.md`.

Zero external dependencies (Python 3.10+ stdlib only).
"""

from __future__ import annotations

import argparse
import hashlib
import json
import sys
from collections import Counter
from dataclasses import asdict
from pathlib import Path
from typing import Any, Mapping

_HERE = Path(__file__).resolve().parent
if str(_HERE) not in sys.path:
    sys.path.insert(0, str(_HERE))

try:
    from .constraints import ConstraintEngine
    from .ipog_engine import CoverageProof, generate_ipog_covering_array
    from .tier_catalog import build_tier0_tasks, build_tier2_tasks
except ImportError:
    from constraints import ConstraintEngine
    from ipog_engine import CoverageProof, generate_ipog_covering_array
    from tier_catalog import build_tier0_tasks, build_tier2_tasks

GENERATOR_VERSION = "1.0.0"

EMBEDDED_GGUF_MODELS = frozenset(
    {"hy-mt3-1.8b-q4km"}
)
ACTIVE_VAD_MODES = frozenset(
    {
        "silero_vad_v6_3",
        "silero_vad_v6_3_with_tinylid_router",
        "silero_shadow_vad_gate",
        "zero_bloat_vad_standard",
        "zero_bloat_vad_strict",
    }
)


def canonical_json(obj: Any) -> str:
    """Deterministic UTF-8 canonical JSON representation for hashing."""
    return json.dumps(obj, ensure_ascii=False, sort_keys=True, separators=(",", ":"))


def sha256_text(text: str) -> str:
    """Compute lowercase SHA-256 hex digest of UTF-8 text."""
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def _classify_tier1_row(
    step_id: str, decoded: Mapping[str, str], apple_clients: frozenset[str]
) -> tuple[str, str, list[str], list[str], str, str]:
    """Deterministically map a 12-factor combination to lane, env_tag, artifacts, metrics, cmd, criteria."""
    client = decoded["F01_client_form_factor"]
    platform = decoded["F02_live_platform"]
    vad = decoded["F03_cat1_vad_mode"]
    asr = decoded["F04_cat2_asr_model"]
    mt = decoded["F05_cat3_mt_engine"]
    vpn = decoded["F06_vpn_singbox_protocol"]
    sub_mode = decoded["F07_subtitle_display_mode"]
    layout = decoded["F08_layout_viewport"]
    style = decoded["F09_subtitle_style_profile"]
    prof = decoded["F10_latency_and_glossary_profile"]
    flow = decoded["F11_interactive_flow"]
    fault = decoded["F12_network_fault_lifecycle"]

    is_apple = client in apple_clients

    # 1. Execution lane classification (all 6 lanes authentically populated).
    if (
        fault == "forced_cancel_and_shutdown_race"
        or (mt in EMBEDDED_GGUF_MODELS and prof == "injection_adversarial_hy_tokens")
        or (vpn == "singbox_wireguard_endpoint" and flow == "clean_exit_and_warm_resume")
    ):
        lane = "native-ffi"
    elif (
        flow in {"webdav_7cat_backup_restore", "danmaku_sc_high_burst_priority"}
        or (
            prof in {"balanced_with_room_glossary", "accurate_with_regex_keep_original"}
            and fault in {"nominal_wifi_clean", "upstream_403_geo_or_stall_6s"}
        )
        or vad == "zero_bloat_vad_strict"
    ):
        lane = "dart-integration"
    elif (
        style == "custom_stroke_glow_drag_anchor"
        or sub_mode == "four_zone_mixed_split"
        or (
            layout in {"tv_1080p_dpad_overscan", "portrait_fullscreen_9_16"}
            and fault == "nominal_wifi_clean"
        )
    ):
        lane = "flutter-widget-golden"
    elif client in {"android_phone", "android_tablet", "android_tv"}:
        lane = "real-android"
    elif client == "windows_x64":
        lane = "real-windows"
    elif client == "linux_x64":
        lane = "real-linux"
    else:
        lane = "flutter-widget-golden"

    # 2. Honest Apple environment tagging:
    # Any Apple-client row requiring native macOS/iOS/iPadOS execution or Apple Translation
    # is explicitly marked `macos-runner-required`. Pure Dart / cross-platform widget golden
    # tests that do not require Apple native frameworks remain `local-runnable`.
    if is_apple and (
        mt == "apple_native_text_translator"
        or fault in {"wifi_to_cellular_roam", "thermal_or_low_ram_degrade"}
        or lane not in {"dart-integration", "flutter-widget-golden"}
    ):
        env_tag = "macos-runner-required"
    elif is_apple and lane == "flutter-widget-golden" and mt == "apple_native_text_translator":
        env_tag = "macos-runner-required"
    elif is_apple and flow in {"cold_start_browse_enter_room", "clean_exit_and_warm_resume"}:
        env_tag = "macos-runner-required"
    else:
        env_tag = "local-runnable"

    # 3. Required artifacts & metrics tailored to lane + active factors.
    artifacts: list[str] = []
    metrics: list[str] = []

    if lane == "real-android":
        artifacts.extend(["screenshot_png", "logcat_txt"])
        metrics.extend(["fatal_log_hits", "ui_renderflex_overflows"])
        if fault == "bgm_singing_silence_hallucination":
            artifacts.append("silence_wav")
            metrics.extend(["silence_false_commits", "bgm_false_positive_rate_pct"])
        elif vad in ACTIVE_VAD_MODES and asr != "asr_none_cc_or_off":
            artifacts.append("audio_wav")
            metrics.extend(["av_sync_delta_ms", "caption_pts_sync_p95_ms"])
    elif lane in {"real-windows", "real-linux"}:
        artifacts.extend(["screenshot_png", "runtime_log"])
        metrics.extend(["exit_code", "fatal_log_hits", "orphan_ffmpeg_count"])
        if fault == "bgm_singing_silence_hallucination":
            metrics.append("silence_false_commits")
    elif lane == "flutter-widget-golden":
        artifacts.extend(["command_log", "screenshot_png"])
        metrics.extend(["exit_code", "ui_renderflex_overflows"])
    elif lane == "dart-integration":
        artifacts.append("command_log")
        metrics.append("exit_code")
    else:  # native-ffi
        artifacts.extend(["command_log", "stress_report"])
        metrics.extend(["exit_code", "native_stress_failures"])

    # Factor-specific hard gate metrics.
    if fault == "midstream_vpn_node_failover" and "vpn_failover_ms" not in metrics:
        metrics.append("vpn_failover_ms")
    if flow == "direct_room_switch_epoch_fence" and "cross_room_pollution_count" not in metrics:
        metrics.append("cross_room_pollution_count")
    if flow == "record_atomic_bilingual_srt":
        if lane in {"real-android", "real-windows", "real-linux"}:
            artifacts.append("bilingual_srt")
        if "srt_alignment_p95_ms" not in metrics:
            metrics.append("srt_alignment_p95_ms")
        if "srt_first_cue_origin_drift_ms" not in metrics:
            metrics.append("srt_first_cue_origin_drift_ms")
    if (
        prof == "injection_adversarial_hy_tokens"
        and mt != "mt_off_source_only"
        and "mt_critical_errors" not in metrics
    ):
        metrics.append("mt_critical_errors")
    if (
        prof in {"balanced_with_room_glossary", "accurate_with_regex_keep_original"}
        and mt != "mt_off_source_only"
        and "mt_glossary_hit_rate_pct" not in metrics
    ):
        metrics.append("mt_glossary_hit_rate_pct")
    if flow == "danmaku_sc_high_burst_priority" and "duplicate_danmaku_commits" not in metrics:
        metrics.append("duplicate_danmaku_commits")

    # 4. Complete 12-factor deterministic command template (unique per step_id, 0 omitted factors).
    full_tuple_args = (
        f"step={step_id} client={client} platform={platform} vad={vad} asr={asr} "
        f"mt={mt} vpn={vpn} sub={sub_mode} layout={layout} style={style} "
        f"prof={prof} flow={flow} fault={fault}"
    )
    if lane == "real-android":
        cmd = f"adb logcat -c && run_android_qa_case {full_tuple_args}"
    elif lane in {"real-windows", "real-linux"}:
        bin_name = "pure_live.exe" if lane == "real-windows" else "./pure_live"
        cmd = f"launch {bin_name} --qa-case {full_tuple_args} && verify_clean_exit"
    elif lane == "flutter-widget-golden":
        defines = " ".join(
            f"--dart-define=QA_{k.upper()}={v}"
            for k, v in (
                ("step", step_id),
                ("client", client),
                ("platform", platform),
                ("vad", vad),
                ("asr", asr),
                ("mt", mt),
                ("vpn", vpn),
                ("sub", sub_mode),
                ("layout", layout),
                ("style", style),
                ("prof", prof),
                ("flow", flow),
                ("fault", fault),
            )
        )
        cmd = f"cd apps/pure_live && flutter test {defines} test/features/translate/ test/tv/"
    elif lane == "dart-integration":
        cmd = f"dart test [packages/live_core,live_translate,live_proxy] -- {full_tuple_args}"
    else:
        cmd = f"run_native_ffi_harness [purelive_llama,purelive_singbox] {full_tuple_args}"

    criteria = (
        f"Execute exact 12-factor tuple ({client}, {platform}, {vad}, {asr}, {mt}, {vpn}, "
        f"{sub_mode}, {layout}, {style}, {prof}, {flow}, {fault}); all required metrics pass "
        f"hard gates ({', '.join(metrics)}) and all artifacts verify ({', '.join(artifacts)})."
    )
    return lane, env_tag, artifacts, metrics, cmd, criteria


def _immutable_task_projection(task: Mapping[str, Any]) -> dict[str, Any]:
    """Projection hashed into `plan_digest` so NO task spec can be silently altered."""
    proj: dict[str, Any] = {
        "step_id": task["step_id"],
        "tier": task["tier"],
        "phase": task["phase"],
        "title": task["title"],
        "execution_lane": task["execution_lane"],
        "env_tag": task["env_tag"],
        "required": task["required"],
        "factors": task["factors"],
        "required_artifacts": task["required_artifacts"],
        "required_metrics": task["required_metrics"],
        "command_template": task["command_template"],
        "pass_criteria": task["pass_criteria"],
    }
    if "min_wav_duration_sec" in task:
        proj["min_wav_duration_sec"] = task["min_wav_duration_sec"]
    return proj


def _empty_execution_stub() -> dict[str, Any]:
    return {
        "status": "pending",
        "exec_seq": None,
        "executed_at_utc": None,
        "prev_receipt_hash": None,
        "receipt_hash": None,
        "command_run": "",
        "artifacts": [],
        "metrics": {},
        "notes": "",
    }


def build_canonical_plan(factors_path: Path) -> tuple[dict[str, Any], CoverageProof]:
    """Deterministically build the full PureLive QA plan & coverage proof from `factors.json`."""
    raw_bytes = factors_path.read_bytes()
    factors_sha256 = hashlib.sha256(raw_bytes).hexdigest()
    spec = json.loads(raw_bytes.decode("utf-8"))

    factor_ids = [str(f["id"]) for f in spec["factors"]]
    domains = [[str(v) for v in f["values"]] for f in spec["factors"]]
    apple_clients = frozenset(str(c) for c in spec.get("apple_clients", ()))

    engine = ConstraintEngine(factor_ids, domains, spec["constraints"])
    rows, proof = generate_ipog_covering_array(
        engine, spec.get("critical_3wise_slices", ())
    )

    if not rows or proof.total_valid_2wise_pairs == 0:
        raise RuntimeError("Generator produced an empty or unsatisfiable covering array")
    if proof.invalid_row_count != 0:
        raise RuntimeError(
            f"Generator produced {proof.invalid_row_count} constraint-violating rows"
        )
    if proof.covered_valid_2wise_pairs != proof.total_valid_2wise_pairs:
        raise RuntimeError(
            f"2-wise pair coverage incomplete: {proof.covered_valid_2wise_pairs}/{proof.total_valid_2wise_pairs}"
        )
    if proof.covered_valid_3wise_slice_tuples != proof.total_valid_3wise_slice_tuples:
        raise RuntimeError(
            f"3-wise slice coverage incomplete: {proof.covered_valid_3wise_slice_tuples}/{proof.total_valid_3wise_slice_tuples}"
        )

    tier0_tasks = build_tier0_tasks()
    tier1_tasks: list[dict[str, Any]] = []
    for idx, row in enumerate(rows, start=1):
        step_id = f"T1-{idx:04d}"
        decoded = engine.decode_row(row)
        lane, env_tag, artifacts, metrics, cmd, criteria = _classify_tier1_row(
            step_id, decoded, apple_clients
        )
        tier1_tasks.append(
            {
                "step_id": step_id,
                "tier": "tier1",
                "phase": "P7_COMBINATORIAL_MATRIX",
                "title": (
                    f"Combinatorial [{decoded['F01_client_form_factor']} | "
                    f"{decoded['F02_live_platform']} | {decoded['F04_cat2_asr_model']} | "
                    f"{decoded['F05_cat3_mt_engine']} | {decoded['F06_vpn_singbox_protocol']}]"
                ),
                "execution_lane": lane,
                "env_tag": env_tag,
                "required": True,
                "factors": decoded,
                "required_artifacts": artifacts,
                "required_metrics": metrics,
                "command_template": cmd,
                "pass_criteria": criteria,
            }
        )
    tier2_tasks = build_tier2_tasks()

    all_tasks = tier0_tasks + tier1_tasks + tier2_tasks
    hard_gates = spec["hard_gates"]
    for t in all_tasks:
        for m in t["required_metrics"]:
            if m not in hard_gates:
                raise RuntimeError(
                    f"Task {t['step_id']} requires metric {m!r} with no hard_gates definition"
                )
    immutable_payload = {
        "schema_version": spec["schema_version"],
        "generator_version": GENERATOR_VERSION,
        "project": spec["project"],
        "target_branch": spec["target_branch"],
        "canonical_android_package": spec["canonical_android_package"],
        "canonical_android_cert_sha256": spec["canonical_android_cert_sha256"],
        "singbox_version": spec["singbox_version"],
        "factors_sha256": factors_sha256,
        "phases": spec["phases"],
        "hard_gates": hard_gates,
        "tasks": [_immutable_task_projection(t) for t in all_tasks],
    }
    plan_digest = sha256_text(canonical_json(immutable_payload))

    lane_counts = Counter(t["execution_lane"] for t in all_tasks)
    tier_counts = Counter(t["tier"] for t in all_tasks)
    env_counts = Counter(t["env_tag"] for t in all_tasks)
    phase_counts = Counter(t["phase"] for t in all_tasks)

    ledger_tasks = []
    for t in all_tasks:
        entry = dict(t)
        entry["execution"] = _empty_execution_stub()
        ledger_tasks.append(entry)

    ledger: dict[str, Any] = {
        "schema_version": spec["schema_version"],
        "generator_version": GENERATOR_VERSION,
        "project": spec["project"],
        "target_branch": spec["target_branch"],
        "canonical_android_package": spec["canonical_android_package"],
        "canonical_android_cert_sha256": spec["canonical_android_cert_sha256"],
        "singbox_version": spec["singbox_version"],
        "factors_sha256": factors_sha256,
        "plan_digest": plan_digest,
        "phases": spec["phases"],
        "hard_gates": spec["hard_gates"],
        "summary": {
            "num_factors": len(factor_ids),
            "total_factor_values": sum(len(d) for d in domains),
            "num_constraints": len(spec["constraints"]),
            "cartesian_product_size": proof.cartesian_product_size,
            "total_raw_2wise_pairs": proof.total_raw_2wise_pairs,
            "total_valid_2wise_pairs": proof.total_valid_2wise_pairs,
            "covered_valid_2wise_pairs": proof.covered_valid_2wise_pairs,
            "pair_coverage_pct": proof.pair_coverage_pct,
            "total_valid_3wise_slice_tuples": proof.total_valid_3wise_slice_tuples,
            "covered_valid_3wise_slice_tuples": proof.covered_valid_3wise_slice_tuples,
            "slice_3wise_coverage_pct": proof.slice_3wise_coverage_pct,
            "tier1_rows_after_2wise": proof.row_count_after_2wise,
            "tier1_rows_final": proof.row_count_final,
            "total_tasks": len(all_tasks),
            "tier_counts": dict(sorted(tier_counts.items())),
            "phase_counts": {p: phase_counts.get(p, 0) for p in spec["phases"]},
            "lane_counts": dict(sorted(lane_counts.items())),
            "env_counts": dict(sorted(env_counts.items())),
        },
        "coverage_proof": asdict(proof),
        "receipt_chain_head": "GENESIS",
        "tasks": ledger_tasks,
    }
    return ledger, proof


def render_checklist_markdown(ledger: Mapping[str, Any]) -> str:
    """Render a weak-model-proof Markdown checklist from the generated ledger."""
    s = ledger["summary"]
    proof = ledger["coverage_proof"]
    lines: list[str] = [
        "# PureLive Exhaustive Combinatorial QA Checklist (`QA_CHECKLIST.md`)",
        "",
        "> **AUTO-GENERATED — DO NOT HAND-EDIT.**",
        f"> `factors_sha256`: `{ledger['factors_sha256']}`",
        f"> `plan_digest`: `{ledger['plan_digest']}`",
        "",
        "## 1. Mathematical Coverage Proof",
        "",
        "| Metric | Exact Proven Value |",
        "|---|---|",
        f"| 12-Factor Raw Cartesian Space | `{s['cartesian_product_size']:,}` combinations |",
        f"| Active Physical/Architecture Constraints | `{s['num_constraints']}` rules (`0` invalid rows) |",
        f"| Valid 2-Wise Pairs Covered | `{s['covered_valid_2wise_pairs']:,} / {s['total_valid_2wise_pairs']:,}` (**{s['pair_coverage_pct']:.2f}%**) |",
        f"| Critical 3-Wise Slice Tuples Covered | `{s['covered_valid_3wise_slice_tuples']:,} / {s['total_valid_3wise_slice_tuples']:,}` (**{s['slice_3wise_coverage_pct']:.2f}%**) |",
        f"| Tier-0 Mandatory Real Gate | `{s['tier_counts'].get('tier0', 0)}` tasks (`P0..P6`) |",
        f"| Tier-1 Combinatorial Covering Array | `{s['tier_counts'].get('tier1', 0)}` tasks (`{s['tier1_rows_after_2wise']}` 2-wise + `{s['tier1_rows_final'] - s['tier1_rows_after_2wise']}` 3-wise augment) |",
        f"| Tier-2 Endurance, Chaos & Metamorphic | `{s['tier_counts'].get('tier2', 0)}` tasks (`P8`) |",
        f"| Total Tracked Ledger Steps | `{s['total_tasks']:,}` (`local-runnable`: `{s['env_counts'].get('local-runnable', 0)}`, `macos-runner-required`: `{s['env_counts'].get('macos-runner-required', 0)}`) |",
        "",
        "### Critical 3-Wise Slice Breakdown",
        "",
        "| Slice ID | Factors | Covered / Valid | Coverage |",
        "|---|---|---|---|",
    ]
    for sl in proof["per_slice_stats"]:
        lines.append(
            f"| `{sl['id']}` | `{', '.join(sl['factors'])}` | "
            f"`{sl['covered_valid_triples']} / {sl['total_valid_triples']}` | **{sl['coverage_pct']:.2f}%** |"
        )

    lines.extend(
        [
            "",
            "### Execution Lane Distribution",
            "",
            "| Execution Lane | Task Count |",
            "|---|---|",
        ]
    )
    for lane, cnt in sorted(s["lane_counts"].items()):
        lines.append(f"| `{lane}` | `{cnt}` |")

    lines.extend(
        [
            "",
            "## 2. Sequential Phase Unlock Protocol",
            "",
            "Execute phases strictly in order `P0 -> P8`. Before starting phase `P(N+1)`, run:",
            "```bash",
            "python3 tools/qa_matrix/qa_gate_verifier.py --ledger qa_task_ledger.json --evidence-dir <EVIDENCE_DIR> --unlock-phase <NEXT_PHASE>",
            "```",
            "If exit code != `0` (`GATE_BLOCKED`), STOP and fix every reported `step_id` before proceeding.",
            "",
        ]
    )

    by_phase: dict[str, list[Mapping[str, Any]]] = {p: [] for p in ledger["phases"]}
    for t in ledger["tasks"]:
        by_phase[t["phase"]].append(t)

    for phase in ledger["phases"]:
        ptasks = by_phase[phase]
        lines.append(f"## Phase `{phase}` ({len(ptasks)} tasks)")
        lines.append("")
        if phase == "P7_COMBINATORIAL_MATRIX":
            lines.append(
                "| Step | Lane | Env | Client | Platform | VAD | ASR | MT | VPN | Sub | Layout | Style | Profile | Flow | Fault | Artifacts | Metrics |"
            )
            lines.append("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|")
            for t in ptasks:
                f = t["factors"]
                lines.append(
                    f"| `{t['step_id']}` | `{t['execution_lane']}` | `{t['env_tag']}` | "
                    f"`{f['F01_client_form_factor']}` | `{f['F02_live_platform']}` | "
                    f"`{f['F03_cat1_vad_mode']}` | `{f['F04_cat2_asr_model']}` | "
                    f"`{f['F05_cat3_mt_engine']}` | `{f['F06_vpn_singbox_protocol']}` | "
                    f"`{f['F07_subtitle_display_mode']}` | `{f['F08_layout_viewport']}` | "
                    f"`{f['F09_subtitle_style_profile']}` | `{f['F10_latency_and_glossary_profile']}` | "
                    f"`{f['F11_interactive_flow']}` | `{f['F12_network_fault_lifecycle']}` | "
                    f"`{','.join(t['required_artifacts'])}` | `{','.join(t['required_metrics'])}` |"
                )
        else:
            lines.append("| Step | Lane | Env | Title | Required Artifacts | Required Metrics |")
            lines.append("|---|---|---|---|---|---|")
            for t in ptasks:
                lines.append(
                    f"| `{t['step_id']}` | `{t['execution_lane']}` | `{t['env_tag']}` | "
                    f"{t['title']} | `{', '.join(t['required_artifacts'])}` | `{', '.join(t['required_metrics'])}` |"
                )
        lines.append("")

    return "\n".join(lines) + "\n"


def generate_all(
    factors_path: Path,
    ledger_out: Path,
    checklist_out: Path,
) -> tuple[dict[str, Any], CoverageProof]:
    """Generate and persist `qa_task_ledger.json` and `QA_CHECKLIST.md`."""
    ledger, proof = build_canonical_plan(factors_path)
    ledger_out.parent.mkdir(parents=True, exist_ok=True)
    checklist_out.parent.mkdir(parents=True, exist_ok=True)
    ledger_out.write_text(
        json.dumps(ledger, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
        newline="\n",
    )
    checklist_out.write_text(
        render_checklist_markdown(ledger), encoding="utf-8", newline="\n"
    )
    return ledger, proof


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Generate PureLive IPOG-C combinatorial QA ledger & checklist."
    )
    parser.add_argument(
        "--factors",
        type=Path,
        default=_HERE / "factors.json",
        help="Path to factors.json specification.",
    )
    parser.add_argument(
        "--ledger-out",
        type=Path,
        default=_HERE / "qa_task_ledger.json",
        help="Output path for qa_task_ledger.json.",
    )
    parser.add_argument(
        "--checklist-out",
        type=Path,
        default=_HERE / "QA_CHECKLIST.md",
        help="Output path for QA_CHECKLIST.md.",
    )
    args = parser.parse_args(argv)
    ledger, proof = generate_all(args.factors, args.ledger_out, args.checklist_out)
    s = ledger["summary"]
    print(f"Cartesian Space:   {s['cartesian_product_size']:,} combinations (12 factors)")
    print(
        f"2-Wise Coverage:   {proof.covered_valid_2wise_pairs:,}/{proof.total_valid_2wise_pairs:,} "
        f"({proof.pair_coverage_pct:.2f}%)"
    )
    print(
        f"3-Wise Slices:     {proof.covered_valid_3wise_slice_tuples:,}/{proof.total_valid_3wise_slice_tuples:,} "
        f"({proof.slice_3wise_coverage_pct:.2f}%)"
    )
    print(
        f"Tasks Generated:   total={s['total_tasks']} "
        f"(tier0={s['tier_counts']['tier0']}, tier1={s['tier_counts']['tier1']}, tier2={s['tier_counts']['tier2']})"
    )
    print(f"Lane Counts:       {s['lane_counts']}")
    print(f"Env Counts:        {s['env_counts']}")
    print(f"factors_sha256:    {ledger['factors_sha256']}")
    print(f"plan_digest:       {ledger['plan_digest']}")
    print(f"Ledger Written:    {args.ledger_out}")
    print(f"Checklist Written: {args.checklist_out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
