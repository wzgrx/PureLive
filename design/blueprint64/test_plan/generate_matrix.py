"""Deterministic PureLive test planning. All constraints are client-conditioned."""
import argparse
from collections import Counter, defaultdict
from hashlib import sha256
from itertools import combinations, product
import json
from pathlib import Path
from random import Random

HERE = Path(__file__).resolve().parent
SPEC = HERE / "matrix_spec.json"
SUMMARY = HERE / "matrix_summary.json"


def load_spec(spec_path=SPEC):
    return json.loads(Path(spec_path).read_text(encoding="utf-8"))


def is_valid_assignment(spec, partial_or_full):
    dims = spec["dimensions"]
    if any(v not in dims.get(k, ()) for k, v in partial_or_full.items()):
        return False
    for client in dims["client"]:
        if partial_or_full.get("client", client) != client:
            continue
        for rule in spec["constraints"]:
            if client not in rule["if"]["client"]:
                continue
            if any(k in partial_or_full and partial_or_full[k] not in vals
                   for k, vals in rule.get("require", {}).items()):
                break
            if any(partial_or_full.get(k) in vals for k, vals in rule.get("forbid", {}).items()):
                break
        else:
            return True
    return False


def _build_rows(spec):
    rng = Random(spec["seed"])
    dims = spec["dimensions"]
    names = tuple(dims)
    domains = {
        c: {k: [v for v in vals if is_valid_assignment(spec, {"client": c, k: v})]
            for k, vals in dims.items() if k != "client"}
        for c in dims["client"]
    }
    for c, domain in domains.items():
        domain["client"] = [c]
    # A pair can be extended iff it shares a client. Keep witnesses in spec order.
    witnesses = defaultdict(list)
    for c, domain in domains.items():
        for a, b in combinations(names, 2):
            for x, y in product(domain[a], domain[b]):
                witnesses[a, x, b, y].append(c)
    rows = {}

    def add(c, fixed, label):
        domain = domains[c]
        row = tuple(fixed[k] if k in fixed else rng.choice(domain[k]) for k in names)
        rows.setdefault(row, label)
        return row

    uncovered = set(witnesses)
    pairs = list(witnesses)
    rng.shuffle(pairs)
    for pair in pairs:
        if pair not in uncovered:
            continue
        a, x, b, y = pair
        fixed = {a: x, b: y}
        c = rng.choice(witnesses[pair])
        # Greedily retain the completion that covers the most outstanding pairs.
        candidates = []
        for _ in range(4):
            row = tuple(fixed[k] if k in fixed else rng.choice(domains[c][k]) for k in names)
            hits = {(i, u, j, v) for (i, u), (j, v) in combinations(zip(names, row), 2)
                    if (i, u, j, v) in uncovered}
            candidates.append((row, hits))
        row, hits = max(candidates, key=lambda item: len(item[1]))
        rows[row] = "pairwise"
        uncovered.difference_update(hits)
    if uncovered:
        raise RuntimeError("pair cover incomplete")

    profiles = [
        ("domestic_direct", "flv_low_latency", "danmaku_normal_48msg"),
        ("loopback_singbox_tun_free", "hls_fmp4", "badges_7tv_wide_274"),
        ("vpn_failover_auto", "dash_av1", "sc_7tier_multicurrency_341"),
        ("ws_exp_backoff_326", "libmpv_hwdec", "danmaku_storm_500msg_355"),
        ("weak_net_abr_downgrade", "libmpv_swdec", "gift_3tier_merge_combo"),
        ("agegate_risk_343_228", "vod_rewind_215_360", "vod_timestamp_seek"),
    ]
    for c, domain in domains.items():
        # Pin translation='off' on provider/proxy hotspot rows to preserve M1..M4 purity.
        for platform, (net, media, chat) in product(dims["platform"], profiles):
            add(c, dict(platform=platform, network_proxy=net, media_playback=media,
                        chat_format=chat, translation="off"), "platform_profiles")
        if c == "android_tv_firetv":
            keys = ("viewport", "appearance", "input_modality", "zones_custom", "media_playback")
            for values in product(*(domain[k] for k in keys)):
                add(c, dict(zip(keys, values)), "tv_focus")
        else:
            for view, look, chat, zone in product(domain["viewport"], dims["appearance"],
                                                  [dims["chat_format"][i] for i in (1, 2, 8, 9)],
                                                  dims["zones_custom"]):
                add(c, dict(viewport=view, appearance=look, chat_format=chat,
                            zones_custom=zone), "layout_stress")
        for tr, fault, life in product(domain["translation"], domain["fault_concurrency"],
                                       domain["lifecycle"]):
            add(c, dict(translation=tr, fault_concurrency=fault, lifecycle=life), "resilience")

    # Each round visits each feasible platform/network/media triple exactly once.
    triples = list(product(dims["platform"], dims["network_proxy"], dims["media_playback"]))
    target = spec["target_min_tickets"]
    while len(rows) < target:
        rng.shuffle(triples)
        for platform, net, media in triples:
            clients = witnesses["platform", platform, "media_playback", media]
            add(rng.choice(clients), dict(platform=platform, network_proxy=net,
                                         media_playback=media), "three_way")
            if len(rows) >= target:
                break
    return rows, len(witnesses), len(witnesses) - len(uncovered)


