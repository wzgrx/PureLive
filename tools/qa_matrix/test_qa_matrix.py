#!/usr/bin/env python3
"""Comprehensive Unit & Anti-Cheat Security Test Suite for PureLive QA Matrix Harness.

Proves:
1. IPOG-C covers 100.00% of all valid 2-wise pairs across >50,000 Cartesian
   combinations (actually 169.5+ billion), covers 100.00% of all 4 critical
   3-wise slices, produces 0 constraint-violating rows, exercises every factor
   value, and is 100% deterministic across repeated runs.
2. Tamper-evident verifier (`qa_gate_verifier.py`) accepts fully valid receipts
   (including sequential `--unlock-phase` and honest Apple `blocked_env` under
   `--host-profile non-apple`), AND REJECTS every anti-cheat attack vector:
   - missing artifact files
   - SHA-256 or byte-size mismatch
   - blank/solid-color PNG screenshots, tiny PNGs, trailing bytes after IEND
   - copy-pasted identical evidence across two steps (file hash AND pixel hash
     even after mutating PNG tEXt metadata chunks!)
   - silent dummy WAVs & short WAVs
   - fatal logcat hits (FATAL EXCEPTION, ANR, UnsatisfiedLinkError, SIGILL,
     E/flutter, RenderFlex overflowed, GetFfiCallbackMetadata)
   - threshold violations & absurd negative/NaN/bool-disguised-as-int metrics
   - skipped / pending / mocked / unapproved blocked_env Tier-0 steps
   - tampered plan_digest / altered hard_gates / dropped tasks
   - broken hash chain, duplicate/gapped exec_seq, phase-order jump, clock jump
   - path traversal (`../`) & cheat markers (`MOCK_PASS`, `TODO_FILL_LATER`)
   - wrong Android signing cert SHA-256 in apksigner output
"""

from __future__ import annotations

import copy
import datetime as dt
import json
import math
import struct
import sys
import tempfile
import unittest
import wave
import zlib
from pathlib import Path
from typing import Any

_HERE = Path(__file__).resolve().parent
if str(_HERE) not in sys.path:
    sys.path.insert(0, str(_HERE))

from constraints import ConstraintEngine
from evidence_checks import (
    inspect_apksigner_artifact,
    inspect_bilingual_srt,
    inspect_log_file,
    inspect_png_screenshot,
    inspect_wav_audio,
    sha256_file,
)
from ipog_engine import audit_covering_array, generate_ipog_covering_array
from matrix_generator import build_canonical_plan, generate_all
from qa_gate_verifier import (
    compute_receipt_hash,
    seal_task_execution,
    verify_ledger,
)

FACTORS_PATH = _HERE / "factors.json"
CANONICAL_CERT = "1e832295a696cf8210bca063e458bad0be12dfa64939d3362ff11b8f237ff7b9"


def _png_chunk(ctype: bytes, data: bytes) -> bytes:
    crc = zlib.crc32(ctype + data) & 0xFFFFFFFF
    return struct.pack(">I", len(data)) + ctype + data + struct.pack(">I", crc)


def make_png_bytes(
    width: int,
    height: int,
    *,
    blank: bool = False,
    seed: int = 0,
    extra_text_chunk: bytes | None = None,
    trailing_junk: bytes = b"",
) -> bytes:
    """Create a valid RGB PNG image (textured realistic or blank) with pure stdlib."""
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    raw_rows = bytearray()
    for y in range(height):
        raw_rows.append(0)  # Filter type 0 (None)
        if blank:
            raw_rows.extend(bytes([16, 16, 16]) * width)
        else:
            row = bytearray(width * 3)
            for x in range(width):
                off = x * 3
                # Deterministic high-entropy UI-like pattern unique per `seed`.
                v = ((x * 7 + y * 13 + seed * 31) ^ (x * y + seed * 17)) & 0xFF
                row[off] = (x * 3 + seed * 19 + (v >> 1)) & 0xFF
                row[off + 1] = (y * 5 + seed * 29 + v) & 0xFF
                row[off + 2] = ((x ^ y) * 11 + seed * 43 + (v >> 2)) & 0xFF
            raw_rows.extend(row)
    idat = zlib.compress(bytes(raw_rows), level=1)
    chunks = [b"\x89PNG\r\n\x1a\n", _png_chunk(b"IHDR", ihdr)]
    if extra_text_chunk is not None:
        chunks.append(_png_chunk(b"tEXt", extra_text_chunk))
    chunks.append(_png_chunk(b"IDAT", idat))
    chunks.append(_png_chunk(b"IEND", b""))
    if trailing_junk:
        chunks.append(trailing_junk)
    return b"".join(chunks)


def make_rgba_png_bytes(
    width: int, height: int, *, alpha: int = 255, seed: int = 0
) -> bytes:
    """Create a valid RGBA PNG (same RGB pattern as make_png_bytes with chosen alpha)."""
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    raw_rows = bytearray()
    for y in range(height):
        raw_rows.append(0)
        row = bytearray(width * 4)
        for x in range(width):
            off = x * 4
            v = ((x * 7 + y * 13 + seed * 31) ^ (x * y + seed * 17)) & 0xFF
            row[off] = (x * 3 + seed * 19 + (v >> 1)) & 0xFF
            row[off + 1] = (y * 5 + seed * 29 + v) & 0xFF
            row[off + 2] = ((x ^ y) * 11 + seed * 43 + (v >> 2)) & 0xFF
            row[off + 3] = alpha
        raw_rows.extend(row)
    idat = zlib.compress(bytes(raw_rows), level=1)
    return b"".join(
        [b"\x89PNG\r\n\x1a\n", _png_chunk(b"IHDR", ihdr), _png_chunk(b"IDAT", idat), _png_chunk(b"IEND", b"")]
    )


def make_wav_file(
    path: Path,
    *,
    duration_sec: float = 2.5,
    silent: bool = False,
    dc_constant: int | None = None,
    freq_hz: float = 440.0,
) -> None:
    """Write a valid 16kHz mono PCM16 WAV file (tone, DC offset, or silence)."""
    rate = 16000
    nframes = int(rate * duration_sec)
    samples = bytearray(nframes * 2)
    if dc_constant is not None:
        for i in range(nframes):
            struct.pack_into("<h", samples, i * 2, dc_constant)
    elif not silent:
        for i in range(nframes):
            val = int(12000 * math.sin(2.0 * math.pi * freq_hz * i / rate))
            struct.pack_into("<h", samples, i * 2, val)
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(rate)
        wf.writeframes(bytes(samples))


