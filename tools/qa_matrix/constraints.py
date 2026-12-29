"""Constraint Satisfaction & Propagation Engine for IPOG-C Covering Arrays.

Evaluates declarative `requires` and `forbids` rules over PureLive's 12-factor
combinatorial space using domain propagation + MRV backtracking so every
generated row and every valid t-wise tuple is mathematically guaranteed to be
completable into a valid full assignment.
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Mapping, Sequence


@dataclass(frozen=True)
class CompiledConstraint:
    """Indexed representation of a single factor constraint."""

    cid: str
    kind: str  # "requires" or "forbids"
    if_clauses: tuple[tuple[int, frozenset[int]], ...]
    then_clauses: tuple[tuple[int, frozenset[int]], ...]


class ConstraintEngine:
    """Fast propagation + MRV backtracking solver for discrete factor spaces."""

    def __init__(
        self,
        factor_ids: Sequence[str],
        domains: Sequence[Sequence[str]],
        raw_constraints: Sequence[Mapping[str, object]],
    ) -> None:
        self.factor_ids: tuple[str, ...] = tuple(factor_ids)
        self.num_factors: int = len(self.factor_ids)
        if self.num_factors < 2:
            raise ValueError("ConstraintEngine requires at least 2 factors")
        if len(domains) != self.num_factors:
            raise ValueError(
                f"domains length ({len(domains)}) != factor_ids length ({self.num_factors})"
            )
        if len(set(self.factor_ids)) != self.num_factors or any(
            not fid.strip() for fid in self.factor_ids
        ):
            raise ValueError("Factor IDs must be unique and non-empty")

        self.factor_index: dict[str, int] = {
            fid: idx for idx, fid in enumerate(self.factor_ids)
        }
        cleaned_domains: list[tuple[str, ...]] = []
        for fid, vals in zip(self.factor_ids, domains):
            tvals = tuple(vals)
            if not tvals:
                raise ValueError(f"Domain for factor {fid!r} must be non-empty")
            if len(set(tvals)) != len(tvals) or any(not v.strip() for v in tvals):
                raise ValueError(
                    f"Domain values for factor {fid!r} must be unique and non-empty"
                )
            cleaned_domains.append(tvals)
        self.value_names: tuple[tuple[str, ...], ...] = tuple(cleaned_domains)
        self.value_index: tuple[dict[str, int], ...] = tuple(
            {val: idx for idx, val in enumerate(vals)} for vals in self.value_names
        )
        self.all_domain_sets: tuple[frozenset[int], ...] = tuple(
            frozenset(range(len(vals))) for vals in self.value_names
        )
        self.constraints: tuple[CompiledConstraint, ...] = tuple(
            self._compile_constraint(c) for c in raw_constraints
        )
        self._sat_cache: dict[tuple[tuple[int, int], ...], bool] = {}

    def _compile_clause_map(
        self, mapping: Mapping[str, object]
    ) -> tuple[tuple[int, frozenset[int]], ...]:
        clauses: list[tuple[int, frozenset[int]]] = []
        for fid, raw_vals in mapping.items():
            if fid not in self.factor_index:
                raise ValueError(f"Unknown factor ID in constraint: {fid}")
            f_idx = self.factor_index[fid]
            if not isinstance(raw_vals, list) or not raw_vals:
                raise ValueError(f"Constraint values for {fid} must be a non-empty list")
            val_indices: set[int] = set()
            for v in raw_vals:
                if v not in self.value_index[f_idx]:
                    raise ValueError(f"Unknown value {v!r} for factor {fid}")
                val_indices.add(self.value_index[f_idx][v])
            clauses.append((f_idx, frozenset(val_indices)))
        clauses.sort(key=lambda item: item[0])
        return tuple(clauses)

    def _compile_constraint(
        self, raw: Mapping[str, object]
    ) -> CompiledConstraint:
        cid = str(raw["id"])
        kind = str(raw["type"])
        if kind == "requires":
            if_map = raw["if"]
            then_map = raw["then"]
            if not isinstance(if_map, Mapping) or not isinstance(then_map, Mapping):
                raise ValueError(f"Invalid requires constraint {cid}")
            return CompiledConstraint(
                cid=cid,
                kind="requires",
                if_clauses=self._compile_clause_map(if_map),
                then_clauses=self._compile_clause_map(then_map),
            )
        if kind == "forbids":
            when_map = raw["when"]
            if not isinstance(when_map, Mapping):
                raise ValueError(f"Invalid forbids constraint {cid}")
            return CompiledConstraint(
                cid=cid,
                kind="forbids",
                if_clauses=self._compile_clause_map(when_map),
                then_clauses=(),
            )
        raise ValueError(f"Unsupported constraint type {kind!r} in {cid}")

    def is_full_row_valid(self, row: Sequence[int]) -> bool:
        """Return True iff a complete assignment is in-bounds and satisfies all constraints."""
        if len(row) != self.num_factors:
            return False
        for f_idx, val in enumerate(row):
            if isinstance(val, bool) or not isinstance(val, int):
                return False
            if val < 0 or val >= len(self.value_names[f_idx]):
                return False
        for c in self.constraints:
            if c.kind == "forbids":
                if all(row[f_idx] in allowed for f_idx, allowed in c.if_clauses):
                    return False
            else:
                if all(row[f_idx] in allowed for f_idx, allowed in c.if_clauses):
                    if not all(
                        row[f_idx] in allowed for f_idx, allowed in c.then_clauses
                    ):
                        return False
        return True

    def _propagate(self, domains: list[set[int]]) -> bool:
        """Iterative domain propagation (unit/forward pruning)."""
        changed = True
        while changed:
            changed = False
            for c in self.constraints:
                if c.kind == "forbids":
                    # Check if all clauses are definitely satisfied or all-but-one are.
                    definitely_true = 0
                    non_definite_idx = -1
                    impossible = False
                    for clause_pos, (f_idx, bad_vals) in enumerate(c.if_clauses):
                        dom = domains[f_idx]
                        if not dom:
                            return False
                        if dom.isdisjoint(bad_vals):
                            impossible = True
                            break
                        if dom.issubset(bad_vals):
                            definitely_true += 1
                        else:
                            non_definite_idx = clause_pos
                    if impossible:
                        continue
                    total = len(c.if_clauses)
                    if definitely_true == total:
                        return False
                    if definitely_true == total - 1:
                        f_idx, bad_vals = c.if_clauses[non_definite_idx]
                        before = len(domains[f_idx])
                        domains[f_idx] -= bad_vals
                        if not domains[f_idx]:
                            return False
                        if len(domains[f_idx]) < before:
                            changed = True
                else:
                    # requires: if all if_clauses definitely hold, prune then_clauses.
                    # Contrapositive: if any then_clause is definitely violated and
                    # all-but-one if_clauses definitely hold, prune remaining if_clause.
                    if_impossible = False
                    if_def_count = 0
                    if_other_pos = -1
                    for clause_pos, (f_idx, trigger_vals) in enumerate(c.if_clauses):
                        dom = domains[f_idx]
                        if not dom:
                            return False
                        if dom.isdisjoint(trigger_vals):
                            if_impossible = True
                            break
                        if dom.issubset(trigger_vals):
                            if_def_count += 1
                        else:
                            if_other_pos = clause_pos
                    if if_impossible:
                        continue
                    if if_def_count == len(c.if_clauses):
                        for f_idx, req_vals in c.then_clauses:
                            before = len(domains[f_idx])
                            domains[f_idx] &= req_vals
                            if not domains[f_idx]:
                                return False
                            if len(domains[f_idx]) < before:
                                changed = True
                    else:
                        then_violated = any(
                            domains[f_idx].isdisjoint(req_vals)
                            for f_idx, req_vals in c.then_clauses
                        )
                        if then_violated and if_def_count == len(c.if_clauses) - 1:
                            f_idx, trigger_vals = c.if_clauses[if_other_pos]
                            before = len(domains[f_idx])
                            domains[f_idx] -= trigger_vals
                            if not domains[f_idx]:
                                return False
                            if len(domains[f_idx]) < before:
                                changed = True
        return True

    def _validate_partial_map(
        self, partial: Mapping[int, int]
    ) -> tuple[tuple[int, int], ...] | None:
        items: list[tuple[int, int]] = []
        for f_idx, val in partial.items():
            if isinstance(f_idx, bool) or not isinstance(f_idx, int):
                return None
            if isinstance(val, bool) or not isinstance(val, int):
                return None
            if f_idx < 0 or f_idx >= self.num_factors:
                return None
            if val < 0 or val >= len(self.value_names[f_idx]):
                return None
            items.append((f_idx, val))
        items.sort(key=lambda pair: pair[0])
        return tuple(items)

    def _init_domains(self, partial: Mapping[int, int]) -> list[set[int]] | None:
        validated = self._validate_partial_map(partial)
        if validated is None:
            return None
        domains = [set(s) for s in self.all_domain_sets]
        for f_idx, val in validated:
            if val not in domains[f_idx]:
                return None
            domains[f_idx] = {val}
        if not self._propagate(domains):
            return None
        return domains

    def _search_complete(
        self,
        domains: list[set[int]],
        preference: Mapping[int, Sequence[int]] | None = None,
    ) -> list[int] | None:
        # Choose unassigned factor with minimum remaining values (MRV).
        pick_idx = -1
        pick_size = 10**9
        for f_idx, dom in enumerate(domains):
            size = len(dom)
            if size == 0:
                return None
            if 1 < size < pick_size:
                pick_size = size
                pick_idx = f_idx
        if pick_idx == -1:
            candidate = [next(iter(dom)) for dom in domains]
            return candidate if self.is_full_row_valid(candidate) else None

        dom = domains[pick_idx]
        if preference and pick_idx in preference:
            ordered = [v for v in preference[pick_idx] if v in dom]
            seen = set(ordered)
            ordered.extend(v for v in sorted(dom) if v not in seen)
        else:
            ordered = sorted(dom)

        for val in ordered:
            next_domains = [set(d) for d in domains]
            next_domains[pick_idx] = {val}
            if self._propagate(next_domains):
                solved = self._search_complete(next_domains, preference)
                if solved is not None:
                    return solved
        return None

    def is_partial_satisfiable(self, partial: Mapping[int, int]) -> bool:
        """Return True iff partial assignment extends to >= 1 valid full row."""
        key = self._validate_partial_map(partial)
        if key is None:
            return False
        cached = self._sat_cache.get(key)
        if cached is not None:
            return cached
        domains = self._init_domains(partial)
        if domains is None:
            self._sat_cache[key] = False
            return False
        res = self._search_complete(domains) is not None
        self._sat_cache[key] = res
        return res

    def complete_partial(
        self,
        partial: Mapping[int, int],
        preference: Mapping[int, Sequence[int]] | None = None,
    ) -> list[int] | None:
        """Return a valid full row extending `partial`, prioritizing `preference`."""
        domains = self._init_domains(partial)
        if domains is None:
            return None
        return self._search_complete(domains, preference)

    def decode_row(self, row: Sequence[int]) -> dict[str, str]:
        """Convert integer-encoded factor vector into `{factor_id: value_name}`."""
        if len(row) != self.num_factors:
            raise ValueError(f"Expected {self.num_factors} values, got {len(row)}")
        decoded: dict[str, str] = {}
        for idx, val in enumerate(row):
            if isinstance(val, bool) or not isinstance(val, int) or val < 0 or val >= len(self.value_names[idx]):
                raise ValueError(
                    f"Value index {val!r} out of bounds for factor {self.factor_ids[idx]!r}"
                )
            decoded[self.factor_ids[idx]] = self.value_names[idx][val]
        return decoded
