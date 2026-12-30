import hashlib
import io
import json
import tempfile
import unittest
from contextlib import redirect_stdout
from itertools import combinations, product
from pathlib import Path
from time import perf_counter

from . import check_deps as deps, generate_matrix as matrix, verify_receipts as gate


class EngineTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.file = self.root / "log"
        self.file.write_bytes(b"abc")
        self.ticket = dict(
            ticket_id="first", milestone="M3", tier="T4", priority="P0",
            required_artifacts=["log"],
            pass_predicates=dict(render_overflow=0, orphan_procs=0, wer_crashes=0,
                                 p99_frame_ms=16.6, test_ratio=1.2),
        )
        self.art = dict(name="log", path="log", bytes=3, sha256=hashlib.sha256(b"abc").hexdigest())
        self.receipt = dict(
            ticket_id="first", milestone="M3", tier="T4", status="PASSED",
            command="run", git_sha="head", exit_code=0, evidence_tags=[],
            timestamp="2026-06-04T12:00:00Z", artifacts=[self.art],
            metrics=dict(render_overflow=0, orphan_procs=0, wer_crashes=0,
                         p99_frame_ms=8.0, test_ratio=0.5, pid=4242, device_id="oneplus-13"),
        )
        self.waiver = dict(signed_by="HUMAN_MAINTAINER", reason="Device in repair")

    def cli(self, main, *args, code=0):
        with redirect_stdout(io.StringIO()) as output:
            self.assertEqual(main(list(map(str, args))) or 0, code)
        return json.loads(output.getvalue())

    def test_matrix(self):
        spec = matrix.load_spec()
        start = perf_counter()
        tickets, summary = matrix.generate_tickets(spec)
        print(f"{len(tickets)} tickets in {perf_counter()-start:.3f}s, "
              f"{summary['valid_pairs_total']} pairs, {summary['tickets_sha256']}")
        self.assertEqual(len(tickets), 32000)
        self.assertEqual(summary["total_tickets"], len(tickets))
        self.assertEqual(len({t["tuple_hash"] for t in tickets}), len(tickets))
        self.assertLess(len(json.dumps(summary, indent=2)), 20000)
        self.assertLess(matrix.SUMMARY.stat().st_size, 25000)
        self.assertEqual(json.loads(matrix.SUMMARY.read_text(encoding="utf-8")), summary)
        self.assertEqual([t["tier"] for t in summary["sample_tickets"]],
                         ["T0", "T1", "T2", "T3", "T4", "T5"])
        dims = spec["dimensions"]
        self.assertEqual(len(dims), 12)
        scenarios = spec["mainline"]["translation_descriptors"]
        self.assertTrue({"tinylid_v10_tinyasr_v10", "desktop_companion_http_lan_18765",
                         "desktop_companion_pinned_tls", "mini_overlay_pip_translated_danmaku",
                         "hymt3_30b_a3b_local_4zone"} <= scenarios.keys())
        self.assertTrue(scenarios.keys() <= set(dims["translation"]))
        self.assertNotIn("hymt_local_4zone", dims["translation"])
        for key, count in [("client", 8), ("platform", 36), ("tier", 6), ("milestone", 9)]:
            self.assertEqual(len(summary["counts_by_" + key]), count)
        # R2-2: Strict dependency-ordered milestone x tier x domain gating.
        mt = summary["milestone_tier_matrix"]
        for m in ("M0", "M1", "M2"):
            self.assertEqual(mt[m].get("T4", 0), 0)
            self.assertEqual(mt[m].get("T5", 0), 0)
        self.assertGreater(mt["M3"].get("T4", 0), 0)
        self.assertGreater(mt["M4"].get("T4", 0), 0)
        self.assertGreater(mt["M5"].get("T4", 0), 0)
        self.assertGreater(mt["M6"].get("T2", 0), 0)
        self.assertGreater(mt["M6"].get("T3", 0), 0)
        m6_clients = {t["dimensions"]["client"] for t in tickets if t["milestone"] == "M6"}
        m7_t5_p01 = {t["dimensions"]["client"] for t in tickets
                     if t["milestone"] == "M7" and t["tier"] == "T5" and t["priority"] in ("P0", "P1")}
        m8_t5_p01 = {t["dimensions"]["client"] for t in tickets
                     if t["milestone"] == "M8" and t["tier"] == "T5" and t["priority"] in ("P0", "P1")}
        self.assertEqual(m6_clients, set(dims["client"]))
        self.assertEqual(m7_t5_p01, set(dims["client"]))
        self.assertEqual(m8_t5_p01, set(dims["client"]))
        self.assertTrue(all(t["tier"] == "T0" and t["priority"] == "P0"
                            for t in tickets if t["milestone"] == "M0"))
        self.assertFalse(any(t["dimensions"]["translation"] != "off"
                             and t["milestone"] in ("M1", "M2", "M3", "M4") for t in tickets))
        self.assertFalse(any(t["dimensions"]["network_proxy"] in matrix.PROXY_NETS
                             and t["milestone"] in ("M1", "M2", "M3") for t in tickets))
        # R2-3 & R2-4 & R3: Single-source milestone predicates & T5-only soak_mem_growth_mb.
        self.assertFalse(any("test_ratio" in t["pass_predicates"]
                             for t in tickets if t["tier"] == "T5"))
        self.assertFalse(any("soak_mem_growth_mb" in t["pass_predicates"]
                             for t in tickets if t["tier"] == "T4"))
        self.assertTrue(all("unresolved_diffs" in t["pass_predicates"]
                            for t in tickets if t["tier"] == "T3"))
        self.assertTrue(any(t["pass_predicates"].get("exit_loop_runs") == 10
                            for t in tickets if t["milestone"] == "M3" and t["tier"] == "T4"))
        self.assertTrue(any(t["pass_predicates"].get("exit_loop_runs") == 30
                            for t in tickets if t["milestone"] == "M5" and t["tier"] == "T4"))
        self.assertTrue(any(t["pass_predicates"].get("exit_loop_runs") == 100
                            for t in tickets if t["milestone"] == "M7"))
        self.assertTrue(any(t["pass_predicates"].get("soak_mem_growth_mb") == 15.0
                            for t in tickets if t["milestone"] == "M7" and t["tier"] == "T5"))
        self.assertTrue(any(t["pass_predicates"].get("soak_mem_growth_mb") == 10.0
                            for t in tickets if t["milestone"] == "M8" and t["tier"] == "T5"))
        self.assertTrue(any("silence_hallucinations" in t["pass_predicates"]
                            for t in tickets if t["milestone"] == "M5" and t["tier"] == "T4"))
        # R2-6: 62/62 anchors strictly compatible; #249 strictly bound to Huya disconnect/recovery.
        anchors = spec["issue_anchors"]
        self.assertEqual(len(anchors), 62)
        covered_anchors = set()
        huya_249 = 0
        expected = set()
        for a, b in combinations(dims, 2):
            for x, y in product(dims[a], dims[b]):
                if matrix.is_valid_assignment(spec, {a: x, b: y}):
                    expected.add(((a, x), (b, y)))
        actual = set()
        digest = hashlib.sha256()
        for ticket in tickets:
            row = ticket["dimensions"]
            self.assertTrue(matrix.is_valid_assignment(spec, row))
            for issue in ticket["issue_anchors"]:
                for k, vals in anchors[issue].items():
                    self.assertIn(row[k], vals, f"{issue} incompatible with {row[k]}")
            if "#249" in ticket["issue_anchors"]:
                self.assertEqual(row["platform"], "huya")
                self.assertIn(row["network_proxy"], ("ws_exp_backoff_326", "weak_net_abr_downgrade"))
                huya_249 += 1
            covered_anchors.update(ticket["issue_anchors"])
            actual.update(combinations(row.items(), 2))
            digest.update(matrix.json_line(ticket))
        self.assertGreater(huya_249, 0)
        self.assertEqual(covered_anchors, set(anchors))
        self.assertEqual(summary["issue_anchors_covered"], len(anchors))
        self.assertEqual(expected, actual)
        self.assertEqual(summary["valid_pairs_total"], len(expected))
        self.assertEqual(summary["valid_pairs_covered"], len(actual))
        self.assertEqual(summary["pairwise_coverage_pct"], 100.0)
        self.assertEqual(digest.hexdigest(), summary["tickets_sha256"])
        del tickets
        self.assertEqual(matrix.generate_tickets(spec)[1], summary)

    def check(self, error=None, *, ticket_overrides=None, allow_any_sha=False, **changes):
        ticket = self.ticket | (ticket_overrides or {})
        result = gate.verify_receipt_for_ticket(
            ticket, self.receipt | changes,
            expected_git_sha="head", artifact_root=self.root, allow_any_sha=allow_any_sha,
        )
        self.assertEqual(result["ok"], error is None, result)
        if error:
            self.assertIn(error, result["reasons"])
        return result

    def test_identity_and_files(self):
        self.check()
        replay = self.check(allow_any_sha=True, git_sha="old")
        self.assertEqual(replay["mode"], "AUDIT_REPLAY_ONLY")
        self.assertEqual(replay["attestation_mode"], "AUDIT_REPLAY_ONLY")
        self.check("NONZERO_EXIT_CODE", exit_code=False)
        self.check("NONZERO_EXIT_CODE", exit_code=1)
        self.check("SCHEMA_INVALID", timestamp="invalid")
        self.check("TICKET_MISMATCH", milestone="M2")
        self.check("STALE_GIT_SHA", git_sha="old")
        self.check("ARTIFACT_MISSING", artifacts=[])
        self.check("ARTIFACT_SIZE_MISMATCH", artifacts=[self.art | {"bytes": 2}])
        self.check("ARTIFACT_HASH_MISMATCH", artifacts=[self.art | {"sha256": "0"*64}])
        self.check("ARTIFACT_MISSING", artifacts=[self.art | {"path": "../escape.txt"}])
        self.file.write_bytes(b"")
        self.check("ARTIFACT_EMPTY")
        self.file.unlink()
        self.check("ARTIFACT_MISSING")

    def test_runtime_and_predicates(self):
        t5_pred = dict(render_overflow=0, orphan_procs=0, wer_crashes=0,
                       crash_rate_pct=0.0, unresolved_diffs=0, p99_frame_ms=16.6)
        t5_m = dict(render_overflow=0, orphan_procs=0, wer_crashes=0, crash_rate_pct=0.0,
                    unresolved_diffs=0, p99_frame_ms=8.0, pid=4242, device_id="oneplus-13")
        # T5 must PASS without test_ratio (R2-3).
        self.check(ticket_overrides=dict(tier="T5", pass_predicates=t5_pred),
                   tier="T5", metrics=t5_m)
        # R2-5 & R3: Strict per-field typing for PID & T5 aux runtime proof.
        for bad_pid in ("N/A", 0.5, 0, -3):
            self.check("INVALID_SHORTCUT",
                       ticket_overrides=dict(tier="T5", pass_predicates=t5_pred),
                       tier="T5", metrics=t5_m | dict(pid=bad_pid))
        t5_nopid = {k: v for k, v in t5_m.items() if k != "pid"}
        for bad_aux in (dict(media_pts_ms="N/A"), dict(media_pts_ms=0.5),
                        dict(apk_sha256="not-hex"), dict(package_id="mock.app")):
            self.check("INVALID_SHORTCUT",
                       ticket_overrides=dict(tier="T5", pass_predicates=t5_pred),
                       tier="T5", metrics=t5_nopid | bad_aux)
        for good_aux in (dict(media_pts_ms=1200), dict(apk_sha256="a"*64),
                         dict(package_id="com.mystyle.purelive.astra")):
            self.check(ticket_overrides=dict(tier="T5", pass_predicates=t5_pred),
                       tier="T5", metrics=t5_nopid | good_aux)
        # T4/T5 reject shortcuts, emulator device_id, and missing process/device identity.
        for tier, base_m, t_over in (
            ("T4", self.receipt["metrics"], dict(tier="T4")),
            ("T5", t5_m, dict(tier="T5", pass_predicates=t5_pred)),
        ):
            self.check("INVALID_SHORTCUT", ticket_overrides=t_over, tier=tier,
                       command="run --mock", metrics=base_m)
            self.check("INVALID_SHORTCUT", ticket_overrides=t_over, tier=tier,
                       stdout_excerpt="STUB", metrics=base_m)
            self.check("INVALID_SHORTCUT", ticket_overrides=t_over, tier=tier,
                       notes="dry-run", metrics=base_m)
            no_id = {k: v for k, v in base_m.items() if k not in ("pid", "device_id")}
            self.check("INVALID_SHORTCUT", ticket_overrides=t_over, tier=tier, metrics=no_id)
            self.check(ticket_overrides=t_over, tier=tier, command="run mockery", metrics=base_m)
        self.check("INVALID_SHORTCUT", ticket_overrides=dict(tier="T5", pass_predicates=t5_pred),
                   tier="T5", metrics=t5_m | dict(device_id="android-emulator-5554"))
        # R2-4: T3 unresolved_diffs, M7 exit_loop_runs >= 100, M8 soak_mem_growth_mb <= 10.0.
        t3_over = dict(tier="T3", pass_predicates=dict(render_overflow=0, tofu_glyphs=0,
                                                       ssim=0.995, unresolved_diffs=0, test_ratio=1.2))
        self.check("THRESHOLD_VIOLATION", ticket_overrides=t3_over, tier="T3",
                   metrics=dict(render_overflow=0, tofu_glyphs=0, ssim=0.998, test_ratio=0.5))
        self.check("THRESHOLD_VIOLATION", ticket_overrides=t3_over, tier="T3",
                   metrics=dict(render_overflow=0, tofu_glyphs=0, ssim=0.998,
                                unresolved_diffs=1, test_ratio=0.5))
        self.check(ticket_overrides=t3_over, tier="T3",
                   metrics=dict(render_overflow=0, tofu_glyphs=0, ssim=0.998,
                                unresolved_diffs=0, test_ratio=0.5))
        # Single-source milestone exit_loop_runs (M3=10, M5=30, M7=100) & T5 soak_mem_growth_mb (M7=15, M8=10).
        m3_over = dict(milestone="M3", tier="T4",
                       pass_predicates=self.ticket["pass_predicates"] | dict(exit_loop_runs=10))
        self.check("THRESHOLD_VIOLATION", ticket_overrides=m3_over, milestone="M3",
                   metrics=self.receipt["metrics"] | dict(exit_loop_runs=9))
        self.check(ticket_overrides=m3_over, milestone="M3",
                   metrics=self.receipt["metrics"] | dict(exit_loop_runs=10))
        m5_over = dict(milestone="M5", tier="T4",
                       pass_predicates=self.ticket["pass_predicates"] | dict(exit_loop_runs=30))
        self.check("THRESHOLD_VIOLATION", ticket_overrides=m5_over, milestone="M5",
                   metrics=self.receipt["metrics"] | dict(exit_loop_runs=29))
        self.check(ticket_overrides=m5_over, milestone="M5",
                   metrics=self.receipt["metrics"] | dict(exit_loop_runs=30))
        m7_over = dict(milestone="M7", tier="T4",
                       pass_predicates=self.ticket["pass_predicates"] | dict(exit_loop_runs=100))
        self.check("THRESHOLD_VIOLATION", ticket_overrides=m7_over, milestone="M7",
                   metrics=self.receipt["metrics"] | dict(exit_loop_runs=99))
        self.check(ticket_overrides=m7_over, milestone="M7",
                   metrics=self.receipt["metrics"] | dict(exit_loop_runs=100))
        m7_soak = dict(milestone="M7", tier="T5",
                       pass_predicates=t5_pred | dict(soak_mem_growth_mb=15.0))
        self.check(ticket_overrides=m7_soak, milestone="M7", tier="T5",
                   metrics=t5_m | dict(soak_mem_growth_mb=12.0))
        self.check("THRESHOLD_VIOLATION", ticket_overrides=m7_soak, milestone="M7", tier="T5",
                   metrics=t5_m | dict(soak_mem_growth_mb=15.5))
        m8_over = dict(milestone="M8", tier="T5",
                       pass_predicates=t5_pred | dict(soak_mem_growth_mb=10.0))
        self.check("THRESHOLD_VIOLATION", ticket_overrides=m8_over, milestone="M8", tier="T5",
                   metrics=t5_m | dict(soak_mem_growth_mb=12.0))
        self.check(ticket_overrides=m8_over, milestone="M8", tier="T5",
                   metrics=t5_m | dict(soak_mem_growth_mb=4.2))
        for bad in [dict(render_overflow=1), dict(tofu_glyphs=1), dict(p99_frame_ms=17),
                    dict(refresh_hz=120, p99_frame_ms=8.4), dict(ssim=.99), dict(orphan_procs=1),
                    dict(wer_crashes=1), dict(test_ratio=1.21),
                    dict(silence_hallucinations=1), dict(ssim=float("nan"))]:
            self.check("THRESHOLD_VIOLATION", metrics=self.receipt["metrics"] | bad)

    def test_waiver_and_zero_waiver_stage(self):
        for bad in [dict(signed_by="AI"), dict(notes="Codex agent"), dict(reason="short")]:
            self.check("UNAUTHORIZED_AI_WAIVER", status="WAIVED", waiver=self.waiver | bad)
        human_ai_topic = self.waiver | {"reason": "Deferred pending physical AI NPU board"}
        result = self.check(status="WAIVED", waiver=human_ai_topic, artifacts=[])
        self.assertEqual(result["status"], "WAIVED_BY_HUMAN")
        self.check("WAIVER_FORBIDDEN_STAGE",
                   ticket_overrides={"milestone": "M0", "tier": "T0"},
                   milestone="M0", tier="T0", status="WAIVED", waiver=human_ai_topic, artifacts=[])

    def test_next_lock_and_anti_empty_guards(self):
        tickets_path = self.root / "tickets.jsonl"
        second = dict(self.ticket, ticket_id="second", priority="P1")
        last = dict(self.ticket, ticket_id="last", priority="P2")
        m0_t = dict(self.ticket, ticket_id="m0-p2", milestone="M0", tier="T0", priority="P2",
                    pass_predicates=dict(tofu_glyphs=0, test_ratio=1.2))
        all_t = [last, second, self.ticket, m0_t]
        tickets_path.write_bytes(b"".join(map(matrix.json_line, all_t)))
        t_sha = matrix.tickets_digest(all_t)
        args = ["--tickets", tickets_path, "--expected-tickets-sha", t_sha,
                "--receipts", self.root, "--expected-sha", "head"]
        select = ["--next", "--milestone", "M3", *args]
        lock = ["--check-milestone", "M3", *args]

        # R2-1: Missing summary must fail closed (never allow 1-ticket truncated JSONL).
        missing_summary = self.root / "no_summary.json"
        self.assertIn("SUMMARY_MISSING_OR_UNTRUSTED",
                      self.cli(gate.main, "--tickets", tickets_path,
                               "--summary-out", missing_summary, "--check-milestone", "M3",
                               "--receipts", self.root, "--expected-sha", "head", code=1)["reasons"])
        self.assertEqual(self.cli(matrix.main, "--next", "--milestone", "M3",
                                  "--tickets", tickets_path, "--summary-out", missing_summary,
                                  "--receipts", self.root, "--expected-sha", "head", code=1)["reason"],
                         "SUMMARY_MISSING_OR_UNTRUSTED")

        # Empty JSONL, tampered SHA, and empty milestone partition all exit 1.
        empty_path = self.root / "empty.jsonl"
        empty_path.write_text("", encoding="utf-8")
        self.assertIn("EMPTY_TICKET_SET",
                      self.cli(gate.main, "--tickets", empty_path, "--expected-tickets-sha", t_sha,
                               "--check-milestone", "M3", "--receipts", self.root,
                               "--expected-sha", "head", code=1)["reasons"])
        self.assertEqual(self.cli(matrix.main, "--next", "--milestone", "M3",
                                  "--tickets", empty_path, "--expected-tickets-sha", t_sha,
                                  "--receipts", self.root, "--expected-sha", "head", code=1)["reason"],
                         "EMPTY_TICKET_SET")
        self.assertIn("TICKETS_SHA_MISMATCH",
                      self.cli(gate.main, "--tickets", tickets_path, "--expected-tickets-sha", "0"*64,
                               "--check-milestone", "M3", "--receipts", self.root,
                               "--expected-sha", "head", code=1)["reasons"])
        self.assertIn("EMPTY_MILESTONE_PARTITION",
                      self.cli(gate.main, "--check-milestone", "M5", *args, code=1)["reasons"])
        self.assertEqual(self.cli(matrix.main, "--next", "--milestone", "M5", *args, code=1)["reason"],
                         "EMPTY_MILESTONE_PARTITION")

        # --allow-any-sha cannot unlock a milestone and reports attestation_mode=AUDIT_REPLAY_ONLY.
        replay_lock = self.cli(gate.main, *lock, "--allow-any-sha", code=1)
        self.assertEqual(replay_lock["attestation_mode"], "AUDIT_REPLAY_ONLY")
        self.assertIn("ALLOW_ANY_SHA_FORBIDDEN_FOR_UNLOCK", replay_lock["reasons"])

        # M0 checks ALL tickets (even P2) and rejects waivers.
        self.cli(gate.main, "--check-milestone", "M0", *args, code=1)
        m0_r = dict(self.receipt, ticket_id="m0-p2", milestone="M0", tier="T0",
                    metrics=dict(tofu_glyphs=0, test_ratio=0.4))
        (self.root / "m0-p2.receipt.json").write_text(json.dumps(m0_r), encoding="utf-8")
        self.cli(gate.main, "--check-milestone", "M0", *args, code=0)

        # Normal M3 lock progression & tamper detection.
        self.assertEqual(self.cli(matrix.main, *select), self.ticket)
        (self.root / "first.receipt.json").write_text(json.dumps(self.receipt), encoding="utf-8")
        self.assertEqual(self.cli(matrix.main, *select), second)
        self.assertEqual(self.cli(gate.main, *lock, code=1)["blocking"][0]["ticket_id"], "second")
        waiver = dict(self.receipt, ticket_id="second", status="WAIVED", waiver=self.waiver)
        (self.root / "second.json").write_text(json.dumps(waiver), encoding="utf-8")
        self.cli(gate.main, *lock)
        self.file.write_bytes(b"bad")
        self.assertEqual(self.cli(matrix.main, *select), self.ticket)
        self.cli(gate.main, *lock, code=1)

    def test_live(self):
        self.assertTrue(self.cli(deps.main)["ok"])
        self.assertEqual(len(deps.LEGACY_SIZE_ALLOWLIST), 60)

    def test_layers(self):
        def write(path, text):
            file = self.root / path
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_text(text)

        write("packages/pl_contracts/pubspec.yaml", "dependencies:\n  flutter:\n    sdk: flutter")
        write("native/astra_ui/lib/a.dart", "export 'package:pl_providers/a.dart';\nimport 'dart:io';")
        write("apps/client/lib/a.dart", "import '../../../design/studio64_v2/lib/main.dart';")
        write("packages/pl_net/lib/a.dart", "import 'package:pl_proxy/api.dart';\nimport 'package:rhttp/rhttp.dart';")
        write("packages/pl_proxy/lib/a.dart", "import 'package:pl_net/api.dart';")
        write("packages/pl_providers/lib/a.dart", "import 'package:pl_proxy/api.dart';")
        write("packages/pl_media/lib/a.dart", "import 'package:pl_proxy/api.dart';")
        write("packages/pl_translate/lib/a.dart",
              "import 'package:pl_media/a.dart';\nimport 'package:pl_storage/a.dart';\n"
              "import 'package:google_mlkit_translation/m.dart';")
        write("native/ort_apple/lib/a.dart", "import 'package:ort_shared/ort.dart';")
        write("native/speech_ai/lib/a.dart",
              "import 'package:pl_contracts/c.dart';\nimport 'package:ort_shared/ort.dart';")
        write("native/speech_standard/lib/a.dart",
              "import 'package:ort_shared/ort.dart';\nimport 'package:sherpa_onnx/s.dart';")
        write("packages/pl_storage/lib/new.dart", "// import 'package:pl_proxy/a.dart';\n"*805)
        report = self.cli(deps.main, "--root", self.root, code=1)
        errors = report["violations"]
        got = {(e["module"], e["dependency"]) for e in errors if e["code"] == "FORBIDDEN_DEPENDENCY"}
        self.assertEqual(got, {
            ("pl_contracts", "flutter"), ("purelive_astra_ui", "pl_providers"),
            ("purelive_astra_ui", "dart:io"), ("purelive_client", "purelive_studio64_v2"),
            ("pl_net", "pl_proxy"), ("pl_net", "rhttp"),
            ("pl_providers", "pl_proxy"), ("pl_media", "pl_proxy"),
            ("pl_translate", "pl_media"), ("pl_translate", "pl_storage"),
            ("pl_translate", "google_mlkit_translation"),
            ("speech_standard", "ort_shared"), ("speech_standard", "sherpa_onnx"),
        })
        self.assertEqual(len(deps.PATHS), 15)
        self.assertIn("DEPENDENCY_CYCLE", [e["code"] for e in errors])
        self.assertIn("FILE_TOO_LARGE", [e["code"] for e in errors])
