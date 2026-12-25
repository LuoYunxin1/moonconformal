"""Negative controls: run with python3 -O tools/test_oracles.py."""
import json
import math
import unittest

import numeric_oracle
import oracle


class OracleTests(unittest.TestCase):
    def test_formula_types_and_rank(self):
        oracle.close([1, 0.5, "+inf"], [1, 0.5, "+inf"])
        for bad in (True, "1", 1.0000000000001, math.inf, None, []):
            with self.subTest(value=bad), self.assertRaises(AssertionError):
                oracle.close([bad], [1])

    def test_interval_contract_and_neighbors(self):
        inputs = [(0.0, 1.0, 1.0, 1.0)]
        row = dict(lower=-1, upper=1)
        doc = dict(schema=1, kind="intervals", rows=[row])
        verify = numeric_oracle.verify
        self.assertEqual(verify(json.dumps(doc), inputs), 9)
        for change in (dict(schema=True), dict(kind="sets"), dict(extra=0),
                       dict(rows=[]), dict(rows=[row, row]), dict(rows=None)):
            with self.subTest(change=change), self.assertRaises(AssertionError):
                verify(json.dumps({**doc, **change}), inputs)
        for change in (dict(extra=0), dict(lower="-1"), dict(upper=True),
                       dict(upper=math.inf), dict(lower=math.nan), dict(upper=0),
                       dict(lower=numeric_oracle.adjacent_float(-1.0, math.inf)),
                       dict(upper=numeric_oracle.adjacent_float(1.0, math.inf))):
            with self.subTest(change=change), self.assertRaises(AssertionError):
                verify(json.dumps(dict(doc, rows=[{**row, **change}])), inputs)
        with self.assertRaises(AssertionError):
            verify(json.dumps(doc).replace('"upper":', '"upper": 0, "upper":'), inputs)


if __name__ == '__main__':
    unittest.main()