def canonical(obj):
    return json.dumps(obj, sort_keys=True, separators=(",", ":")).encode("utf-8")


def json_line(ticket):
    return canonical(ticket) + b"\n"


def tickets_digest(tickets):
    digest = sha256()
    for ticket in tickets:
        digest.update(json_line(ticket))
    return digest.hexdigest()


ROLES = {
    "T0": ["dependency_graph", "analyzer_log", "cmap_report"],
    "T1": ["test_report", "fixture_coverage"],
    "T2": ["widget_report"],
    "T3": ["screenshot", "visual_diff"],
    "T4": ["runtime_metrics", "frame_capture", "process_snapshot"],
    "T5": ["device_log", "soak_trace", "screenshot"],
}
PROXY_NETS = {"loopback_singbox_tun_free", "vpn_failover_auto", "proxy_3stage_speedtest"}
EXIT_LIFE = {"wm_close_endsession_exit0", "route_push_pop_leak", "app_background_occlusion_58"}
SOAK_LIFE = {"soak_2h_mem_drift", "sig_upgrade_guard_361"}
EXIT_LOOP_MIN = {"M3": 10, "M4": 10, "M5": 30, "M6": 30, "M7": 100, "M8": 100}
SOAK_MEM_MAX = {"M7": 15.0, "M8": 10.0}


def _classify(hotspot, dims, h_stage, h_tier):
    """Strict dependency-ordered milestone/tier routing (zero M0..M4 inversion)."""
    has_tr = dims["translation"] != "off"
    has_proxy = dims["network_proxy"] in PROXY_NETS
    life = dims["lifecycle"]

    if hotspot == "pairwise":
        if h_stage % 3 == 0:
            return "M0", "T0"
        if not has_tr and not has_proxy:
            return (("M1", "T1"), ("M2", "T1"))[h_stage % 2]
        if not has_tr:
            return "M4", ("T1", "T2")[h_tier % 2]
        return "M5", ("T1", "T2")[h_tier % 2]

    if hotspot in ("layout_stress", "tv_focus"):
        if h_stage % 2 == 0:
            return "M6", ("T2", "T3")[h_tier % 2]
        return "M7", ("T2", "T3", "T4", "T5")[h_tier % 4]

    if hotspot == "platform_profiles":
        # translation is pinned to 'off' here; separate proxy (M4) from M1/M2/M3.
        if has_proxy:
            return "M4", ("T1", "T2", "T3", "T4")[h_tier % 4]
        slot = h_stage % 4
        if slot == 0:
            return "M1", ("T1", "T2")[h_tier % 2]
        if slot in (1, 2):
            return "M2", ("T1", "T2")[h_tier % 2]
        return "M3", ("T1", "T2", "T3", "T4")[h_tier % 4]

    if hotspot == "resilience":
        if life == "soak_2h_mem_drift" or (life in SOAK_LIFE and h_stage % 2 == 0):
            return "M8", ("T4", "T5")[h_tier % 2]
        if life in EXIT_LIFE and h_stage % 2 == 0:
            return "M7", ("T4", "T5")[h_tier % 2]
        if has_tr and h_stage % 3 == 0:
            return "M5", ("T1", "T2", "T3", "T4")[h_tier % 4]
        if h_stage % 2 == 0:
            return "M7", ("T4", "T5")[h_tier % 2]
        return "M8", ("T4", "T5")[h_tier % 2]

    # three_way stratified routing strictly honoring M1..M8 dependency order.
    if has_tr:
        if life == "soak_2h_mem_drift" or (life in SOAK_LIFE and h_stage % 3 == 0):
            return "M8", ("T4", "T5")[h_tier % 2]
        slot = h_stage % 5
        if slot in (0, 1):
            return "M5", ("T1", "T2", "T3", "T4")[h_tier % 4]
        if slot in (2, 3):
            return "M7", ("T4", "T5")[h_tier % 2]
        return "M8", ("T4", "T5")[h_tier % 2]

    if has_proxy:
        slot = h_stage % 4
        if slot in (0, 1):
            return "M4", ("T1", "T2", "T3", "T4")[h_tier % 4]
        if slot == 2:
            return "M7", ("T4", "T5")[h_tier % 2]
        return "M8", ("T4", "T5")[h_tier % 2]

    # Pure non-translation, non-proxy rows distribute across M1/M2/M3/M7/M8.
    slot = h_stage % 6
    if slot == 0:
        return "M1", ("T1", "T2")[h_tier % 2]
    if slot in (1, 2):
        return "M2", ("T1", "T2")[h_tier % 2]
    if slot in (3, 4):
        return "M3", ("T1", "T2", "T3", "T4")[h_tier % 4]
    return "M7", ("T4", "T5")[h_tier % 2]


