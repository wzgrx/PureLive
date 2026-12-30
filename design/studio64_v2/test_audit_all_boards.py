import hashlib
from http.client import HTTPConnection
import json
from pathlib import Path
import random
import tempfile
from threading import Thread
import unittest
from unittest.mock import patch

from design.studio64_v2 import audit_all_boards as audit
from design.studio64_v2 import prepare, serve

Y = bytes.fromhex("ffff00ff")
D = bytes.fromhex("131722ff")
R = bytes.fromhex("b71c1cff")
W = b"\xff"*4


def image(fn):
    return b"".join(fn(x, y) for y in range(100) for x in range(100))


class BoardTests(unittest.TestCase):
    def test_review_archive(self):
        base = audit.read_json(audit.HERE / "assets/catalog.json")
        ext = audit.read_json(audit.HERE / "assets/catalog_extensions.json")
        meta = prepare.build_review_meta(ext)
        key = "route.Favorite--android"
        self.assertTrue(meta["native"][key].startswith("5.9 浅色"))
        self.assertRegex(meta["native_sha"][key], r"^[a-f0-9]{64}$")
        pair = meta["paired"]["route.FavoriteAreas--android"]
        self.assertEqual(set(pair), {"ref_sha", "current_sha", "baseline_sha"})
        self.assertTrue(pair["ref_sha"].startswith("a7257c65"))
        self.assertEqual(meta["compared64"]["route.VideoCatalog--android"]["sha64"],
                         meta["native_sha"]["route.VideoCatalog--android"])
        self.assertEqual(len(meta["compared64"]), 196)
        self.assertEqual(len(meta["extension_reviews"]), 511)
        self.assertEqual(meta["extension_reviews"]["proxy.hub--android--singbox"]["stage"], "singbox")
        for name, count in meta["counts"].items():
            self.assertEqual(meta["stats"][name + "_count"], len(meta[name]))
            self.assertEqual(count, len(meta[name]))
        report = audit.read_json(audit.HERE / "audit_10420_report.json")
        report["audited_extension_hashes"] = {
            key: hashlib.sha256((audit.HERE / "frames" / f"{key}.png").read_bytes()).hexdigest()
            for key in meta["extension_reviews"]
        }
        result = audit.review_archive_integrity(audit.HERE, base, ext, report)
        self.assertTrue(result["ok"], result)
        self.assertEqual(result["extension_audited_count"], 511)

    def test_extension_evidence(self):
        key = "e--p"
        ext = dict(boards=[[key, 1, 1, "", "", "stage"]],
                   entries={"e": dict(title="e", group="g", pack="p")})
        report = dict(summary=dict(frames_found=1, overflow_stripes=0, red_error_screens=0,
                                   corrupt_frames=0, missing_frames=0, missing_glyphs=0))
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            def status(evidence=None):
                return prepare.build_review_meta(ext, root, evidence, root)["extension_reviews"][key]["status"]
            path = root / f"{key}.png"
            png = audit.encode_png(1, 1, W)
            path.write_bytes(png)
            self.assertEqual(status(), "pending_audit")
            self.assertEqual(status(report), "pending_audit")
            for data in (b"", b"not a PNG"):
                path.write_bytes(data)
                report["audited_extension_hashes"] = {key: hashlib.sha256(data).hexdigest()}
                self.assertEqual(status(report), "pending_audit", data)
            report["audited_extension_hashes"] = {key: hashlib.sha256(png).hexdigest()}
            path.write_bytes(audit.encode_png(1, 1, D))
            self.assertEqual(status(report), "pending_audit")
            path.unlink()
            self.assertEqual(status(report), "pending_audit")
            path.write_bytes(png)
            self.assertEqual(status(report), "machine_audited")
            del report["summary"]["frames_found"]
            review = prepare.build_review_meta(ext, root, report, root)["extension_reviews"][key]
            self.assertIn("已通过 1 帧", review["note"])
            report["inventory"] = {"corrupt_frames": [{"key": key}]}
            self.assertEqual(status(report), "pending_audit")

    def test_raw_archive_errors(self):
        base = dict(boards=[["a"]], entries={"a": {}})
        ext = dict(boards=[])
        sha = "ab" * 32
        rows = {"observations.tsv": f"1\ta\tnote\t{sha}", "native.tsv": f"1\ta\t{sha}\tnote",
                "paired.tsv": "a" + ("\t" + sha)*3, "compared64.tsv": "a" + ("\t" + sha)*4,
                "versions.json": '{"a":{}}'}
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp) / "review"
            directory.mkdir()
            for name, row in rows.items():
                (directory / name).write_text(row, encoding="utf-8")
            self.assertTrue(audit.review_archive_integrity(Path(tmp), base, ext)["ok"])
            for name in ("paired.tsv", "compared64.tsv", "native.tsv"):
                row = rows[name]
                for bad, field in [(row.rsplit("\t", 1)[0], "malformed_rows"),
                                   (row.replace(sha, "bad"), "invalid_digests"),
                                   (row + "\n" + row, "duplicate_keys"),
                                   (row.replace("note", sha), "hash_as_notes")]:
                    if bad == row:
                        continue
                    (directory / name).write_text(bad, encoding="utf-8")
                    result = audit.review_archive_integrity(Path(tmp), base, ext)
                    self.assertFalse(result["ok"])
                    self.assertTrue(result[field])
                (directory / name).write_text(row, encoding="utf-8")

    def test_skip_invalid_notes(self):
        with tempfile.TemporaryDirectory() as tmp:
            (Path(tmp) / "native.tsv").write_text(
                "1\ta\thash\t  \n2\tb\thash\t" + "AF"*32 + "\n3\tc\thash\t说明\n", encoding="utf-8")
            meta = prepare.build_review_meta({"boards": []}, Path(tmp))
            self.assertEqual(meta["native"], {"c": "说明"})
            self.assertEqual(meta["native_sha"], {"c": "hash"})

    def test_frame_status_and_local_reviews(self):
        with tempfile.TemporaryDirectory() as tmp, serve.ReusableThreadingServer(
                (serve.HOST, 0), serve.StudioHandler) as server:
            root = Path(tmp)
            server.board_keys = serve._served_board_keys(audit.HERE / "assets")
            server.frames_dirs = [root, root / "other"]
            server.frames_dirs[1].mkdir()
            for name in ("route.Favorite--android", "proxy.hub--android", "other/proxy.hub--android", "junk"):
                (root / (name + ".png")).touch()
            (root / "proxy.hub--android--singbox.png").mkdir()
            thread = Thread(target=server.serve_forever, args=(0.01,), daemon=True)
            thread.start()
            client = HTTPConnection(*server.server_address, timeout=3)

            def request(method="GET", path="/api/reviews", body=None, status=200, headers=None):
                client.request(method, path, body, headers or {})
                response = client.getresponse()
                raw = response.read()
                self.assertEqual(response.status, status)
                if status in (200, 409):
                    return json.loads(raw)

            try:
                with patch.object(serve, "REVIEWS_FILE", root / "review/user_reviews.local.json"):
                    self.assertEqual(request(path="/api/frames-status"), {"rendered": 2, "total": 10650})
                    self.assertEqual(request(), dict(revision=0, reviews={}, notes={}))
                    data = {"reviews": {"a": "已审"}, "notes": {"a": "好"}, "updated_at": 123}
                    self.assertEqual(request("POST", body=json.dumps(dict(data, base_revision=0))),
                                     dict(ok=True, revision=1))
                    request("POST", body=json.dumps(dict(reviews={}, notes={})), status=400)
                    self.assertEqual(request(), dict(data, revision=1))
                    stale = dict(reviews={}, notes={}, base_revision=0)
                    self.assertEqual(request("POST", body=json.dumps(stale), status=409),
                                     dict(error="conflict", revision=1, reviews=data["reviews"], notes=data["notes"]))
                    for invalid in (True, -1, None, 1.0):
                        request("POST", body=json.dumps(dict(data, base_revision=invalid)), status=400)
                    request("POST", body="{", status=400)
                    request("POST", body='{"reviews":[],"notes":{}}', status=400)
                    request("POST", headers={"Content-Length": str(serve.MAX_REVIEW_BYTES+1)}, status=413)
                    request("POST", headers={"Origin": "https://example.org"}, status=403)
                    self.assertEqual(request(), dict(data, revision=1))
                    serve.REVIEWS_FILE.write_text(json.dumps(data), encoding="utf-8")
                    self.assertEqual(request(), dict(data, revision=0))
                    for revision in (0, 1):
                        self.assertEqual(request("POST", body=json.dumps(dict(data, base_revision=revision))),
                                         dict(ok=True, revision=revision+1))
            finally:
                client.close()
                server.shutdown()
                thread.join()

    def test_png(self):
        pixels = random.Random(42).randbytes(40000)
        data = audit.encode_png(100, 100, pixels)
        self.assertEqual(audit.decode_png(data), (100, 100, pixels))
        for broken in (data[1:], data[:-12], data[:40]+bytes([data[40]^1])+data[41:]):
            with self.assertRaises(ValueError):
                audit.decode_png(broken)
        self.assertFalse(audit.outlier(100, 100, pixels, len(data)))
        self.assertEqual(len(audit.outlier(100, 100, W*10000, 500)["reasons"]), 3)

    def test_filters(self):
        # First row is literal. The second has two pixels with wraparound.
        first = bytes([240, 12, 30, 255, 245, 12, 80, 255])
        second = bytes([250, 5, 20, 255, 1, 8, 60, 255])
        predictions = [bytes(8), bytes(4)+second[:4], first,
                       bytes([120, 6, 15, 127, 247, 8, 50, 255]),
                       first[:4]+bytes([250, 5, 80, 255])]
        for mode, prediction in enumerate(predictions):
            residual = bytes((a-b) % 256 for a, b in zip(second, prediction))
            raw = b"\0"+first+bytes([mode])+residual
            self.assertEqual(audit.unfilter(raw, 8, 4), first+second, mode)

    def test_stripes(self):
        for vertical in (True, False):
            pixels = image(lambda x, y: W if (x if vertical else y) > 4 else
                           Y if (x+y)%8 < 4 else D)
            self.assertTrue(audit.hazards(100, 100, pixels)[0])
        for pixels in (image(lambda x, y: Y if x < 20 and y < 20 else D),
                       image(lambda x, y: Y if x%8 < 4 else D),
                       image(lambda x, y: W if 10 < x < 90 else D)):
            self.assertIsNone(audit.hazards(100, 100, pixels)[0])

    def test_error(self):
        text = bytes([200, 185, 70, 255])
        for height, tx, hit in [(8, 4, True), (8, 50, False), (15, 50, True), (2, 1, False)]:
            pixels = image(lambda x, y: text if y == tx and 8 < x < 40 else R if y < height else W)
            self.assertEqual(bool(audit.hazards(100, 100, pixels)[1]), hit)
        pill = image(lambda x, y: R if x < 25 and y < 10 else W)
        self.assertIsNone(audit.hazards(100, 100, pill)[1])

    def test_alpha_hazards_and_outlier(self):
        # P1-3: transparent red must NOT false-positive as ErrorWidget red screen,
        # and transparent RGB noise MUST be detected as blank after compositing.
        transparent_red = bytes.fromhex("b71c1c00") * 10000
        self.assertIsNone(audit.hazards(100, 100, transparent_red)[1])
        ty, td = bytes.fromhex("ffff0000"), bytes.fromhex("13172200")
        transparent_stripes = image(lambda x, y: W if y > 4 else ty if (x + y) % 8 < 4 else td)
        self.assertIsNone(audit.hazards(100, 100, transparent_stripes)[0])
        rng = random.Random(7)
        transparent_noise = b"".join(bytes([rng.randrange(256), rng.randrange(256), rng.randrange(256), 0])
                                     for _ in range(10000))
        hit = audit.outlier(100, 100, transparent_noise, 8000)
        self.assertIsNotNone(hit)
        self.assertIn("low_luma_std", hit["reasons"])
        self.assertIn("few_colors", hit["reasons"])
        self.assertEqual(hit["unique_colors"], 1)

    def test_duplicates(self):
        groups = audit.duplicates({"a--p": "1", "a--p--b": "1", "a--q": "1",
                                   "e--p": "2", "e--p--x": "2", "e--p--y": "3"}, {"e"})
        self.assertEqual(groups["base_identical_stages"][0]["stages"], ["b", "main"])
        self.assertEqual(groups["extension_identical_stages"][0]["stages"], ["main", "x"])

    def test_real_assets(self):
        glyphs = audit.cmap(audit.HERE / "samples/NotoSansSC.ttf")
        self.assertTrue({ord("中"), ord("A")} <= glyphs)
        self.assertNotIn(0x21A9, glyphs)
        for name, counts in [("catalog", (10139, 1120)), ("catalog_extensions", (511, 51))]:
            data = audit.read_json(audit.HERE / "assets" / (name+".json"))
            self.assertEqual((len(data["boards"]), len(data["entries"])), counts)

    def test_mainline_v611(self):
        ext = audit.read_json(audit.HERE / "assets/catalog_extensions.json")
        self.assertEqual(len(ext["packs"]), 11)
        matrix = {
            "translation.pinned_settings": ("android androidDark windows", "wide_split cat1_tinyasr cloud_byok"),
            "translation.companion_host": ("windows mac android", "lan_http_warn tls_pinned_pair pairing_error_401"),
            "mini.translated_window": ("android androidDark windows", "compact_240 controls_avoid system_pip"),
            "translation.lease_isolation": ("android ipad windows", "pip_handoff cross_room_guard srt_pts_zero"),
            "system.v611_qa_matrix": ("windows android mac", "soak_telemetry fixes_16 qa_space_313b"),
        }
        entries = {k for k, v in ext["entries"].items() if v["pack"] == "mainline_v611"}
        self.assertEqual(entries, matrix.keys())
        expected = [f"{key}--{profile}{suffix}" for key, (profiles, stages) in matrix.items()
                    for profile in profiles.split() for suffix in [""] + ["--"+s for s in stages.split()]]
        self.assertCountEqual([row[0] for row in ext["boards"] if row[4] == "mainline_v611"], expected)

    def test_sources(self):
        with tempfile.TemporaryDirectory(dir=audit.HERE) as tmp:
            root = Path(tmp)
            src = root / "native/astra_ui/lib/src/studio64"
            src.mkdir(parents=True)
            (src / "ext_dispatch.dart").write_text(r"""
                String? studioSourceExt64(String id) => switch (id) {
                  'good' => 'studio64/ext_test.dart',
                  _ => null,
                };
                Widget? buildStudioExtension64(BuildContext context, SurfaceSpec64 spec) {
                  return buildExtGood(context, spec);
                }
            """, encoding="utf-8")
            (src / "ext_test.dart").write_text(r"""
                // TODO showDialog() 'missing' fontFamily: 'monospace' AstraTheme.build()
                class PanelHost64 { void call(){ showDialog(); } }
                Widget? buildExtGood(BuildContext context, SurfaceSpec64 spec) => switch (spec.id) {
                  'good' => RoomSheetTitle('good'),
                  _ => null,
                };
                Widget? buildExtDemo() => null;
                showDialog<int>(); showModalBottomSheet();
                const a = TextStyle(fontFamily: 'monospace');
                const b = TextStyle(fontFamily: 'NotoSansSC');
                final tBad = AstraTheme.build(brightness: Brightness.dark);
                final tOk = AstraTheme.build(brightness: Brightness.dark, fontFamily: 'NotoSansSC');
                var s = '''\u21A9\u{1F600}\u200B가ไทย''';
                var t = "RoomSheetTitle FIXME";
            """, encoding="utf-8")
            with patch.object(audit, "cmap", side_effect=[set(), {ord("가")}]):
                glyphs, ui = audit.scan_sources(root / "design/studio", {"good", "missing"})
            for kind in ("RoomSheetTitle", "showDialog", "TODO", "showModalBottomSheet",
                         "monospace_font_drops", "astra_theme_missing_font_family"):
                self.assertEqual(len(ui[kind]), 1, kind)
            self.assertEqual(ui["FIXME"], [])
            self.assertEqual(ui["unreferenced_extension_ids"], ["missing"])
            self.assertEqual(ui["mismatched_extension_routes"], [])
            self.assertEqual(ui["undispatched_builders"], ["buildExtDemo"])
            self.assertEqual([g["char"] for g in glyphs["missing_glyphs"]], ["↩", "😀"])
            self.assertEqual(glyphs["covered_by_hangul_fallback"][0]["char"], "가")
            self.assertEqual([g["char"] for g in glyphs["language_selector_script"]], ["ท", "ย", "ไ"])

    def test_extension_routing_consistency(self):
        # P1-1: missing dispatch route (even when string exists in another ext_*.dart),
        # mismatched builder/source map, and dispatch-only registered ID.
        with tempfile.TemporaryDirectory(dir=audit.HERE) as tmp:
            root = Path(tmp)
            src = root / "native/astra_ui/lib/src/studio64"
            src.mkdir(parents=True)
            (src / "ext_dispatch.dart").write_text(r"""
                String? studioSourceExt64(String id) => switch (id) {
                  'ok.map' || 'wrong.builder' => 'studio64/ext_a.dart',
                  'mismatch.src' => 'studio64/ext_a.dart',
                  'dispatch.only' => 'studio64/ext_dispatch.dart',
                  _ => null,
                };
                Widget? buildStudioExtension64(BuildContext context, SurfaceSpec64 spec) => switch (spec.id) {
                  'dispatch.only' => const SizedBox(),
                  'wrong.builder' => buildExtA(context, spec),
                  _ => buildExtA(context, spec) ?? buildExtB(context, spec),
                };
            """, encoding="utf-8")
            (src / "ext_a.dart").write_text(r"""
                const _aSpecs = <String, int>{'ok.map': 1};
                Widget? buildExtA(BuildContext context, SurfaceSpec64 spec) {
                  final v = _aSpecs[spec.id];
                  if (v == null) return null;
                  const navTarget = 'dropped.route';
                  return SizedBox(key: ValueKey(navTarget));
                }
            """, encoding="utf-8")
            (src / "ext_b.dart").write_text(r"""
                Widget? buildExtB(BuildContext context, SurfaceSpec64 spec) => switch (spec.id) {
                  'mismatch.src' => const SizedBox(),
                  _ => null,
                };
                Widget? buildExtUnwired(BuildContext context, SurfaceSpec64 spec) => switch (spec.id) {
                  'dropped.route' => const SizedBox(),
                  _ => null,
                };
            """, encoding="utf-8")
            ids = {"ok.map", "dispatch.only", "dropped.route", "mismatch.src", "wrong.builder"}
            with patch.object(audit, "cmap", side_effect=[set(), set()]):
                _, ui = audit.scan_sources(root / "design/studio", ids)
            self.assertNotIn("dispatch.only", ui["unreferenced_extension_ids"])
            self.assertNotIn("ok.map", ui["unreferenced_extension_ids"])
            self.assertEqual(ui["unreferenced_extension_ids"], ["dropped.route", "wrong.builder"])
            self.assertEqual(ui["undispatched_builders"], ["buildExtUnwired"])
            mismatches = "\n".join(ui["mismatched_extension_routes"])
            self.assertIn("mismatch.src", mismatches)
            self.assertIn("wrong.builder", mismatches)
            self.assertNotIn("dispatch.only", mismatches)
        # Also verify dispatch-only if-branch registration without studioSourceExt64.
        with tempfile.TemporaryDirectory(dir=audit.HERE) as tmp:
            root = Path(tmp)
            src = root / "native/astra_ui/lib/src/studio64"
            src.mkdir(parents=True)
            (src / "ext_dispatch.dart").write_text(r"""
                Widget? buildStudioExtension64(BuildContext context, SurfaceSpec64 spec) {
                  if (spec.id == 'inline.only') return const SizedBox();
                  return null;
                }
            """, encoding="utf-8")
            with patch.object(audit, "cmap", side_effect=[set(), set()]):
                _, ui = audit.scan_sources(root / "design/studio", {"inline.only"})
            self.assertEqual(ui["unreferenced_extension_ids"], [])
            self.assertEqual(ui["mismatched_extension_routes"], [])

    def test_routing_edge_cases(self):
        # Round 2 P1 edges: empty switch `_ => null`, explicit `=> null` arm before wildcard,
        # and map dispatch `{'x': null}` + `{'y': buildExtA}` tear-off.
        with tempfile.TemporaryDirectory(dir=audit.HERE) as tmp:
            root = Path(tmp)
            src = root / "native/astra_ui/lib/src/studio64"
            src.mkdir(parents=True)
            (src / "ext_dispatch.dart").write_text(r"""
                String? studioSourceExt64(String id) => switch (id) {
                  'empty.sw' => 'studio64/ext_empty.dart',
                  'blocked.arm' || 'map.ok' => 'studio64/ext_ok.dart',
                  'map.null' => 'studio64/ext_dispatch.dart',
                  _ => null,
                };
                const _routes = <String, dynamic>{'map.null': null, 'map.ok': buildExtMap};
                Widget? buildStudioExtension64(BuildContext context, SurfaceSpec64 spec) {
                  final fn = _routes[spec.id];
                  if (fn != null) return fn(context, spec);
                  return switch (spec.id) {
                    'empty.sw' => buildExtEmpty(context, spec),
                    'blocked.arm' => null,
                    _ => buildExtFallback(context, spec),
                  };
                }
            """, encoding="utf-8")
            (src / "ext_empty.dart").write_text(r"""
                Widget? buildExtEmpty(BuildContext context, SurfaceSpec64 spec) => switch (spec.id) {
                  _ => null,
                };
            """, encoding="utf-8")
            (src / "ext_ok.dart").write_text(r"""
                Widget? buildExtMap(BuildContext context, SurfaceSpec64 spec) => switch (spec.id) {
                  'map.ok' => const SizedBox(),
                  _ => null,
                };
                Widget? buildExtFallback(BuildContext context, SurfaceSpec64 spec) => switch (spec.id) {
                  'blocked.arm' => const SizedBox(),
                  _ => null,
                };
            """, encoding="utf-8")
            ids = {"empty.sw", "blocked.arm", "map.null", "map.ok"}
            with patch.object(audit, "cmap", side_effect=[set(), set()]):
                _, ui = audit.scan_sources(root / "design/studio", ids)
            self.assertEqual(ui["unreferenced_extension_ids"], ["blocked.arm", "empty.sw", "map.null"])
            self.assertEqual(ui["undispatched_builders"], [])
            self.assertTrue(any("empty.sw" in m for m in ui["mismatched_extension_routes"]))
            self.assertFalse(any("map.ok" in m for m in ui["mismatched_extension_routes"]))

    def test_corrupt_frames_excluded_from_duplicates(self):
        # P1-2: two corrupt frames with identical invalid bytes must NOT be flagged as duplicate stages.
        with tempfile.TemporaryDirectory(dir=audit.HERE) as tmp:
            studio = Path(tmp) / "design/studio"
            (studio / "frames").mkdir(parents=True)
            (studio / "assets").mkdir()
            (studio / "assets/catalog.json").write_text(json.dumps({"entries": {}, "boards": []}), encoding="utf-8")
            ext_data = {"entries": {"e": {}}, "boards": [["e--p", 100, 100], ["e--p--x", 100, 100]]}
            png = audit.encode_png(35, 35, W*1225)
            for key, size in (("e--q", 100), ("e--r", 200)):
                ext_data["boards"].append([key, size, size])
                (studio / f"frames/{key}.png").write_bytes(png)
            (studio / "assets/catalog_extensions.json").write_text(json.dumps(ext_data), encoding="utf-8")
            (studio / "frames/e--p.png").write_bytes(b"corrupt-identical")
            (studio / "frames/e--p--x.png").write_bytes(b"corrupt-identical")
            with patch.object(audit, "scan_sources", return_value=({}, {})):
                report = audit.audit(studio, 1)
            self.assertEqual(report["summary"]["corrupt_frames"], 2)
            self.assertEqual(report["summary"]["hashed_frames"], 4)
            self.assertEqual(report["audited_extension_hashes"], {"e--q": hashlib.sha256(png).hexdigest()})
            self.assertEqual(report["summary"]["identical_stage_groups_ext"], 0)
            self.assertEqual(report["summary"]["identical_stage_pairs_ext"], 0)

    def test_parallel_inventory_and_sheet(self):
        with tempfile.TemporaryDirectory(dir=audit.HERE) as tmp:
            studio = Path(tmp) / "design/studio"
            frames = studio / "frames"
            frames.mkdir(parents=True)
            assets = studio / "assets"
            assets.mkdir()
            for name, keys in [("catalog", ["a--p", "a--p--x", "a--p--y"]), ("catalog_extensions", ["e--p"])]:
                data = dict(entries={keys[0][0]: {}}, boards=[[k, 100, 100] for k in keys])
                if name == "catalog_extensions":
                    data["packs"] = [{"id": "mainline_v611"}]
                (assets / (name+".json")).write_text(json.dumps(data), encoding="utf-8")
            for key in ("a--p", "a--p--x", "orphan"):
                w = 37 if key == "a--p" or key == "a--p--x" else 35
                (frames / (key+".png")).write_bytes(audit.encode_png(w, 35, W*(35*w)))
            (frames / "e--p.png").write_bytes(b"bad")
            gaps_file = studio / "gaps.json"
            gaps_file.write_text(json.dumps({"total_gaps": 2, "gaps": [{"id": "g1"}, {"id": "g2"}]}), encoding="utf-8")
            with patch.object(audit, "scan_sources", return_value=({}, {})):
                report = audit.audit(studio, 2, studio, gaps_file)
            summary = report["summary"]
            self.assertEqual(summary["extension_packs"], 1)
            self.assertEqual(summary["blueprint_gaps"], 2)
            for field in ("missing_frames", "orphan_frames", "corrupt_frames", "identical_stage_pairs_base"):
                self.assertEqual(summary[field], 1)
            self.assertEqual(summary["hashed_frames"], 4)
            self.assertEqual(summary["dimension_mismatches"], 2)
            path = Path(report["contact_sheets"]["blank_or_tiny_outliers"][0])
            self.assertEqual(audit.decode_png(path.read_bytes())[:2], (960, 180))
