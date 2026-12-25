#!/usr/bin/env python3
"""Offline same-workload before/after benchmark for Mai bridge catalog cache + coalescing.

Compares the baseline bridge implementation copied under
`build/verify-artifacts/local-dj-*/baseline/server.py` against the current
`bridge/server.py` using the real FastAPI handler functions (`search`, `related`)
and a deterministic offline stubbed YouTube Music upstream.
"""

from __future__ import annotations

import argparse
import asyncio
import hashlib
import importlib.util
import json
import statistics
import sys
import threading
import time
from dataclasses import dataclass
from pathlib import Path
from types import ModuleType
from typing import Any


REPO_ROOT = Path(__file__).resolve().parent.parent
CURRENT_SERVER_PATH = Path(__file__).resolve().parent / "server.py"


def _discover_baseline_server() -> Path:
    candidates = sorted(REPO_ROOT.glob("build/verify-artifacts/local-dj-*/baseline/server.py"))
    if not candidates:
        raise FileNotFoundError(
            "Could not find baseline server at build/verify-artifacts/local-dj-*/baseline/server.py; "
            "pass --baseline explicitly."
        )
    return candidates[-1]


def _load_server_module(name: str, path: Path) -> ModuleType:
    spec = importlib.util.spec_from_file_location(name, path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"Failed to load module spec from {path}")
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


def _make_video_id(seed: str, idx: int) -> str:
    digest = hashlib.sha256(f"{seed}:{idx}".encode("utf-8")).hexdigest()
    return digest[:11]


class StubYTMusic:
    """Deterministic offline upstream stub with configurable simulated latency."""

    def __init__(self, search_delay_s: float, related_delay_s: float) -> None:
        self.search_delay_s = search_delay_s
        self.related_delay_s = related_delay_s
        self._lock = threading.Lock()
        self.search_calls = 0
        self.related_calls = 0
        self._inflight = 0
        self.peak_concurrent = 0

    def _enter(self, kind: str) -> None:
        with self._lock:
            if kind == "search":
                self.search_calls += 1
            else:
                self.related_calls += 1
            self._inflight += 1
            if self._inflight > self.peak_concurrent:
                self.peak_concurrent = self._inflight

    def _exit(self) -> None:
        with self._lock:
            self._inflight -= 1

    def search(self, query: str, filter: str = "songs", limit: int = 12) -> list[dict[str, Any]]:
        self._enter("search")
        try:
            if self.search_delay_s > 0:
                time.sleep(self.search_delay_s)
            norm = " ".join(query.split()).casefold()
            return [
                {
                    "videoId": _make_video_id(f"s:{norm}", i),
                    "title": f"{norm.title()} Song {i}",
                    "artists": [{"name": f"Artist {i % 5}"}],
                    "album": {"name": f"Album {i % 3}"},
                    "duration_seconds": 195 + (i % 7) * 15,
                    "thumbnails": [
                        {
                            "url": f"https://lh3.googleusercontent.com/s{i}=w120-h120-l90-rj",
                            "width": 120,
                        }
                    ],
                    "year": "2024",
                }
                for i in range(limit)
            ]
        finally:
            self._exit()

    def get_watch_playlist(self, videoId: str, limit: int = 8) -> dict[str, Any]:
        self._enter("related")
        try:
            if self.related_delay_s > 0:
                time.sleep(self.related_delay_s)
            tracks = [
                {
                    "videoId": videoId,
                    "title": "Seed Track",
                    "artists": [{"name": "Seed Artist"}],
                    "length": "3:30",
                }
            ]
            for i in range(limit):
                tracks.append(
                    {
                        "videoId": _make_video_id(f"r:{videoId}", i),
                        "title": f"Related {i}",
                        "artists": [{"name": f"Related Artist {i % 4}"}],
                        "album": {"name": f"Related Album {i % 2}"},
                        "length": f"{3 + (i % 3)}:{10 + i:02d}",
                        "thumbnails": [
                            {
                                "url": f"https://lh3.googleusercontent.com/r{i}=w120-h120-l90-rj",
                                "width": 120,
                            }
                        ],
                        "year": "2025",
                    }
                )
            return {"tracks": tracks}
        finally:
            self._exit()


@dataclass(frozen=True)
class WorkloadOp:
    kind: str  # "search" | "related"
    arg: str
    limit: int