def _match_anchors(dims, anchor_rules):
    matched = []
    for issue, rule in anchor_rules.items():
        if all(dims.get(k) in vals for k, vals in rule.items()):
            matched.append(issue)
    return matched


def _predicates_for(milestone, tier, dims):
    limits = {}
    if tier in ("T0", "T1", "T2", "T3", "T4"):
        limits["test_ratio"] = 1.2
    if tier in ("T0", "T2", "T3"):
        limits["tofu_glyphs"] = 0
    if tier >= "T2":
        limits["render_overflow"] = 0
    if tier == "T3":
        limits.update(ssim=0.995, unresolved_diffs=0)
    if tier >= "T4":
        limits.update(orphan_procs=0, wer_crashes=0, p99_frame_ms=16.6)
        if dims.get("translation") != "off":
            limits["silence_hallucinations"] = 0
        if dims.get("lifecycle") in EXIT_LIFE and milestone in EXIT_LOOP_MIN:
            limits["exit_loop_runs"] = EXIT_LOOP_MIN[milestone]
    if tier == "T5":
        limits.update(crash_rate_pct=0.0, unresolved_diffs=0)
        if milestone == "M8" or dims.get("lifecycle") == "soak_2h_mem_drift":
            limits["soak_mem_growth_mb"] = SOAK_MEM_MAX.get(milestone, 10.0)
    return limits


