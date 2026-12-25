#!/usr/bin/env python3
"""Independent binary64 score-inversion checks via Python/adjacent-value tests.
No production bisection, bit-key mapping, or interval rearrangement is reused.
"""
import argparse
import json
import math
from pathlib import Path
import random
import subprocess
import struct

ROOT = Path(__file__).resolve().parents[1]


def adjacent_float(value, direction):
    """Next binary64 toward +/- infinity, including on Python 3.8."""
    if hasattr(math, 'nextafter'):
        return math.nextafter(value, direction)
    if value == 0.0:
        return math.copysign(5e-324, direction)
    bits = struct.unpack('>Q', struct.pack('>d', value))[0]
    step = 1 if (value > 0) == (direction > 0) else -1
    return struct.unpack('>d', struct.pack('>Q', bits + step))[0]


def cases():
    result = []
    for center in [-1e16, -10.0, -1.0, 0.0, 1.0, 10.0, 1e16]:
        for scale in [1.0, 3.0, 1e-200, 1e200]:
            for truth in [-1.0, 1.0, -5e-324, 5e-324, 0.1, -0.1]:
                q = abs(truth - center) / scale
                result.append((center, scale, truth, q))
    rng = random.Random(20261205)
    while len(result) < 512:
        center = math.ldexp(rng.uniform(-1, 1), rng.randrange(-900, 901))
        truth = math.ldexp(rng.uniform(-1, 1), rng.randrange(-900, 901))
        scale = math.ldexp(rng.uniform(0.5, 1), rng.randrange(-600, 601))
        q = abs(truth - center) / scale
        if all(math.isfinite(x) for x in [q, q * scale, center - q * scale, center + q * scale]):
            result.append((center, scale, truth, q))
    return result


def literal(value):
    text = repr(value)
    if 'e' in text and '.' not in text.split('e')[0]:
        text = text.replace('e', '.0e')
    return text


def unique_fields(pairs):
    fields = dict(pairs)
    if len(fields) != len(pairs):
        raise AssertionError('duplicate field')
    return fields


def finite_number(value):
    return type(value) in (int, float) and math.isfinite(value)


def verify(text, inputs):
    # Never use assert here: -O and PYTHONOPTIMIZE must not disable the oracle.
    doc = json.loads(text, object_pairs_hook=unique_fields)
    if (not isinstance(doc, dict) or set(doc) != {'schema', 'kind', 'rows'} or
            not finite_number(doc['schema']) or doc['schema'] != 1 or doc['kind'] != 'intervals'):
        raise AssertionError('invalid intervals document')
    actual = doc['rows']
    if not isinstance(actual, list) or len(actual) != len(inputs):
        raise AssertionError('row count mismatch')
    probes = 0
    for i, ((center, scale, truth, q), interval) in enumerate(zip(inputs, actual)):
        if (not isinstance(interval, dict) or set(interval) != {'lower', 'upper'} or
                not all(finite_number(x) for x in interval.values())):
            raise AssertionError((i, 'invalid interval', interval))
        lo, hi = float(interval['lower']), float(interval['upper'])
        if not (lo <= truth <= hi):
            raise AssertionError((i, 'accepted truth excluded', inputs[i], interval))
        for endpoint, direction in [(lo, -math.inf), (hi, math.inf)]:
            if not (abs(endpoint - center) / scale <= q):
                raise AssertionError((i, 'endpoint rejected'))
            outside = adjacent_float(endpoint, direction)
            if not (abs(outside - center) / scale > q):
                raise AssertionError((i, 'not maximal', interval))
            probes += 2
        # Check midpoint and both neighbors of the known admitted truth as well.
        for y in [truth, adjacent_float(truth, -math.inf), adjacent_float(truth, math.inf),
                  center, lo / 2 + hi / 2]:
            accepted = abs(y - center) / scale <= q
            if not (accepted == (lo <= y <= hi)):
                raise AssertionError((i, y, inputs[i], interval))
            probes += 1
    return probes


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--target', default='wasm-gc')
    parser.add_argument('--generate', action='store_true')
    args = parser.parse_args()
    inputs = cases()
    if args.generate:
        text = '///| Deterministic inputs only; independent checks live in Python.\n'
        text += 'fn numeric_cases() -> Array[(Double, Double, Double, Double)] {\n  [\n'
        text += ',\n'.join('    (' + ', '.join(literal(v) for v in row) + ')' for row in inputs)
        text += '\n  ]\n}\n'
        (ROOT / 'examples/numeric_oracle/cases.mbt').write_text(text, encoding='utf-8')
        return
    run = subprocess.run(['moon', 'run', '--deny-warn', '--target', args.target,
                          'examples/numeric_oracle'], cwd=ROOT, capture_output=True, text=True)
    if run.returncode:
        raise SystemExit(run.stdout + run.stderr)
    probes = verify(run.stdout, inputs)
    print(json.dumps({'target': args.target, 'cases': len(inputs),
                      'predicate_checks': probes, 'status': 'PASS'}, sort_keys=True))


if __name__ == '__main__':
    main()