@dataclass(frozen=True)
class WorkloadStage:
    name: str
    concurrent: bool
    ops: tuple[WorkloadOp, ...]


def build_workload() -> list[WorkloadStage]:
    """Realistic Mai DJ session: concurrent fan-out bursts, warm refills, and sequential hops."""
    seeds = [f"seedVid000{i}" for i in range(6)]
    return [
        # Stage 1: concurrent initial search burst (duplicate queries + case/whitespace variants)
        WorkloadStage(
            name="search_burst",
            concurrent=True,
            ops=(
                WorkloadOp("search", "Daft Punk", 6),
                WorkloadOp("search", "daft punk", 6),
                WorkloadOp("search", "  DAFT   PUNK ", 6),
                WorkloadOp("search", "daft punk", 6),
                WorkloadOp("search", "Khruangbin", 6),
                WorkloadOp("search", "khruangbin", 6),
                WorkloadOp("search", "khruangbin", 6),
                WorkloadOp("search", "Parcels", 6),
            ),
        ),
        # Stage 2: concurrent related-track expansion bursts on shared seeds
        WorkloadStage(
            name="related_burst",
            concurrent=True,
            ops=(
                WorkloadOp("related", seeds[0], 7),
                WorkloadOp("related", seeds[0], 7),
                WorkloadOp("related", seeds[0], 7),
                WorkloadOp("related", seeds[0], 7),
                WorkloadOp("related", seeds[1], 6),
                WorkloadOp("related", seeds[1], 6),
                WorkloadOp("related", seeds[1], 6),
                WorkloadOp("related", seeds[2], 6),
            ),
        ),
        # Stage 3: sequential DJ multi-hop turns mixing warm hits (incl. smaller limit) & cold misses
        WorkloadStage(
            name="sequential_dj_turns",
            concurrent=False,
            ops=(
                WorkloadOp("search", "daft punk", 6),
                WorkloadOp("search", "Daft Punk", 4),
                WorkloadOp("related", seeds[0], 6),  # limit=6 hits cached limit=7
                WorkloadOp("search", "Four Tet", 6),
                WorkloadOp("related", seeds[3], 6),
                WorkloadOp("search", "Four Tet", 4),
                WorkloadOp("related", seeds[1], 6),
                WorkloadOp("search", "khruangbin", 6),
                WorkloadOp("related", seeds[2], 4),
                WorkloadOp("search", "Floating Points", 6),
            ),
        ),
        # Stage 4: second concurrent burst mixing warm hits, cold coalescing, and unique misses
        WorkloadStage(
            name="mixed_burst",
            concurrent=True,
            ops=(
                WorkloadOp("search", "Four Tet", 6),
                WorkloadOp("search", "Floating Points", 6),
                WorkloadOp("search", "Bonobo", 6),
                WorkloadOp("search", "bonobo", 6),
                WorkloadOp("search", "bonobo", 6),
                WorkloadOp("search", "Caribou", 6),
                WorkloadOp("related", seeds[0], 6),
                WorkloadOp("related", seeds[3], 6),
                WorkloadOp("related", seeds[4], 6),
                WorkloadOp("related", seeds[4], 6),
                WorkloadOp("related", seeds[4], 6),
                WorkloadOp("related", seeds[5], 6),
            ),
        ),
        # Stage 5: warm queue-refill steady state (all previously seen catalog entries)
        WorkloadStage(
            name="warm_refill",
            concurrent=True,
            ops=(
                WorkloadOp("search", "daft punk", 6),
                WorkloadOp("search", "khruangbin", 6),
                WorkloadOp("search", "bonobo", 6),
                WorkloadOp("search", "Four Tet", 4),
                WorkloadOp("search", "Parcels", 6),
                WorkloadOp("related", seeds[0], 6),
                WorkloadOp("related", seeds[1], 6),
                WorkloadOp("related", seeds[2], 6),
                WorkloadOp("related", seeds[3], 6),
                WorkloadOp("related", seeds[4], 6),
            ),
        ),
    ]


def _percentile(sorted_values: list[float], pct: float) -> float:
    if not sorted_values:
        return 0.0
    if len(sorted_values) == 1:
        return sorted_values[0]
    rank = (len(sorted_values) - 1) * pct
    lo = int(rank)
    hi = min(lo + 1, len(sorted_values) - 1)
    frac = rank - lo
    return sorted_values[lo] + (sorted_values[hi] - sorted_values[lo]) * frac


