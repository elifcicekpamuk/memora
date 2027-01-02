"""Measure only the existing in-memory JSON ranking path, without model weights."""
from server import rank, normalize
import json
from random import Random
from statistics import median
from time import perf_counter

if __name__ == "__main__":
    rng = Random(42)
    def vector():
        return normalize([rng.uniform(-1, 1) for _ in range(1024)])

    query = vector()
    # Keep a small reusable bank of serialized rows to bound RAM use.
    bank = [dict(embedding=json.dumps(vector())) for _ in range(100)]
    for n in [100, 1000, 10000]:
        rows = bank * (n // len(bank))
        timings = []
        for _ in range(3):
            start = perf_counter()
            matches = rank(query, rows)
            timings.append(perf_counter()-start)
            assert len(matches) == 30
        print(n, round(median(timings)*1000, 1), "ms")
