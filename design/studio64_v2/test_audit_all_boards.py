import json
from pathlib import Path
import random
import tempfile
import unittest
from unittest.mock import patch

from design.studio64_v2 import audit_all_boards as audit

Y = bytes.fromhex("ffff00ff")
D = bytes.fromhex("131722ff")
R = bytes.fromhex("b71c1cff")
W = b"\xff"*4


def image(fn):
    return b"".join(fn(x, y) for y in range(100) for x in range(100))


class BoardTests(unittest.TestCase):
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
            (studio / "assets/catalog_extensions.json").write_text(json.dumps(ext_data), encoding="utf-8")
            (studio / "frames/e--p.png").write_bytes(b"corrupt-identical")
            (studio / "frames/e--p--x.png").write_bytes(b"corrupt-identical")
            with patch.object(audit, "scan_sources", return_value=({}, {})):
                report = audit.audit(studio, 1)
            self.assertEqual(report["summary"]["corrupt_frames"], 2)
            self.assertEqual(report["summary"]["hashed_frames"], 2)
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
