"""Deterministic IPOG-C 2-Wise + Critical 3-Wise Covering Array Generator.

Implements Yu Lei / NIST ACTS IPOG-C (In-Parameter-Order-General with Constraints):
1. Orders parameters by descending domain size for minimal horizontal growth.
2. Initializes valid base rows for the first two parameters.
3. For each remaining parameter k:
   - Horizontal Growth: extends every existing row with the satisfiable value
     that maximizes newly covered 2-wise pairs with columns 0..k-1.
   - Vertical Growth: greedily packs remaining uncovered valid 2-wise pairs into
     compatible partial rows or allocates new minimal rows.
4. Completes every row into a 100% constraint-valid full vector via MRV solver,
   preferring values that opportunistically cover critical 3-wise tuples.
5. Augments with critical 3-wise slices until 100.00% of all satisfiable 3-wise
   tuples in every configured slice are covered.
6. Independently audits and mathematically proves:
   - 0 constraint violations across all rows;
   - covered_valid_2wise_pairs == total_valid_2wise_pairs (100%);
   - covered_valid_3wise_tuples == total_valid_3wise_tuples (100%).
"""

from __future__ import annotations

from dataclasses import dataclass
from itertools import combinations
from typing import Mapping, Sequence

try:
    from .constraints import ConstraintEngine
except ImportError:
    from constraints import ConstraintEngine


PairKey = tuple[int, int, int, int]  # (f1, v1, f2, v2) with f1 < f2
TripleKey = tuple[int, int, int, int, int, int]  # (f1, v1, f2, v2, f3, v3)


@dataclass(frozen=True)
class CoverageProof:
    """Mathematical coverage audit certificate produced alongside a covering array."""

    cartesian_product_size: int
    total_raw_2wise_pairs: int
    total_valid_2wise_pairs: int
    covered_valid_2wise_pairs: int
    pair_coverage_pct: float
    total_valid_3wise_slice_tuples: int
    covered_valid_3wise_slice_tuples: int
    slice_3wise_coverage_pct: float
    per_slice_stats: tuple[dict[str, object], ...]
    row_count_after_2wise: int
    row_count_final: int
    invalid_row_count: int
    uncovered_2wise_sample: tuple[PairKey, ...]
    uncovered_3wise_sample: tuple[TripleKey, ...]


def _canonical_pair(f1: int, v1: int, f2: int, v2: int) -> PairKey:
    return (f1, v1, f2, v2) if f1 < f2 else (f2, v2, f1, v1)


def _canonical_triple(
    f1: int, v1: int, f2: int, v2: int, f3: int, v3: int
) -> TripleKey:
    items = sorted([(f1, v1), (f2, v2), (f3, v3)], key=lambda x: x[0])
    return (
        items[0][0],
        items[0][1],
        items[1][0],
        items[1][1],
        items[2][0],
        items[2][1],
    )


def enumerate_valid_2wise_pairs(engine: ConstraintEngine) -> set[PairKey]:
    """Enumerate every 2-wise pair satisfiable in at least one valid full row."""
    valid: set[PairKey] = set()
    n = engine.num_factors
    for f1 in range(n):
        for f2 in range(f1 + 1, n):
            for v1 in range(len(engine.value_names[f1])):
                for v2 in range(len(engine.value_names[f2])):
                    if engine.is_partial_satisfiable({f1: v1, f2: v2}):
                        valid.add((f1, v1, f2, v2))
    return valid


def enumerate_valid_3wise_slice(
    engine: ConstraintEngine, slice_factor_indices: tuple[int, int, int]
) -> set[TripleKey]:
    """Enumerate every satisfiable 3-wise tuple for a 3-factor slice."""
    f1, f2, f3 = sorted(slice_factor_indices)
    valid: set[TripleKey] = set()
    for v1 in range(len(engine.value_names[f1])):
        for v2 in range(len(engine.value_names[f2])):
            if not engine.is_partial_satisfiable({f1: v1, f2: v2}):
                continue
            for v3 in range(len(engine.value_names[f3])):
                if engine.is_partial_satisfiable({f1: v1, f2: v2, f3: v3}):
                    valid.add((f1, v1, f2, v2, f3, v3))
    return valid