async def _run_workload(
    module: ModuleType,
    stages: list[WorkloadStage],
    search_delay_s: float,
    related_delay_s: float,
) -> tuple[dict[str, Any], list[list[str]]]:
    if hasattr(module, "_search_cache"):
        module._search_cache.clear()
    if hasattr(module, "_related_cache"):
        module._related_cache.clear()

    stub = StubYTMusic(search_delay_s=search_delay_s, related_delay_s=related_delay_s)
    orig_get_ytm = module._get_ytm
    module._get_ytm = lambda: stub

    latencies_ms: list[float] = []
    signatures: list[list[str]] = []
    stage_wall_ms: dict[str, float] = {}

    async def _invoke(op: WorkloadOp) -> tuple[float, list[str]]:
        t0 = time.perf_counter()
        if op.kind == "search":
            resp = await module.search(q=op.arg, limit=op.limit)
        else:
            resp = await module.related(video_id=op.arg, limit=op.limit)
        dt_ms = (time.perf_counter() - t0) * 1000.0
        return dt_ms, [t["id"] for t in resp["tracks"]]

    t_wall_start = time.perf_counter()
    try:
        for stage in stages:
            t_stage_start = time.perf_counter()
            if stage.concurrent:
                results = await asyncio.gather(*(_invoke(op) for op in stage.ops))
            else:
                results = [await _invoke(op) for op in stage.ops]
            stage_wall_ms[stage.name] = round((time.perf_counter() - t_stage_start) * 1000.0, 2)
            for dt_ms, track_ids in results:
                latencies_ms.append(dt_ms)
                signatures.append(track_ids)
    finally:
        module._get_ytm = orig_get_ytm

    wall_ms = (time.perf_counter() - t_wall_start) * 1000.0
    sorted_lat = sorted(latencies_ms)
    total_reqs = len(latencies_ms)
    cache_stats = module.get_catalog_cache_stats() if hasattr(module, "get_catalog_cache_stats") else None

    summary = {
        "total_requests": total_reqs,
        "wall_ms": round(wall_ms, 2),
        "throughput_rps": round(total_reqs / (wall_ms / 1000.0), 1) if wall_ms > 0 else 0.0,
        "latency_ms": {
            "mean": round(statistics.mean(sorted_lat), 2),
            "p50": round(_percentile(sorted_lat, 0.50), 2),
            "p95": round(_percentile(sorted_lat, 0.95), 2),
            "max": round(sorted_lat[-1], 2),
        },
        "stage_wall_ms": stage_wall_ms,
        "upstream_calls": {
            "search": stub.search_calls,
            "related": stub.related_calls,
            "total": stub.search_calls + stub.related_calls,
            "peak_concurrent": stub.peak_concurrent,
        },
        "cache_stats": cache_stats,
    }
    return summary, signatures


