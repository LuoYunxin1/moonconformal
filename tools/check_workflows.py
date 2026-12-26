#!/usr/bin/env python3
"""Run the three public examples and check every output line against hand calculations."""
import argparse
from pathlib import Path
import subprocess

if __package__:
    from . import output_json
else:
    import output_json

ROOT = Path(__file__).resolve().parents[1]


def intervals(*rows):
    return {'schema': 1, 'kind': 'intervals',
            'rows': [{'lower': lo, 'upper': hi} for lo, hi in rows]}


# Ten calibration rows give denominator 11. APS and RAPS select the same
# labels here, but unlike LAC both include the true label of the second row.
LAC = [
    {'schema': 1, 'kind': 'sets', 'classes': 3, 'rows': [[0], []]},
    [[1, 1/11, 1/11], [1/11, 1/11, 1/11]], [0.5, 0.5], [False, True],
]
APS = [
    {'schema': 1, 'kind': 'sets', 'classes': 3, 'rows': [[0], [0, 1]]},
    [[3/11, 1/11, 1/11], [1, 3/11, 1/11]], [1, 1.5], [False, True],
]
EXPECTED = {
    'regression': [intervals((11, 13), (12, 14)), [0.5, 2]],
    'classification': LAC + APS + APS,
    'platform': [intervals((6, 14), ('-inf', '+inf')), [1, 1],
                 intervals((7, 24)), intervals((6, 14), (12, 28)), [0, 1, 0]],
}


def verify(name, text):
    rows = [output_json.load(line) for line in text.splitlines()]
    output_json.compare(rows, EXPECTED[name], name)
    return len(rows)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--target', default='wasm-gc')
    args = parser.parse_args()
    for name in EXPECTED:
        run = subprocess.run(['moon', 'run', '--deny-warn', '--target', args.target,
                              'examples/' + name], cwd=ROOT, check=True,
                             stdout=subprocess.PIPE, text=True)
        lines = verify(name, run.stdout)
        print(f'{args.target}: {name} verified {lines} lines')


if __name__ == '__main__':
    main()