def generate_ipog_covering_array(
    engine: ConstraintEngine,
    critical_3wise_slices: Sequence[Mapping[str, object]] = (),
) -> tuple[list[list[int]], CoverageProof]:
    """Generate a deterministic IPOG-C 2-wise + critical 3-wise covering array."""
    n = engine.num_factors
    if n < 2:
        raise ValueError("Covering array requires at least 2 factors")

    # Sort parameter indices by descending domain cardinality (ties by original index).
    param_order = sorted(
        range(n), key=lambda i: (-len(engine.value_names[i]), i)
    )

    # Precompute all truly satisfiable 2-wise pairs via exact solver.
    all_valid_pairs = enumerate_valid_2wise_pairs(engine)
    if not all_valid_pairs:
        raise ValueError("Unsatisfiable factor model: 0 valid 2-wise pairs exist")
    covered_pairs: set[PairKey] = set()

    # Step 1: Initialize rows with all valid pairs of the first two largest factors.
    p0, p1 = param_order[0], param_order[1]
    partial_rows: list[dict[int, int]] = []
    for v0 in range(len(engine.value_names[p0])):
        for v1 in range(len(engine.value_names[p1])):
            pair = _canonical_pair(p0, v0, p1, v1)
            if pair in all_valid_pairs:
                partial_rows.append({p0: v0, p1: v1})
                covered_pairs.add(pair)
    if not partial_rows:
        raise ValueError("Unsatisfiable factor model: no valid base rows for primary factors")

    assigned_so_far: list[int] = [p0, p1]

    # Step 2: IPOG-C Horizontal & Vertical Growth over remaining parameters.
    for col in param_order[2:]:
        # Identify all valid pairs involving `col` and any previously added factor.
        needed: set[PairKey] = set()
        for prev in assigned_so_far:
            for v_prev in range(len(engine.value_names[prev])):
                for v_col in range(len(engine.value_names[col])):
                    pair = _canonical_pair(prev, v_prev, col, v_col)
                    if pair in all_valid_pairs and pair not in covered_pairs:
                        needed.add(pair)

        # Track value usage balance for deterministic tie-breaking.
        val_usage = [0] * len(engine.value_names[col])

        # --- Phase 2A: Horizontal Growth ---
        for row in partial_rows:
            best_val: int | None = None
            best_gain = -1
            best_usage = 10**9
            for v_col in range(len(engine.value_names[col])):
                candidate = dict(row)
                candidate[col] = v_col
                if not engine.is_partial_satisfiable(candidate):
                    continue
                gain = 0
                for prev, v_prev in row.items():
                    if _canonical_pair(prev, v_prev, col, v_col) in needed:
                        gain += 1
                if gain > best_gain or (
                    gain == best_gain and val_usage[v_col] < best_usage
                ):
                    best_gain = gain
                    best_usage = val_usage[v_col]
                    best_val = v_col
            if best_val is None:
                raise RuntimeError(
                    f"IPOG-C invariant violation: satisfiable row {row} could not extend column {col}"
                )
            row[col] = best_val
            val_usage[best_val] += 1
            for prev, v_prev in row.items():
                if prev == col:
                    continue
                pair = _canonical_pair(prev, v_prev, col, best_val)
                if pair in needed:
                    needed.remove(pair)
                    covered_pairs.add(pair)

        # --- Phase 2B: Vertical Growth ---
        # Process uncovered pairs deterministically; pack multiple pairs into new partial rows.
        vertical_rows: list[dict[int, int]] = []
        for pair in sorted(needed):
            if pair in covered_pairs:
                continue
            f1, v1, f2, v2 = pair
            prev_f, prev_v = (f1, v1) if f2 == col else (f2, v2)
            col_v = v2 if f2 == col else v1

            placed = False
            # Try to merge into an existing partially specified vertical row for this column.
            for vrow in vertical_rows:
                if vrow.get(col) != col_v:
                    continue
                if prev_f in vrow and vrow[prev_f] != prev_v:
                    continue
                merged = dict(vrow)
                merged[prev_f] = prev_v
                if engine.is_partial_satisfiable(merged):
                    vrow[prev_f] = prev_v
                    placed = True
                    for pf, pv in vrow.items():
                        if pf != col:
                            covered_pairs.add(_canonical_pair(pf, pv, col, col_v))
                    break

            if not placed:
                new_vrow = {prev_f: prev_v, col: col_v}
                vertical_rows.append(new_vrow)
                covered_pairs.add(pair)

        # Fill remaining assigned_so_far factors in vertical_rows greedily for extra coverage.
        for vrow in vertical_rows:
            for prev in assigned_so_far:
                if prev in vrow:
                    continue
                best_v: int | None = None
                best_extra = -1
                for v_prev in range(len(engine.value_names[prev])):
                    cand = dict(vrow)
                    cand[prev] = v_prev
                    if not engine.is_partial_satisfiable(cand):
                        continue
                    extra = sum(
                        1
                        for of, ov in vrow.items()
                        if _canonical_pair(of, ov, prev, v_prev) in all_valid_pairs
                        and _canonical_pair(of, ov, prev, v_prev) not in covered_pairs
                    )
                    if extra > best_extra:
                        best_extra = extra
                        best_v = v_prev
                if best_v is None:
                    raise RuntimeError(f"Unable to fill factor {prev} for vertical row {vrow}")
                vrow[prev] = best_v
                for of, ov in vrow.items():
                    if of != prev:
                        p = _canonical_pair(of, ov, prev, best_v)
                        if p in all_valid_pairs:
                            covered_pairs.add(p)

        partial_rows.extend(vertical_rows)
        assigned_so_far.append(col)

    # Convert completed 2-wise rows to full ordered vectors.
    full_rows: list[list[int]] = []
    for prow in partial_rows:
        completed = engine.complete_partial(prow)
        if completed is None:
            raise RuntimeError(f"Failed to complete IPOG-C row: {prow}")
        full_rows.append(completed)

    row_count_after_2wise = len(full_rows)

    # Step 3: Critical 3-Wise Slice Augmentation (100% coverage of every valid 3-tuple).
    slice_defs: list[tuple[str, tuple[int, int, int], set[TripleKey]]] = []
    seen_slice_ids: set[str] = set()
    seen_slice_factor_sets: set[tuple[int, int, int]] = set()
    for sdef in critical_3wise_slices:
        sid = str(sdef["id"])
        if sid in seen_slice_ids or not sid.strip():
            raise ValueError(f"Duplicate or empty 3-wise slice id: {sid!r}")
        seen_slice_ids.add(sid)
        raw_factors = sdef["factors"]
        if not isinstance(raw_factors, list) or len(raw_factors) != 3:
            raise ValueError(f"Critical 3-wise slice {sid} must specify exactly 3 factors")
        f_indices = tuple(sorted(engine.factor_index[str(fid)] for fid in raw_factors))
        if len(set(f_indices)) != 3:
            raise ValueError(
                f"Critical 3-wise slice {sid} must specify 3 distinct factors, got {raw_factors!r}"
            )
        if f_indices in seen_slice_factor_sets:
            raise ValueError(f"Duplicate factor-set 3-wise slice {sid}: {raw_factors!r}")
        seen_slice_factor_sets.add(f_indices)
        valid_triples = enumerate_valid_3wise_slice(engine, f_indices)
        slice_defs.append((sid, f_indices, valid_triples))

    covered_triples_by_slice: list[set[TripleKey]] = [set() for _ in slice_defs]

    def _record_row_triples(row: Sequence[int]) -> None:
        for idx, (_sid, (f1, f2, f3), valid_set) in enumerate(slice_defs):
            t = (f1, row[f1], f2, row[f2], f3, row[f3])
            if t in valid_set:
                covered_triples_by_slice[idx].add(t)

    for row in full_rows:
        _record_row_triples(row)

    # Greedily add rows covering remaining uncovered 3-wise tuples across slices,
    # packing uncovered tuples from other slices into the same row whenever compatible!
    value_freq: list[list[int]] = [
        [0] * len(engine.value_names[i]) for i in range(n)
    ]
    for row in full_rows:
        for f_idx, val in enumerate(row):
            value_freq[f_idx][val] += 1

    for s_idx, (_sid, (f1, f2, f3), valid_set) in enumerate(slice_defs):
        uncovered = sorted(valid_set - covered_triples_by_slice[s_idx])
        for triple in uncovered:
            if triple in covered_triples_by_slice[s_idx]:
                continue
            tf1, tv1, tf2, tv2, tf3, tv3 = triple
            seed_partial: dict[int, int] = {tf1: tv1, tf2: tv2, tf3: tv3}

            # Opportunistically pack uncovered triples from subsequent slices if compatible.
            for o_idx in range(s_idx + 1, len(slice_defs)):
                _osid, (of1, of2, of3), o_valid = slice_defs[o_idx]
                o_uncov = o_valid - covered_triples_by_slice[o_idx]
                if not o_uncov:
                    continue
                for ot in sorted(o_uncov):
                    cand = dict(seed_partial)
                    pairs_o = ((ot[0], ot[1]), (ot[2], ot[3]), (ot[4], ot[5]))
                    conflict = False
                    for pf, pv in pairs_o:
                        if pf in cand and cand[pf] != pv:
                            conflict = True
                            break
                        cand[pf] = pv
                    if not conflict and engine.is_partial_satisfiable(cand):
                        seed_partial = cand
                        break

            # Balance remaining factors by preferring least-used values deterministically.
            preference = {
                fi: sorted(
                    range(len(engine.value_names[fi])),
                    key=lambda v, _fi=fi: (value_freq[_fi][v], v),
                )
                for fi in range(n)
                if fi not in seed_partial
            }
            new_row = engine.complete_partial(seed_partial, preference=preference)
            if new_row is None:
                raise RuntimeError(f"Failed to complete valid 3-wise tuple {triple}")
            full_rows.append(new_row)
            for fi, val in enumerate(new_row):
                value_freq[fi][val] += 1
            _record_row_triples(new_row)

    # Step 4: Independent Mathematical Audit & Proof Construction.
    proof = audit_covering_array(
        engine=engine,
        rows=full_rows,
        all_valid_pairs=all_valid_pairs,
        slice_defs=slice_defs,
        row_count_after_2wise=row_count_after_2wise,
    )
    return full_rows, proof