def generate_tickets(spec):
    rows, total, covered = _build_rows(spec)
    tickets, samples = [], {}
    digest = sha256()
    anchor_rules = spec["issue_anchors"]
    covered_anchors = set()
    counts = {k: Counter() for k in ("tier", "milestone", "priority", "client", "platform", "hotspot")}
    mt_counts = defaultdict(Counter)
    m_clients = defaultdict(set)
    m7_t5_p01_clients = set()
    m8_t5_p01_clients = set()
    m7_exit_loop_count = 0
    m8_soak_count = 0

    for index, row in enumerate(sorted(rows), 1):
        dims = dict(zip(spec["dimensions"], row))
        hotspot = rows[row]
        raw_hash = sha256(canonical(dims)).hexdigest()
        tuple_hash = raw_hash[:16]
        h_stage = int(raw_hash[0:8], 16)
        h_tier = int(raw_hash[8:16], 16)
        h_prio = int(raw_hash[16:24], 16)
        milestone, tier = _classify(hotspot, dims, h_stage, h_tier)
        if milestone == "M0" or tier == "T0":
            priority = "P0"
        else:
            p_slot = h_prio % 10
            priority = "P0" if p_slot < 3 else ("P1" if p_slot < 8 else "P2")
        ticket_id = f"PL64-{milestone}-{tier}-{index:06d}"
        issues = _match_anchors(dims, anchor_rules)
        covered_anchors.update(issues)
        limits = _predicates_for(milestone, tier, dims)
        ticket = dict(
            ticket_id=ticket_id, tuple_hash=tuple_hash, tier=tier, milestone=milestone,
            priority=priority, hotspot=hotspot, dimensions=dims, issue_anchors=issues,
            required_artifacts=ROLES[tier].copy(), pass_predicates=limits,
            verify_command_template=(
                "python -B -X utf8 design/blueprint64/test_plan/verify_receipts.py "
                f"--tickets {{tickets}} --receipt {{receipts}}/{ticket_id}.receipt.json "
                "--artifact-root {artifact_root}"),
        )
        digest.update(json_line(ticket))
        tickets.append(ticket)
        samples.setdefault(tier, ticket)
        mt_counts[milestone][tier] += 1
        m_clients[milestone].add(dims["client"])
        if milestone == "M7" and tier == "T5" and priority in ("P0", "P1"):
            m7_t5_p01_clients.add(dims["client"])
        if milestone == "M8" and tier == "T5" and priority in ("P0", "P1"):
            m8_t5_p01_clients.add(dims["client"])
        if milestone == "M7" and "exit_loop_runs" in limits:
            m7_exit_loop_count += 1
        if milestone == "M8" and "soak_mem_growth_mb" in limits:
            m8_soak_count += 1
        for k, counter in counts.items():
            counter[dims[k] if k in dims else ticket[k]] += 1

    # Hard architectural & dependency-order invariants.
    all_clients = set(spec["dimensions"]["client"])
    missing_anchors = sorted(set(anchor_rules) - covered_anchors)
    if missing_anchors:
        raise RuntimeError(f"uncovered issue anchors: {missing_anchors}")
    if any(mt_counts[m]["T4"] or mt_counts[m]["T5"] for m in ("M0", "M1", "M2")):
        raise RuntimeError("dependency inversion: T4/T5 found in M0..M2")
    if any(t["dimensions"]["translation"] != "off" and t["milestone"] in ("M1", "M2", "M3", "M4")
           for t in tickets):
        raise RuntimeError("dependency inversion: translation ticket before M5")
    if any(t["dimensions"]["network_proxy"] in PROXY_NETS and t["milestone"] in ("M1", "M2", "M3")
           for t in tickets):
        raise RuntimeError("dependency inversion: proxy runtime ticket before M4")
    if mt_counts["M3"]["T4"] == 0 or mt_counts["M4"]["T4"] == 0 or mt_counts["M5"]["T4"] == 0:
        raise RuntimeError("M3/M4/M5 missing T4 runtime tickets")
    if mt_counts["M6"]["T2"] == 0 or mt_counts["M6"]["T3"] == 0 or m_clients["M6"] != all_clients:
        raise RuntimeError("M6 missing T2/T3 or client coverage")
    if m7_t5_p01_clients != all_clients or m8_t5_p01_clients != all_clients:
        raise RuntimeError("M7/M8 missing P0/P1 T5 coverage across all 8 clients")
    if m7_exit_loop_count == 0 or m8_soak_count == 0:
        raise RuntimeError("M7 exit_loop_runs or M8 soak_mem_growth_mb tickets missing")

    summary = dict(
        schema=spec["schema"], seed=spec["seed"], total_tickets=len(tickets),
        unique_tuples=len(rows), valid_pairs_total=total, valid_pairs_covered=covered,
        pairwise_coverage_pct=100.0 * covered / total,
        issue_anchors_total=len(anchor_rules), issue_anchors_covered=len(covered_anchors),
        tickets_sha256=digest.hexdigest(),
        milestone_tier_matrix={m: dict(sorted(mt_counts[m].items())) for m in sorted(mt_counts)},
        sample_tickets=[samples[k] for k in ("T0", "T1", "T2", "T3", "T4", "T5")],
    )
    summary.update({f"counts_by_{k}": dict(sorted(v.items())) for k, v in counts.items()})
    return tickets, summary


def default_expected_tickets_sha(summary_path=SUMMARY):
    path = Path(summary_path)
    if not path.is_file():
        raise ValueError("SUMMARY_MISSING_OR_UNTRUSTED")
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        raise ValueError("SUMMARY_MISSING_OR_UNTRUSTED") from exc
    sha = data.get("tickets_sha256")
    if not isinstance(sha, str) or len(sha.strip()) != 64:
        raise ValueError("SUMMARY_MISSING_OR_UNTRUSTED")
    return sha.strip().lower()