def main() -> int:
    parser = argparse.ArgumentParser(description="Offline before/after benchmark for bridge catalog caching.")
    parser.add_argument("--baseline", type=Path, default=None, help="Path to baseline server.py")
    parser.add_argument("--search-ms", type=float, default=25.0, help="Simulated upstream search latency (ms)")
    parser.add_argument("--related-ms", type=float, default=30.0, help="Simulated upstream related latency (ms)")
    parser.add_argument("--json", action="store_true", dest="as_json", help="Emit JSON output")
    args = parser.parse_args()

    baseline_path = args.baseline or _discover_baseline_server()
    baseline_mod = _load_server_module("bridge_baseline_server", baseline_path)
    current_mod = _load_server_module("bridge_current_server", CURRENT_SERVER_PATH)

    assert not hasattr(baseline_mod, "_search_cache"), "Baseline server unexpectedly has _search_cache"
    assert hasattr(current_mod, "_search_cache"), "Current server missing _search_cache"

    stages = build_workload()
    before, before_sigs = asyncio.run(
        _run_workload(baseline_mod, stages, args.search_ms / 1000.0, args.related_ms / 1000.0)
    )
    after, after_sigs = asyncio.run(
        _run_workload(current_mod, stages, args.search_ms / 1000.0, args.related_ms / 1000.0)
    )

    if before_sigs != after_sigs:
        raise AssertionError("Response mismatch between baseline and optimized server!")

    b_up = before["upstream_calls"]["total"]
    a_up = after["upstream_calls"]["total"]
    comparison = {
        "baseline_path": str(baseline_path),
        "current_path": str(CURRENT_SERVER_PATH),
        "simulated_upstream_ms": {"search": args.search_ms, "related": args.related_ms},
        "responses_identical": True,
        "before": before,
        "after": after,
        "improvement": {
            "upstream_calls_saved": b_up - a_up,
            "upstream_calls_reduction_pct": round(((b_up - a_up) / b_up) * 100.0, 1) if b_up else 0.0,
            "wall_speedup_x": round(before["wall_ms"] / after["wall_ms"], 2) if after["wall_ms"] > 0 else 0.0,
            "mean_latency_speedup_x": (
                round(before["latency_ms"]["mean"] / after["latency_ms"]["mean"], 2)
                if after["latency_ms"]["mean"] > 0
                else 0.0
            ),
            "p50_latency_speedup_x": (
                round(before["latency_ms"]["p50"] / after["latency_ms"]["p50"], 2)
                if after["latency_ms"]["p50"] > 0
                else 0.0
            ),
        },
    }

    if args.as_json:
        print(json.dumps(comparison, indent=2))
        return 0

    print("Mai Bridge Catalog Cache + Coalescing Benchmark (offline stubbed upstream)")
    print(f"Baseline: {baseline_path}")
    print(f"Current:  {CURRENT_SERVER_PATH}")
    print(
        f"Workload: {before['total_requests']} requests across {len(stages)} stages "
        f"(stubbed search={args.search_ms}ms, related={args.related_ms}ms)"
    )
    print(f"Equivalence check: PASS (all {len(before_sigs)} responses identical)")
    print()
    print(f"{'Metric':<30} {'Before':>12} {'After':>12} {'Delta':>16}")
    print("-" * 72)
    print(
        f"{'Upstream calls (total)':<30} {b_up:>12} {a_up:>12} "
        f"{'-' + str(b_up - a_up) + ' (' + str(comparison['improvement']['upstream_calls_reduction_pct']) + '%)':>16}"
    )
    print(
        f"{'  search upstream calls':<30} {before['upstream_calls']['search']:>12} "
        f"{after['upstream_calls']['search']:>12}"
    )
    print(
        f"{'  related upstream calls':<30} {before['upstream_calls']['related']:>12} "
        f"{after['upstream_calls']['related']:>12}"
    )
    print(
        f"{'Peak concurrent upstream':<30} {before['upstream_calls']['peak_concurrent']:>12} "
        f"{after['upstream_calls']['peak_concurrent']:>12}"
    )
    print(
        f"{'Total wall time (ms)':<30} {before['wall_ms']:>12.2f} {after['wall_ms']:>12.2f} "
        f"{str(comparison['improvement']['wall_speedup_x']) + 'x':>16}"
    )
    print(
        f"{'Mean latency (ms)':<30} {before['latency_ms']['mean']:>12.2f} {after['latency_ms']['mean']:>12.2f} "
        f"{str(comparison['improvement']['mean_latency_speedup_x']) + 'x':>16}"
    )
    print(
        f"{'p50 latency (ms)':<30} {before['latency_ms']['p50']:>12.2f} {after['latency_ms']['p50']:>12.2f} "
        f"{str(comparison['improvement']['p50_latency_speedup_x']) + 'x':>16}"
    )
    print(
        f"{'p95 latency (ms)':<30} {before['latency_ms']['p95']:>12.2f} {after['latency_ms']['p95']:>12.2f}"
    )
    print(
        f"{'Throughput (req/s)':<30} {before['throughput_rps']:>12.1f} {after['throughput_rps']:>12.1f}"
    )
    print()
    print("Stage wall times (ms):")
    for stage in stages:
        b_s = before["stage_wall_ms"][stage.name]
        a_s = after["stage_wall_ms"][stage.name]
        print(f"  {stage.name:<26} {b_s:>10.2f} -> {a_s:>10.2f}")
    if after["cache_stats"]:
        s = after["cache_stats"]["search"]
        r = after["cache_stats"]["related"]
        print()
        print(
            f"Search cache stats:  hits={s['hits']} misses={s['misses']} coalesced={s['coalesced']} "
            f"upstream={s['upstream_calls']} size={s['size']}/{s['max_items']}"
        )
        print(
            f"Related cache stats: hits={r['hits']} misses={r['misses']} coalesced={r['coalesced']} "
            f"upstream={r['upstream_calls']} size={r['size']}/{r['max_items']}"
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
