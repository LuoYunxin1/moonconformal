"""Strict JSON output checks shared by the independent reference programs."""
from decimal import Decimal, InvalidOperation
import json
import math


def _fields(pairs):
    fields = dict(pairs)
    if len(fields) != len(pairs):
        raise AssertionError('duplicate field')
    return fields


def _number(token):
    # Keep the exact decimal until we know whether this is an integer field.
    # Floats alone would turn e.g. a malformed schema 1.00000000000000001 into 1.
    value = Decimal(token)
    if not value.is_finite() or not math.isfinite(float(value)):
        raise AssertionError('nonfinite number')
    if value and float(value) == 0.0:
        raise AssertionError('nonzero number underflows to zero')
    return value


def load(text):
    try:
        return json.loads(text, object_pairs_hook=_fields, parse_int=_number,
                          parse_float=_number, parse_constant=_number)
    except (ValueError, InvalidOperation, OverflowError, RecursionError) as error:
        raise AssertionError('invalid JSON output') from error


def compare(actual, expected, path='root', *, tolerance=0.0):
    if isinstance(expected, dict):
        if not isinstance(actual, dict) or actual.keys() != expected.keys():
            raise AssertionError(path + ': field mismatch')
        for key, value in expected.items():
            compare(actual[key], value, path + '.' + key, tolerance=tolerance)
        return
    if isinstance(expected, list):
        if not isinstance(actual, list) or len(actual) != len(expected):
            raise AssertionError(path + ': shape mismatch')
        for i, value in enumerate(expected):
            compare(actual[i], value, f'{path}[{i}]', tolerance=tolerance)
        return
    if type(expected) in (int, float):
        if type(actual) not in (int, float, Decimal) or not math.isfinite(actual):
            raise AssertionError(path + ': expected a finite number')
        # Ranks, labels, counts and schema versions are exact, even if the
        # caller allows binary64 tolerances for measurements.
        if type(expected) is int:
            equal = actual == expected
        else:
            equal = math.isclose(float(actual), expected, rel_tol=tolerance, abs_tol=tolerance)
    else:
        equal = type(actual) is type(expected) and actual == expected
    if not equal:
        raise AssertionError(f'{path}: {actual!r} != {expected!r}')
