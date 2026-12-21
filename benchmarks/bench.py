#!/usr/bin/env python3
"""Minimal benchmark harness: repeated subprocess runs, robust statistics."""
import subprocess, time, statistics, sys, os

DEVNULL = subprocess.DEVNULL

def bench(cmd, n=60, warmup=8, cwd=None):
    for _ in range(warmup):
        subprocess.run(cmd, stdout=DEVNULL, stderr=DEVNULL, cwd=cwd)
    times = []
    for _ in range(n):
        t0 = time.perf_counter()
        subprocess.run(cmd, stdout=DEVNULL, stderr=DEVNULL, cwd=cwd)
        times.append((time.perf_counter() - t0) * 1000.0)
    times.sort()
    return {
        "min":    times[0],
        "median": statistics.median(times),
        "mean":   statistics.fmean(times),
        "stdev":  statistics.stdev(times) if len(times) > 1 else 0.0,
        "p95":    times[int(len(times) * 0.95) - 1],
    }

def show(label, s):
    print(f"  {label:<34} min {s['min']:8.2f}  median {s['median']:8.2f}  "
          f"mean {s['mean']:8.2f} ±{s['stdev']:5.2f}  p95 {s['p95']:8.2f}   (ms)")

if __name__ == "__main__":
    cwd = sys.argv[1] if len(sys.argv) > 1 else None
    pairs = []
    args = sys.argv[2:]
    for i in range(0, len(args), 2):
        pairs.append((args[i], args[i+1].split()))
    results = {}
    for label, cmd in pairs:
        results[label] = bench(cmd, cwd=cwd)
        show(label, results[label])
    if len(results) == 2:
        a, b = list(results.values())
        la, lb = list(results.keys())
        fa, fb = (la, lb) if a["median"] < b["median"] else (lb, la)
        hi = max(a["median"], b["median"]); lo = min(a["median"], b["median"])
        print(f"\n  → {fa} is {hi/lo:.2f}x faster than {fb} (median)")