def read_tickets(path, spec_path=SPEC, *, expected_tickets_sha=None):
    if path is None:
        tickets = generate_tickets(load_spec(spec_path))[0]
    else:
        with Path(path).open(encoding="utf-8") as stream:
            tickets = [json.loads(line) for line in stream if line.strip()]
    if not tickets:
        raise ValueError("EMPTY_TICKET_SET")
    if expected_tickets_sha is not None:
        if not isinstance(expected_tickets_sha, str) or not expected_tickets_sha.strip():
            raise ValueError("TICKETS_SHA_MISMATCH")
        if tickets_digest(tickets) != expected_tickets_sha.strip().lower():
            raise ValueError("TICKETS_SHA_MISMATCH")
    return tickets


def next_ticket(args):
    if __package__:
        from . import verify_receipts as gate
    else:
        import verify_receipts as gate
    try:
        expected_sha = args.expected_tickets_sha
        if expected_sha is None and args.tickets is not None:
            expected_sha = default_expected_tickets_sha(args.summary_out)
        tickets = read_tickets(args.tickets, args.spec, expected_tickets_sha=expected_sha)
    except (OSError, ValueError) as exc:
        reason = str(exc) if str(exc) in (
            "EMPTY_TICKET_SET", "TICKETS_SHA_MISMATCH", "SUMMARY_MISSING_OR_UNTRUSTED"
        ) else "TICKETS_LOAD_ERROR"
        return {"ok": False, "status": "ERROR", "reason": reason}, 1
    pending = [t for t in tickets if t["milestone"] == args.milestone
               and (not args.tier or t["tier"] == args.tier)]
    if not pending:
        return {"ok": False, "status": "ERROR", "reason": "EMPTY_MILESTONE_PARTITION",
                "milestone": args.milestone, "tier": args.tier}, 1
    sha = args.expected_sha or gate.git_head()
    for ticket in sorted(pending, key=lambda t: (t["priority"], t["ticket_id"])):
        result = gate.check_saved(ticket, args.receipts, expected_git_sha=sha,
                                  artifact_root=args.artifact_root or args.receipts)
        if not result["ok"]:
            return ticket, 0
    return {"ok": True, "status": "MILESTONE_COMPLETE",
            "milestone": args.milestone, "tier": args.tier}, 0


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--spec", type=Path, default=SPEC)
    parser.add_argument("--out", type=Path, default=HERE / "build/tickets.jsonl")
    parser.add_argument("--summary-out", type=Path, default=SUMMARY)
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--summary-only", action="store_true")
    modes.add_argument("--next", action="store_true")
    parser.add_argument("--milestone", choices=[f"M{i}" for i in range(9)])
    parser.add_argument("--tier", choices=ROLES)
    parser.add_argument("--tickets", type=Path)
    parser.add_argument("--expected-tickets-sha")
    parser.add_argument("--receipts", type=Path)
    parser.add_argument("--expected-sha")
    parser.add_argument("--artifact-root", type=Path)
    args = parser.parse_args(argv)
    if args.next:
        if not args.milestone or not args.receipts:
            parser.error("--next requires --milestone and --receipts")
        payload, code = next_ticket(args)
        print(json.dumps(payload))
        return code
    tickets, summary = generate_tickets(load_spec(args.spec))
    if len(tickets) < 30000 or summary["pairwise_coverage_pct"] != 100.0:
        parser.error("insufficient ticket or pairwise coverage")
    if not args.summary_only:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        with args.out.open("wb") as stream:
            stream.writelines(map(json_line, tickets))
    args.summary_out.parent.mkdir(parents=True, exist_ok=True)
    pretty = json.dumps(summary, sort_keys=True, indent=2, ensure_ascii=False) + "\n"
    args.summary_out.write_text(pretty, encoding="utf-8")
    print(f"{len(tickets)} tickets, {summary['valid_pairs_total']} valid pairs, "
          f"100.0% coverage, {summary['issue_anchors_covered']}/{summary['issue_anchors_total']} anchors, "
          f"SHA-256 {summary['tickets_sha256']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
