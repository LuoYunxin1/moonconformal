"""Negative controls: run with python3 -O tools/test_oracles.py."""
import json
import math
import unittest

if __package__:
    from . import check_workflows, numeric_oracle, oracle, output_json
else:
    import check_workflows
    import numeric_oracle
    import oracle
    import output_json


class OracleTests(unittest.TestCase):
    def test_formula_types_and_rank(self):
        oracle.close([1, 0.5, "+inf"], [1, 0.5, "+inf"])
        for bad in (True, "1", 1.0000000000001, math.inf, None, []):
            with self.subTest(value=bad), self.assertRaises(AssertionError):
                oracle.close([bad], [1])

    def test_exact_schema_rank_and_range(self):
        template = '{"schema":%s,"kind":"intervals","rows":[{"lower":%s,"upper":%s}]}'
        inputs = [(0.0, 1.0, 0.0, 0.0)]
        verify = numeric_oracle.verify
        self.assertEqual(verify(template % ('10e-1', '-0e-400', '0'), inputs), 9)
        oracle.close(output_json.load('[10e-1,5e-324]'), [1, 5e-324])
        for token in ('1.00000000000000001', '0.99999999999999999', '1.0000000000000001'):
            with self.subTest(schema=token), self.assertRaises(AssertionError):
                verify(template % (token, '0', '0'), inputs)
            with self.subTest(rank=token), self.assertRaises(AssertionError):
                oracle.close(output_json.load(token), 1)
        for token in ('1e-400', '1e400', 'NaN', 'Infinity'):
            with self.subTest(endpoint=token), self.assertRaises(AssertionError):
                verify(template % ('1', '-' + token, token), inputs)
            with self.subTest(number=token), self.assertRaises(AssertionError):
                output_json.load(token)

    def test_workflow_outputs(self):
        verify = check_workflows.verify
        for name, expected in check_workflows.EXPECTED.items():
            lines = list(map(json.dumps, expected))
            self.assertEqual(verify(name, '\n'.join(lines)), len(lines))
            for bad in (lines[:-1], lines + [lines[0]], list(reversed(lines))):
                with self.subTest(name=name), self.assertRaises(AssertionError):
                    verify(name, '\n'.join(bad))
        for name, index, before, after in [
                ('platform', 4, '[0, 1, 0]', '[0, 1, 1]'),
                ('platform', 0, '"-inf"', '"+inf"'),
                ('regression', 0, '11', '12'),
                ('classification', 0, '[0]', '[0.00000000000001]'),
                ('classification', 1, '0.09090909090909091', '0.09'),
                ('classification', 3, 'false', '0'),
                ('classification', 8, '"schema": 1', '"schema": 1, "schema": 1')]:
            lines = list(map(json.dumps, check_workflows.EXPECTED[name]))
            self.assertIn(before, lines[index])
            lines[index] = lines[index].replace(before, after, 1)
            with self.subTest(name=name, index=index), self.assertRaises(AssertionError):
                verify(name, '\n'.join(lines))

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