def audit_covering_array(
    engine: ConstraintEngine,
    rows: Sequence[Sequence[int]],
    all_valid_pairs: set[PairKey] | None = None,
    slice_defs: Sequence[tuple[str, tuple[int, int, int], set[TripleKey]]] = (),
    row_count_after_2wise: int | None = None,
) -> CoverageProof:
    """Independently verify validity, 100% 2-wise coverage, and 3-wise slice coverage."""
    n = engine.num_factors
    cartesian = 1
    total_raw_pairs = 0
    for f1 in range(n):
        d1 = len(engine.value_names[f1])
        cartesian *= d1
        for f2 in range(f1 + 1, n):
            total_raw_pairs += d1 * len(engine.value_names[f2])

    valid_pairs = (
        all_valid_pairs
        if all_valid_pairs is not None
        else enumerate_valid_2wise_pairs(engine)
    )
    invalid_rows = 0
    actual_covered_pairs: set[PairKey] = set()
    slice_covered: list[set[TripleKey]] = [set() for _ in slice_defs]

    for row in rows:
        if not engine.is_full_row_valid(row):
            invalid_rows += 1
            continue
        for f1, f2 in combinations(range(n), 2):
            p = (f1, row[f1], f2, row[f2])
            if p in valid_pairs:
                actual_covered_pairs.add(p)
        for idx, (_sid, (sf1, sf2, sf3), svalid) in enumerate(slice_defs):
            t = (sf1, row[sf1], sf2, row[sf2], sf3, row[sf3])
            if t in svalid:
                slice_covered[idx].add(t)

    uncovered_pairs = sorted(valid_pairs - actual_covered_pairs)
    total_3w_valid = 0
    total_3w_cov = 0
    uncovered_3w_all: list[TripleKey] = []
    per_slice_stats: list[dict[str, object]] = []
    for idx, (sid, (sf1, sf2, sf3), svalid) in enumerate(slice_defs):
        scov = slice_covered[idx]
        s_uncov = sorted(svalid - scov)
        total_3w_valid += len(svalid)
        total_3w_cov += len(scov)
        uncovered_3w_all.extend(s_uncov[:5])
        pct = 0.0 if not svalid else (len(scov) * 100.0 / len(svalid))
        per_slice_stats.append(
            {
                "id": sid,
                "factors": [
                    engine.factor_ids[sf1],
                    engine.factor_ids[sf2],
                    engine.factor_ids[sf3],
                ],
                "total_valid_triples": len(svalid),
                "covered_valid_triples": len(scov),
                "coverage_pct": round(pct, 4),
            }
        )

    pair_pct = (
        0.0
        if not valid_pairs
        else (len(actual_covered_pairs) * 100.0 / len(valid_pairs))
    )
    slice_pct = (
        100.0
        if not slice_defs
        else (
            0.0
            if total_3w_valid == 0
            else (total_3w_cov * 100.0 / total_3w_valid)
        )
    )
    return CoverageProof(
        cartesian_product_size=cartesian,
        total_raw_2wise_pairs=total_raw_pairs,
        total_valid_2wise_pairs=len(valid_pairs),
        covered_valid_2wise_pairs=len(actual_covered_pairs),
        pair_coverage_pct=round(pair_pct, 4),
        total_valid_3wise_slice_tuples=total_3w_valid,
        covered_valid_3wise_slice_tuples=total_3w_cov,
        slice_3wise_coverage_pct=round(slice_pct, 4),
        per_slice_stats=tuple(per_slice_stats),
        row_count_after_2wise=(
            row_count_after_2wise if row_count_after_2wise is not None else len(rows)
        ),
        row_count_final=len(rows),
        invalid_row_count=invalid_rows,
        uncovered_2wise_sample=tuple(uncovered_pairs[:10]),
        uncovered_3wise_sample=tuple(uncovered_3w_all[:10]),
    )