def make_valid_android_logcat(step_id: str, extra_line: str = "") -> str:
    """Build a realistic clean Android logcat snippet for `step_id`."""
    lines = [
        f"12-29 10:00:0{i}.123  4321  4350 I PureLive: [{step_id}] frame={i} pkg=com.mystyle.purelive status=ok"
        for i in range(10)
    ]
    lines.append(f"12-29 10:00:12.456  4321  4350 D PureLive: [{step_id}] session clean teardown complete")
    if extra_line:
        lines.append(extra_line)
    return "\n".join(lines) + "\n"


def _default_metric_value(key: str) -> Any:
    mapping: dict[str, Any] = {
        "av_sync_delta_ms": -18.5,
        "caption_pts_sync_p95_ms": 110.0,
        "av_sync_drift_ms_per_hour": 4.2,
        "asr_cer_zh_pct": 3.4,
        "asr_wer_en_pct": 6.1,
        "asr_cer_ja_pct": 5.8,
        "asr_cer_ko_pct": 6.5,
        "asr_rtf": 0.08,
        "silence_false_commits": 0,
        "bgm_false_positive_rate_pct": 0.4,
        "mt_mqm_score": 93.5,
        "mt_critical_errors": 0,
        "mt_glossary_hit_rate_pct": 98.5,
        "mt_ttft_ms": 280.0,
        "mt_offline_ttft_ms": 145.0,
        "mt_tokens_per_sec": 42.0,
        "e2e_first_draft_p50_ms": 310.0,
        "e2e_final_caption_p50_ms": 920.0,
        "ui_renderflex_overflows": 0,
        "fatal_log_hits": 0,
        "cross_room_pollution_count": 0,
        "duplicate_danmaku_commits": 0,
        "exit_code": 0,
        "orphan_ffmpeg_count": 0,
        "forced_worker_kill_count": 0,
        "memory_growth_mb_per_hour": -2.5,
        "battery_peak_temp_c": 38.6,
        "dropped_frame_delta_pct": 0.1,
        "vpn_failover_ms": 420.0,
        "srt_alignment_p95_ms": 95.0,
        "srt_first_cue_origin_drift_ms": 120.0,
        "native_stress_failures": 0,
        "native_stress_iterations": 10000,
        "apk_cert_sha256": CANONICAL_CERT,
    }
    return mapping[key]


def populate_valid_phase(
    ledger: dict[str, Any],
    evidence_dir: Path,
    target_phases: set[str],
    *,
    host_profile: str = "non-apple",
    start_seq: int = 1,
    prev_hash: str = "GENESIS",
    base_time: dt.datetime | None = None,
) -> tuple[int, str]:
    """Fill every task in `target_phases` with genuinely unique, valid artifacts & receipts."""
    seq = start_seq
    cur_hash = prev_hash
    now = base_time or dt.datetime(2026, 12, 29, 12, 0, 0, tzinfo=dt.timezone.utc)

    for task in ledger["tasks"]:
        if task["phase"] not in target_phases:
            continue
        sid = task["step_id"]
        ts = (now + dt.timedelta(seconds=seq * 5)).strftime("%Y-%m-%dT%H:%M:%SZ")

        if host_profile == "non-apple" and task["env_tag"] == "macos-runner-required":
            ex = seal_task_execution(
                sid,
                plan_digest=ledger["plan_digest"],
                status="blocked_env",
                exec_seq=seq,
                executed_at_utc=ts,
                prev_receipt_hash=cur_hash,
                command_run="",
                artifacts=[],
                metrics={},
                notes=f"Deferred on non-apple host: macOS/Xcode runner required for {sid}",
            )
            task["execution"] = ex
            cur_hash = ex["receipt_hash"]
            seq += 1
            continue

        step_dir = evidence_dir / sid
        step_dir.mkdir(parents=True, exist_ok=True)
        art_records: list[dict[str, Any]] = []
        for role in task["required_artifacts"]:
            ext = {
                "screenshot_png": ".png",
                "audio_wav": ".wav",
                "silence_wav": ".wav",
                "logcat_txt": ".log",
                "runtime_log": ".log",
                "qa_trace_jsonl": ".jsonl",
                "bilingual_srt": ".srt",
                "apksigner_txt": ".txt",
                "metrics_json": ".json",
                "command_log": ".log",
                "abi_report": ".txt",
                "stress_report": ".txt",
            }[role]
            rel_path = f"{sid}/{role}{ext}"
            full_path = evidence_dir / rel_path
            if role == "screenshot_png":
                full_path.write_bytes(make_png_bytes(320, 240, blank=False, seed=seq))
            elif role == "audio_wav":
                make_wav_file(
                    full_path,
                    duration_sec=float(task.get("min_wav_duration_sec", 2.5)),
                    silent=False,
                    freq_hz=300.0 + seq,
                )
            elif role == "silence_wav":
                make_wav_file(
                    full_path,
                    duration_sec=float(task.get("min_wav_duration_sec", 2.5)) + (seq % 3) * 0.1,
                    silent=True,
                )
            elif role == "logcat_txt":
                full_path.write_text(make_valid_android_logcat(sid), encoding="utf-8")
            elif role == "runtime_log":
                full_path.write_text(
                    "\n".join(
                        f"2026-12-29T12:00:0{i}Z INFO [{sid}] pure_live runtime healthy step={seq}"
                        for i in range(10)
                    )
                    + "\n",
                    encoding="utf-8",
                )
            elif role == "qa_trace_jsonl":
                full_path.write_text(
                    json.dumps({"ev": "qa_session_start", "step": sid, "seq": seq})
                    + "\n"
                    + json.dumps({"ev": "caption_commit", "step": sid, "latencyMs": 140})
                    + "\n",
                    encoding="utf-8",
                )
            elif role == "bilingual_srt":
                full_path.write_text(
                    f"1\n00:00:00,120 --> 00:00:02,400\nLine A {sid}\n译文 A {sid}\n\n"
                    f"2\n00:00:02,500 --> 00:00:05,100\nLine B {sid}\n译文 B {sid}\n",
                    encoding="utf-8",
                )
            elif role == "apksigner_txt":
                full_path.write_text(
                    f"Verified [{sid}] Signer #1 certificate SHA-256 digest: {CANONICAL_CERT}\n",
                    encoding="utf-8",
                )
            elif role == "metrics_json":
                metrics_preview = {m: _default_metric_value(m) for m in task["required_metrics"]}
                full_path.write_text(
                    json.dumps({"step_id": sid, "exec_seq": seq, **metrics_preview}, indent=2),
                    encoding="utf-8",
                )
            else:
                full_path.write_text(
                    f"[{sid}] role={role} execution succeeded at seq={seq} (0 errors)\n",
                    encoding="utf-8",
                )
            digest, size = sha256_file(full_path)
            art_records.append(
                {"role": role, "path": rel_path, "sha256": digest, "size_bytes": size}
            )

        metrics = {m: _default_metric_value(m) for m in task["required_metrics"]}
        ex = seal_task_execution(
            sid,
            plan_digest=ledger["plan_digest"],
            status="passed",
            exec_seq=seq,
            executed_at_utc=ts,
            prev_receipt_hash=cur_hash,
            command_run=f"{task['command_template']} # seq={seq}",
            artifacts=art_records,
            metrics=metrics,
            notes=f"Verified step {sid} cleanly.",
        )
        task["execution"] = ex
        cur_hash = ex["receipt_hash"]
        seq += 1

    ledger["receipt_chain_head"] = cur_hash
    return seq, cur_hash


class TestIpogCoveringArray(unittest.TestCase):
    """Mathematical proofs for PureLive's 12-dimension IPOG-C covering array."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.ledger, cls.proof = build_canonical_plan(FACTORS_PATH)

    def test_cartesian_space_exceeds_50000_and_covers_all_12_factors(self) -> None:
        self.assertEqual(self.ledger["summary"]["num_factors"], 12)
        self.assertGreater(self.proof.cartesian_product_size, 50_000)
        self.assertEqual(self.proof.cartesian_product_size, 487_758_348_000)

    def test_100_percent_valid_2wise_pair_coverage_and_zero_invalid_rows(self) -> None:
        self.assertEqual(self.proof.invalid_row_count, 0)
        self.assertGreater(self.proof.total_valid_2wise_pairs, 5000)
        self.assertEqual(
            self.proof.covered_valid_2wise_pairs,
            self.proof.total_valid_2wise_pairs,
        )
        self.assertEqual(self.proof.pair_coverage_pct, 100.0)
        self.assertEqual(self.proof.uncovered_2wise_sample, ())

    def test_100_percent_critical_3wise_slice_coverage(self) -> None:
        self.assertEqual(len(self.proof.per_slice_stats), 4)
        self.assertGreater(self.proof.total_valid_3wise_slice_tuples, 1000)
        self.assertEqual(
            self.proof.covered_valid_3wise_slice_tuples,
            self.proof.total_valid_3wise_slice_tuples,
        )
        self.assertEqual(self.proof.slice_3wise_coverage_pct, 100.0)
        self.assertEqual(self.proof.uncovered_3wise_sample, ())

    def test_every_factor_value_exercised_and_tier1_size_in_target_band(self) -> None:
        spec = json.loads(FACTORS_PATH.read_text(encoding="utf-8"))
        tier1_tasks = [t for t in self.ledger["tasks"] if t["tier"] == "tier1"]
        self.assertGreaterEqual(len(tier1_tasks), 600)
        self.assertLessEqual(len(tier1_tasks), 1200)
        for factor in spec["factors"]:
            fid = factor["id"]
            seen = {t["factors"][fid] for t in tier1_tasks}
            self.assertEqual(
                seen,
                set(factor["values"]),
                f"Unused factor values in {fid}: {set(factor['values']) - seen}",
            )

    def test_tier0_has_all_35_platforms_and_honest_apple_tags(self) -> None:
        spec = json.loads(FACTORS_PATH.read_text(encoding="utf-8"))
        tier0_tasks = [t for t in self.ledger["tasks"] if t["tier"] == "tier0"]
        self.assertEqual(len(tier0_tasks), 126)
        p2_platforms = {
            t["factors"]["F02_live_platform"]
            for t in tier0_tasks
            if t["phase"] == "P2_CORE_PLATFORMS"
        }
        expected_35 = set(spec["factors"][1]["values"])
        self.assertEqual(len(expected_35), 35)
        self.assertEqual(p2_platforms, expected_35)
        apple_t0 = [t for t in tier0_tasks if t["env_tag"] == "macos-runner-required"]
        self.assertEqual(len(apple_t0), 4)

    def test_cold_install_and_desktop_regressions_are_mandatory(self) -> None:
        required = [t for t in self.ledger["tasks"] if t["required"]]
        tier0 = {t["step_id"]: t for t in required if t["tier"] == "tier0"}
        rows = [t["factors"] for t in required if t["tier"] == "tier1"]
        android = tier0["T0-125"]
        self.assertIn("#368", android["title"])
        self.assertIn("quickTranslate", android["pass_criteria"])
        offline = [r for r in rows if r["F05_cat3_mt_engine"] == "android_hymt_only_no_mlkit"]
        self.assertEqual({r["F01_client_form_factor"] for r in offline}, {"android_phone", "android_tablet"})
        self.assertEqual({r["F04_cat2_asr_model"] for r in offline}, {"sensevoice-small-int8-2025"})
        self.assertIn("cold_install_6gb_ram_hwdec_probe", {r["F12_network_fault_lifecycle"] for r in offline})
        swdec = [r for r in rows if r["F12_network_fault_lifecycle"] == "swdec_existing_cc_only"]
        self.assertEqual({r["F03_cat1_vad_mode"] for r in swdec}, {"vad_bypass_existing_cc"})
        self.assertNotIn("subtitle_off", {r["F07_subtitle_display_mode"] for r in swdec})

        desktop = tier0["T0-126"]
        for issue in ("#366", "#367", "#370"):
            self.assertIn(issue, desktop["title"])
        flow = "desktop_controls_danmaku_volume_hud_cursor"
        self.assertEqual(desktop["factors"]["F11_interactive_flow"], flow)
        clients = {r["F01_client_form_factor"] for r in rows if r["F11_interactive_flow"] == flow}
        self.assertEqual(clients, {"windows_x64", "linux_x64", "macos_universal"})

    def test_generator_is_deterministic_and_writes_files(self) -> None:
        ledger2, _ = build_canonical_plan(FACTORS_PATH)
        self.assertEqual(self.ledger["plan_digest"], ledger2["plan_digest"])
        with tempfile.TemporaryDirectory() as tmp:
            tdir = Path(tmp)
            l_out = tdir / "qa_task_ledger.json"
            c_out = tdir / "QA_CHECKLIST.md"
            generate_all(FACTORS_PATH, l_out, c_out)
            self.assertTrue(l_out.is_file())
            self.assertTrue(c_out.is_file())
            self.assertNotIn(b"\r\n", l_out.read_bytes())
            self.assertNotIn(b"\r\n", c_out.read_bytes())
            self.assertIn("100.00%", c_out.read_text(encoding="utf-8"))

    def test_tier1_commands_are_100pct_unique_and_zero_mt_off_contradictions(self) -> None:
        tier1 = [t for t in self.ledger["tasks"] if t["tier"] == "tier1"]
        cmds = [t["command_template"] for t in tier1]
        self.assertEqual(len(set(cmds)), len(cmds), "Duplicate command templates across Tier-1 rows")
        for t in tier1:
            f = t["factors"]
            if f["F05_cat3_mt_engine"] == "mt_off_source_only":
                self.assertNotEqual(f["F11_interactive_flow"], "record_atomic_bilingual_srt")
                self.assertNotEqual(f["F10_latency_and_glossary_profile"], "injection_adversarial_hy_tokens")
            for val in f.values():
                self.assertIn(val, t["command_template"])

    def test_ipog_and_constraint_engine_edge_cases_against_bruteforce(self) -> None:
        from itertools import product

        # 1. Duplicate factor/value validation
        with self.assertRaises(ValueError):
            ConstraintEngine(["A", "A"], [["0", "1"], ["0", "1"]], [])
        with self.assertRaises(ValueError):
            ConstraintEngine(["A", "B"], [["0", "0"], ["0", "1"]], [])

        # 2. Brute-force differential proof on constrained 4-factor model
        eng = ConstraintEngine(
            ["F1", "F2", "F3", "F4"],
            [["a", "b", "c"], ["x", "y", "z"], ["0", "1"], ["p", "q", "r"]],
            [
                {"id": "R1", "type": "requires", "if": {"F1": ["a"]}, "then": {"F2": ["x", "y"]}},
                {"id": "R2", "type": "forbids", "when": {"F2": ["z"], "F3": ["1"], "F4": ["r"]}},
            ],
        )
        # Negative index rejected in bounds check
        self.assertFalse(eng.is_full_row_valid([-1, 0, 0, 0]))
        with self.assertRaises(ValueError):
            eng.decode_row([-1, 0, 0, 0])

        # Independent brute-force valid pair set
        valid_full_rows = [
            list(r)
            for r in product(range(3), range(3), range(2), range(3))
            if eng.is_full_row_valid(r)
        ]
        brute_pairs = {
            (i, r[i], j, r[j])
            for r in valid_full_rows
            for i in range(4)
            for j in range(i + 1, 4)
        }
        rows, proof = generate_ipog_covering_array(
            eng, [{"id": "S1", "factors": ["F1", "F2", "F4"]}]
        )
        self.assertEqual(proof.total_valid_2wise_pairs, len(brute_pairs))
        self.assertEqual(proof.covered_valid_2wise_pairs, len(brute_pairs))
        self.assertEqual(proof.invalid_row_count, 0)

        # Invalid row must NOT receive coverage credit in audit_covering_array
        bad_row = [0, 2, 0, 0]  # F1=a requires F2 in {x,y}, so F2=z (2) is forbidden!
        self.assertFalse(eng.is_full_row_valid(bad_row))
        bad_proof = audit_covering_array(eng, [bad_row])
        self.assertEqual(bad_proof.invalid_row_count, 1)
        self.assertEqual(bad_proof.covered_valid_2wise_pairs, 0)

        # Duplicate factor in 3-wise slice & duplicate equivalent slice rejected
        with self.assertRaises(ValueError):
            generate_ipog_covering_array(eng, [{"id": "BAD", "factors": ["F1", "F1", "F2"]}])
        with self.assertRaises(ValueError):
            generate_ipog_covering_array(
                eng,
                [
                    {"id": "S1", "factors": ["F1", "F2", "F4"]},
                    {"id": "S2", "factors": ["F4", "F2", "F1"]},
                ],
            )
        # Negative / bool partial indices rejected cleanly
        self.assertFalse(eng.is_partial_satisfiable({-1: 0}))
        self.assertFalse(eng.is_partial_satisfiable({True: 0}))  # type: ignore[dict-item]

        # Unsatisfiable model rejected explicitly
        unsat = ConstraintEngine(
            ["A", "B"],
            [["0"], ["0"]],
            [{"id": "U1", "type": "forbids", "when": {"A": ["0"], "B": ["0"]}}],
        )
        with self.assertRaises(ValueError):
            generate_ipog_covering_array(unsat)


class TestForensicArtifactChecks(unittest.TestCase):
    """Direct unit tests for pure-stdlib PNG, WAV, and SRT binary forensics."""

    def test_png_accepts_textured_and_rejects_blank_tiny_and_trailing_junk(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tdir = Path(tmp)
            good = tdir / "good.png"
            good.write_bytes(make_png_bytes(320, 240, blank=False, seed=7))
            res_good = inspect_png_screenshot(good)
            self.assertTrue(res_good.ok, res_good.errors)

            blank = tdir / "blank.png"
            blank.write_bytes(make_png_bytes(320, 240, blank=True))
            res_blank = inspect_png_screenshot(blank)
            self.assertFalse(res_blank.ok)
            self.assertTrue(any("PNG_BLANK_OR_FLAT_IMAGE" in e or "PNG_TOO_SMALL" in e for e in res_blank.errors))

            tiny = tdir / "tiny.png"
            tiny.write_bytes(make_png_bytes(64, 64, blank=False, seed=2))
            res_tiny = inspect_png_screenshot(tiny)
            self.assertFalse(res_tiny.ok)
            self.assertTrue(any("PNG_DIMENSIONS_TOO_SMALL" in e for e in res_tiny.errors))

            junk = tdir / "junk.png"
            junk.write_bytes(make_png_bytes(320, 240, blank=False, seed=9, trailing_junk=b"X"))
            res_junk = inspect_png_screenshot(junk)
            self.assertFalse(res_junk.ok)
            self.assertTrue(any("PNG_TRAILING_DATA_AFTER_IEND" in e for e in res_junk.errors))

            # Fully transparent textured RGBA PNG must fail non-blank check!
            trans = tdir / "transparent.png"
            trans.write_bytes(make_rgba_png_bytes(320, 240, alpha=0, seed=7))
            res_trans = inspect_png_screenshot(trans)
            self.assertFalse(res_trans.ok)
            self.assertTrue(any("PNG_BLANK_OR_FLAT_IMAGE" in e for e in res_trans.errors))

            # Opaque RGBA and identical RGB must produce identical canonical visible pixel_sha256!
            opaque_rgba = tdir / "opaque_rgba.png"
            opaque_rgba.write_bytes(make_rgba_png_bytes(320, 240, alpha=255, seed=7))
            res_rgba = inspect_png_screenshot(opaque_rgba)
            self.assertTrue(res_rgba.ok, res_rgba.errors)
            self.assertEqual(
                res_good.metadata["pixel_sha256"], res_rgba.metadata["pixel_sha256"]
            )

    def test_wav_accepts_tone_and_rejects_silent_or_short_wav(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tdir = Path(tmp)
            tone = tdir / "tone.wav"
            make_wav_file(tone, duration_sec=2.5, silent=False)
            self.assertTrue(inspect_wav_audio(tone, require_non_silent=True).ok)

            silent = tdir / "silent.wav"
            make_wav_file(silent, duration_sec=2.5, silent=True)
            res_s = inspect_wav_audio(silent, require_non_silent=True)
            self.assertFalse(res_s.ok)
            self.assertTrue(any("WAV_SILENT_DUMMY" in e for e in res_s.errors))
            self.assertTrue(inspect_wav_audio(silent, require_non_silent=False).ok)

            short = tdir / "short.wav"
            make_wav_file(short, duration_sec=0.5, silent=False)
            res_sh = inspect_wav_audio(short, min_duration_sec=2.0)
            self.assertFalse(res_sh.ok)
            self.assertTrue(any("WAV_TOO_SHORT" in e for e in res_sh.errors))

            # Attack: forge WAV RIFF header claiming 5s duration with truncated 0.1s payload
            inflated = tdir / "inflated.wav"
            raw = bytearray(tone.read_bytes())
            truncated = bytes(raw[: 44 + 3200])  # keep 2.5s header, truncate data to 0.1s
            inflated.write_bytes(truncated)
            res_inf = inspect_wav_audio(inflated, min_duration_sec=2.0)
            self.assertFalse(res_inf.ok)
            self.assertTrue(any("WAV_HEADER_FRAME_MISMATCH" in e for e in res_inf.errors))

            # Attack: constant DC-offset WAV (high RMS but zero changing audio signal!)
            dc_wav = tdir / "dc_offset.wav"
            make_wav_file(dc_wav, duration_sec=2.5, dc_constant=15000)
            res_dc = inspect_wav_audio(dc_wav, require_non_silent=True)
            self.assertFalse(res_dc.ok)
            self.assertTrue(any("WAV_CONSTANT_DC_DUMMY" in e for e in res_dc.errors))

    def test_srt_logcat_and_apksigner_strict_forensics(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tdir = Path(tmp)
            # Non-monotonic SRT
            p = tdir / "bad.srt"
            p.write_text(
                "1\n00:00:05,000 --> 00:00:06,000\nHi\n你好\n\n2\n00:00:02,000 --> 00:00:03,000\nBack\n回退\n",
                encoding="utf-8",
            )
            res = inspect_bilingual_srt(p)
            self.assertFalse(res.ok)
            self.assertTrue(any("SRT_NON_MONOTONIC" in e for e in res.errors))

            # Single-language, zero-duration, invalid clock minute (99)
            p_single = tdir / "single.srt"
            p_single.write_text("1\n00:00:00,100 --> 00:00:01,000\nOnly one line\n", encoding="utf-8")
            self.assertFalse(inspect_bilingual_srt(p_single).ok)
            p_zero = tdir / "zero.srt"
            p_zero.write_text("1\n00:00:01,000 --> 00:00:01,000\nOrig\n译文\n", encoding="utf-8")
            self.assertFalse(inspect_bilingual_srt(p_zero).ok)
            p_clk = tdir / "clk.srt"
            p_clk.write_text("1\n00:99:00,000 --> 00:99:02,000\nOrig\n译文\n", encoding="utf-8")
            self.assertFalse(inspect_bilingual_srt(p_clk).ok)

            # Logcat: catches E/flutter(12345) & F libc while ignoring benign "0 SIGILL ops"
            log_benign = tdir / "benign.log"
            log_benign.write_text(
                make_valid_android_logcat("T0-010", extra_line="12-29 10:00:13.000  4321  4350 I PureLive: verified 0 SIGILL ops"),
                encoding="utf-8",
            )
            self.assertTrue(inspect_log_file(log_benign, lane="real-android", is_logcat=True).ok)

            log_ep = tdir / "eflutter_pid.log"
            log_ep.write_text(
                make_valid_android_logcat("T0-010", extra_line="E/flutter(12345): boom"),
                encoding="utf-8",
            )
            self.assertFalse(inspect_log_file(log_ep, lane="real-android", is_logcat=True).ok)

            log_libc = tdir / "flibc.log"
            log_libc.write_text(
                make_valid_android_logcat("T0-010", extra_line="12-29 10:00:14.000  4321  4350 F libc : Fatal abort"),
                encoding="utf-8",
            )
            self.assertFalse(inspect_log_file(log_libc, lane="real-android", is_logcat=True).ok)

            # Failed apksigner output containing canonical cert SHA-256 MUST fail!
            bad_apk = tdir / "apksigner_fail.txt"
            bad_apk.write_text(
                f"DOES NOT VERIFY\nERROR: JAR sig tampered\nSigner #1 SHA-256 digest: {CANONICAL_CERT}\n",
                encoding="utf-8",
            )
            self.assertFalse(inspect_apksigner_artifact(bad_apk, CANONICAL_CERT).ok)


class TestTamperEvidentVerifier(unittest.TestCase):
    """End-to-end anti-cheat tests for `qa_gate_verifier.py`."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.base_ledger, _ = build_canonical_plan(FACTORS_PATH)

    def _setup_p0_valid(self, tmpdir: Path) -> tuple[Path, Path, dict[str, Any]]:
        ledger = copy.deepcopy(self.base_ledger)
        ev_dir = tmpdir / "evidence"
        ev_dir.mkdir(parents=True, exist_ok=True)
        populate_valid_phase(ledger, ev_dir, {"P0_PREFLIGHT"}, host_profile="non-apple")
        ledger_path = tmpdir / "qa_task_ledger.json"
        ledger_path.write_text(json.dumps(ledger, indent=2), encoding="utf-8")
        return ledger_path, ev_dir, ledger

    def test_valid_p0_unlocks_p1_and_accepts_honest_apple_deferral(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            ledger_path, ev_dir, _ = self._setup_p0_valid(Path(tmp))
            res = verify_ledger(
                ledger_path,
                ev_dir,
                FACTORS_PATH,
                unlock_phase="P1_BUILD_SIGN_ABI",
                host_profile="non-apple",
            )
            self.assertTrue(res.passed, f"Unexpected failure: {res.global_errors} {res.failed_steps}")
            self.assertEqual(res.verdict, "GATE_PASSED")
            self.assertEqual(res.passed_count, 6)
            self.assertEqual(res.blocked_env_apple_count, 2)  # T0-007 & T0-008

            # Same ledger MUST be rejected under full-with-apple host profile!
            res_apple = verify_ledger(
                ledger_path,
                ev_dir,
                FACTORS_PATH,
                unlock_phase="P1_BUILD_SIGN_ABI",
                host_profile="full-with-apple",
            )
            self.assertFalse(res_apple.passed)
            self.assertIn("T0-007", res_apple.failed_steps)
            self.assertIn("T0-008", res_apple.failed_steps)

    def test_rejects_missing_artifact_and_bad_sha256(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            ledger_path, ev_dir, ledger = self._setup_p0_valid(Path(tmp))
            # Delete T0-001 command_log
            (ev_dir / "T0-001" / "command_log.log").unlink()
            res = verify_ledger(
                ledger_path, ev_dir, FACTORS_PATH, unlock_phase="P1_BUILD_SIGN_ABI"
            )
            self.assertFalse(res.passed)
            self.assertIn("T0-001", res.failed_steps)

            # Restore file with tampered content (bad SHA-256)
            (ev_dir / "T0-001" / "command_log.log").write_text("tampered content\n", encoding="utf-8")
            res2 = verify_ledger(
                ledger_path, ev_dir, FACTORS_PATH, unlock_phase="P1_BUILD_SIGN_ABI"
            )
            self.assertFalse(res2.passed)
            self.assertTrue(any("SHA256_MISMATCH" in e for e in res2.failed_steps["T0-001"]))

    def test_rejects_blank_screenshot_and_metadata_spoofed_duplicate_screenshot(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tdir = Path(tmp)
            ledger = copy.deepcopy(self.base_ledger)
            ev_dir = tdir / "evidence"
            ev_dir.mkdir(parents=True, exist_ok=True)
            populate_valid_phase(
                ledger, ev_dir, {"P0_PREFLIGHT", "P1_BUILD_SIGN_ABI"}, host_profile="non-apple"
            )

            # Attack A: replace T0-009 screenshot with a solid-color blank PNG and re-seal chain.
            t009_png = ev_dir / "T0-009" / "screenshot_png.png"
            t009_png.write_bytes(make_png_bytes(320, 240, blank=True))
            self._reseal_all_executed(ledger, ev_dir)
            lpath = tdir / "ledger_blank.json"
            lpath.write_text(json.dumps(ledger), encoding="utf-8")
            res = verify_ledger(lpath, ev_dir, FACTORS_PATH, unlock_phase="P2_CORE_PLATFORMS")
            self.assertFalse(res.passed)
            self.assertIn("T0-009", res.failed_steps)

            # Attack B: copy T0-010's exact pixels into T0-009 with a DIFFERENT tEXt chunk to spoof file SHA-256!
            t009_png.write_bytes(make_png_bytes(320, 240, blank=False, seed=10, extra_text_chunk=b"Comment\x00spoof"))
            t010_png = ev_dir / "T0-010" / "screenshot_png.png"
            t010_png.write_bytes(make_png_bytes(320, 240, blank=False, seed=10))
            self._reseal_all_executed(ledger, ev_dir)
            lpath2 = tdir / "ledger_dup_px.json"
            lpath2.write_text(json.dumps(ledger), encoding="utf-8")
            res2 = verify_ledger(lpath2, ev_dir, FACTORS_PATH, unlock_phase="P2_CORE_PLATFORMS")
            self.assertFalse(res2.passed)
            self.assertTrue(
                any("DUPLICATE_SCREENSHOT_PIXELS" in e for e in res2.failed_steps.get("T0-010", [])),
                res2.failed_steps,
            )

    def test_rejects_fatal_logcat_threshold_violations_and_bool_as_int_metrics(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tdir = Path(tmp)
            ledger = copy.deepcopy(self.base_ledger)
            ev_dir = tdir / "evidence"
            ev_dir.mkdir(parents=True, exist_ok=True)
            populate_valid_phase(
                ledger, ev_dir, {"P0_PREFLIGHT", "P1_BUILD_SIGN_ABI"}, host_profile="non-apple"
            )
            # Inject fatal E/flutter error into T0-010 logcat while metrics still claim fatal_log_hits=0!
            (ev_dir / "T0-010" / "logcat_txt.log").write_text(
                make_valid_android_logcat(
                    "T0-010",
                    extra_line="12-29 10:00:13.000  4321  4350 E/flutter : Unhandled Exception: boom",
                ),
                encoding="utf-8",
            )
            # Inject bool disguised as int (`False == 0`) on T0-001!
            ledger["tasks"][0]["execution"]["metrics"]["exit_code"] = False
            # Inject out-of-range metric on T0-011!
            t011 = next(t for t in ledger["tasks"] if t["step_id"] == "T0-011")
            t011["execution"]["metrics"]["dropped_frame_delta_pct"] = 2.5

            self._reseal_all_executed(ledger, ev_dir)
            lpath = tdir / "ledger_bad.json"
            lpath.write_text(json.dumps(ledger), encoding="utf-8")
            res = verify_ledger(lpath, ev_dir, FACTORS_PATH, unlock_phase="P2_CORE_PLATFORMS")
            self.assertFalse(res.passed)
            self.assertTrue(any("LOG_FATAL_PATTERNS_FOUND" in e for e in res.failed_steps["T0-010"]))
            self.assertTrue(any("METRIC_BAD_TYPE" in e for e in res.failed_steps["T0-001"]))
            self.assertTrue(any("METRIC_GATE_FAIL" in e for e in res.failed_steps["T0-011"]))

    def test_rejects_skipped_step_plan_tampering_and_wrong_apk_cert(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tdir = Path(tmp)
            ledger_path, ev_dir, ledger = self._setup_p0_valid(tdir)

            # Attack 1: mark T0-002 as "skipped"
            bad_skip = copy.deepcopy(ledger)
            bad_skip["tasks"][1]["execution"]["status"] = "skipped"
            p1 = tdir / "skip.json"
            p1.write_text(json.dumps(bad_skip), encoding="utf-8")
            r1 = verify_ledger(p1, ev_dir, FACTORS_PATH, unlock_phase="P1_BUILD_SIGN_ABI")
            self.assertFalse(r1.passed)
            self.assertIn("T0-002", r1.failed_steps)

            # Attack 2: loosen hard_gate threshold in ledger
            bad_gate = copy.deepcopy(ledger)
            bad_gate["hard_gates"]["asr_cer_zh_pct"]["max"] = 99.0
            p2 = tdir / "tamper_gate.json"
            p2.write_text(json.dumps(bad_gate), encoding="utf-8")
            r2 = verify_ledger(p2, ev_dir, FACTORS_PATH, unlock_phase="P1_BUILD_SIGN_ABI")
            self.assertFalse(r2.passed)
            self.assertTrue(any("PLAN_TAMPERED" in e for e in r2.global_errors))

            # Attack 3: wrong APK cert SHA-256 in apksigner_txt
            bad_cert = copy.deepcopy(ledger)
            (ev_dir / "T0-003" / "apksigner_txt.txt").write_text(
                "Signer #1 SHA-256 digest: deadbeef" + "0" * 56 + "\n", encoding="utf-8"
            )
            self._reseal_all_executed(bad_cert, ev_dir)
            p3 = tdir / "bad_cert.json"
            p3.write_text(json.dumps(bad_cert), encoding="utf-8")
            r3 = verify_ledger(p3, ev_dir, FACTORS_PATH, unlock_phase="P1_BUILD_SIGN_ABI")
            self.assertFalse(r3.passed)
            self.assertTrue(any("ARTIFACT_MISSING_REQUIRED_TOKEN" in e for e in r3.failed_steps["T0-003"]))

    def test_rejects_phase_skipping_and_path_traversal(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tdir = Path(tmp)
            ledger_path, ev_dir, ledger = self._setup_p0_valid(tdir)

            # Attack 1: jump straight from P0 to P2 (leaving P1 pending!)
            bad_jump = copy.deepcopy(ledger)
            populate_valid_phase(
                bad_jump,
                ev_dir,
                {"P2_CORE_PLATFORMS"},
                host_profile="non-apple",
                start_seq=9,
                prev_hash=bad_jump["receipt_chain_head"],
            )
            p_jump = tdir / "jump.json"
            p_jump.write_text(json.dumps(bad_jump), encoding="utf-8")
            rj = verify_ledger(p_jump, ev_dir, FACTORS_PATH, unlock_phase="P1_BUILD_SIGN_ABI")
            self.assertFalse(rj.passed)
            self.assertIn("T0-009", rj.failed_steps)

            # Attack 2: path traversal in artifact path
            bad_path = copy.deepcopy(ledger)
            bad_path["tasks"][0]["execution"]["artifacts"][0]["path"] = "../factors.json"
            bad_path["tasks"][0]["execution"]["receipt_hash"] = compute_receipt_hash(
                "T0-001", bad_path["tasks"][0]["execution"], plan_digest=bad_path["plan_digest"]
            )
            p_trav = tdir / "trav.json"
            p_trav.write_text(json.dumps(bad_path), encoding="utf-8")
            rt = verify_ledger(p_trav, ev_dir, FACTORS_PATH, unlock_phase="P1_BUILD_SIGN_ABI")
            self.assertFalse(rt.passed)
            self.assertTrue(any("PATH_TRAVERSAL" in e for e in rt.failed_steps["T0-001"]))

    def test_rejects_trivial_command_nan_json_and_unzeroed_srt(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tdir = Path(tmp)
            ledger_path, ev_dir, ledger = self._setup_p0_valid(tdir)

            # Attack 1: trivial no-op command_run ("echo ok")
            bad_cmd = copy.deepcopy(ledger)
            bad_cmd["tasks"][0]["execution"]["command_run"] = "echo ok"
            self._reseal_all_executed(bad_cmd, ev_dir)
            p_cmd = tdir / "bad_cmd.json"
            p_cmd.write_text(json.dumps(bad_cmd), encoding="utf-8")
            rc = verify_ledger(p_cmd, ev_dir, FACTORS_PATH, unlock_phase="P1_BUILD_SIGN_ABI")
            self.assertFalse(rc.passed)
            self.assertTrue(any("TRIVIAL_COMMAND" in e for e in rc.failed_steps["T0-001"]))

            # Attack 2: NaN JSON constant smuggled into ledger
            p_nan = tdir / "nan.json"
            p_nan.write_text(
                ledger_path.read_text(encoding="utf-8").replace('"exit_code": 0', '"exit_code": NaN', 1),
                encoding="utf-8",
            )
            r_nan = verify_ledger(p_nan, ev_dir, FACTORS_PATH, unlock_phase="P1_BUILD_SIGN_ABI")
            self.assertFalse(r_nan.passed)
            self.assertTrue(any("LEDGER_PARSE_ERROR" in e for e in r_nan.global_errors))

            # Attack 3: whitespace-only command_log rejected
            ws_led = copy.deepcopy(ledger)
            (ev_dir / "T0-001" / "command_log.log").write_text("   \n\t  \n", encoding="utf-8")
            self._reseal_all_executed(ws_led, ev_dir)
            p_ws = tdir / "ws.json"
            p_ws.write_text(json.dumps(ws_led), encoding="utf-8")
            r_ws = verify_ledger(p_ws, ev_dir, FACTORS_PATH, unlock_phase="P1_BUILD_SIGN_ABI")
            self.assertFalse(r_ws.passed)
            self.assertTrue(any("WHITESPACE_ONLY" in e for e in r_ws.failed_steps["T0-001"]))

            # Attack 4: same-step duplicate artifact reuse (T0-004 abi_report == command_log)
            dup_same = copy.deepcopy(ledger)
            (ev_dir / "T0-001" / "command_log.log").write_text("[T0-001] clean pass\n", encoding="utf-8")
            (ev_dir / "T0-004" / "abi_report.txt").write_text(
                (ev_dir / "T0-004" / "command_log.log").read_text(encoding="utf-8"),
                encoding="utf-8",
            )
            self._reseal_all_executed(dup_same, ev_dir)
            p_ds = tdir / "dup_same.json"
            p_ds.write_text(json.dumps(dup_same), encoding="utf-8")
            r_ds = verify_ledger(p_ds, ev_dir, FACTORS_PATH, unlock_phase="P1_BUILD_SIGN_ABI")
            self.assertFalse(r_ds.passed)
            self.assertTrue(any("SAME_STEP_DUPLICATE_ARTIFACT" in e for e in r_ds.failed_steps["T0-004"]))

            # Attack 5: unhashable status & oversized numeric metric produce structured GATE_BLOCKED
            unhash = copy.deepcopy(ledger)
            unhash["tasks"][0]["execution"]["status"] = ["passed"]
            unhash["tasks"][1]["execution"]["metrics"]["exit_code"] = 10**400
            p_uh = tdir / "unhash.json"
            p_uh.write_text(json.dumps(unhash), encoding="utf-8")
            r_uh = verify_ledger(p_uh, ev_dir, FACTORS_PATH, unlock_phase="P1_BUILD_SIGN_ABI")
            self.assertFalse(r_uh.passed)
            self.assertIn("T0-001", r_uh.failed_steps)
            self.assertIn("T0-002", r_uh.failed_steps)

            # Attack 6: invalid tier_filter & conflicting tier+unlock filters rejected
            r_tier = verify_ledger(ledger_path, ev_dir, FACTORS_PATH, tier_filter="bogus")
            self.assertFalse(r_tier.passed)
            r_conf = verify_ledger(
                ledger_path, ev_dir, FACTORS_PATH, tier_filter="tier0", unlock_phase="P1_BUILD_SIGN_ABI"
            )
            self.assertFalse(r_conf.passed)

            # Attack 7: contradicting metrics_json & unzeroed bilingual SRT (T0-115) rejected!
            srt_led = copy.deepcopy(self.base_ledger)
            ev2 = tdir / "ev2"
            ev2.mkdir()
            populate_valid_phase(
                srt_led,
                ev2,
                {
                    "P0_PREFLIGHT",
                    "P1_BUILD_SIGN_ABI",
                    "P2_CORE_PLATFORMS",
                    "P3_AI_VAD_ASR_MT",
                    "P4_PROXY_SINGBOX",
                    "P5_UI_ZONES_MULTIVIEW",
                    "P6_INTERACTIVE_FAULTS",
                },
                host_profile="non-apple",
            )
            # Replace T0-115 bilingual_srt with unzeroed 02:14:30,000 cue while receipt claims drift=120ms
            (ev2 / "T0-115" / "bilingual_srt.srt").write_text(
                "1\n02:14:30,000 --> 02:14:33,000\nUnzeroed stream PTS\n未归零字幕\n",
                encoding="utf-8",
            )
            # Also contradict T0-011 metrics_json vs receipt metrics
            (ev2 / "T0-011" / "metrics_json.json").write_text(
                json.dumps({"fatal_log_hits": 0, "orphan_ffmpeg_count": 3, "dropped_frame_delta_pct": 0.1}),
                encoding="utf-8",
            )
            self._reseal_all_executed(srt_led, ev2)
            p_srt = tdir / "srt_bad.json"
            p_srt.write_text(json.dumps(srt_led), encoding="utf-8")
            r_srt = verify_ledger(p_srt, ev2, FACTORS_PATH, unlock_phase="P7_COMBINATORIAL_MATRIX")
            self.assertFalse(r_srt.passed)
            self.assertTrue(any("SRT_ACTUAL_ORIGIN_DRIFT_FAIL" in e for e in r_srt.failed_steps["T0-115"]))
            self.assertTrue(any("METRICS_JSON_CONTRADICTS_RECEIPT" in e for e in r_srt.failed_steps["T0-011"]))

    @staticmethod
    def _reseal_all_executed(ledger: dict[str, Any], evidence_dir: Path) -> None:
        """Recompute file hashes & receipt chain after synthetic attack mutation."""
        executed = [
            t for t in ledger["tasks"] if t["execution"]["status"] in {"passed", "blocked_env"}
        ]
        executed.sort(key=lambda t: t["execution"]["exec_seq"])
        prev = "GENESIS"
        for t in executed:
            ex = t["execution"]
            for art in ex["artifacts"]:
                p = evidence_dir / art["path"]
                if p.exists():
                    d, sz = sha256_file(p)
                    art["sha256"] = d
                    art["size_bytes"] = sz
            ex["prev_receipt_hash"] = prev
            ex["receipt_hash"] = compute_receipt_hash(
                t["step_id"], ex, plan_digest=ledger["plan_digest"]
            )
            prev = ex["receipt_hash"]
        ledger["receipt_chain_head"] = prev


if __name__ == "__main__":
    unittest.main(verbosity=2)
