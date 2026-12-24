"""Synthetic failure cases for the exact replay comparator (no datasets)."""
from copy import deepcopy
from decimal import Decimal
import unittest

from reproduce_public_control import compare_ticks


class ComparatorTests(unittest.TestCase):
    def setUp(self):
        self.value = {"start": Decimal("1"), "end": Decimal("91")}
        self.ticks = [{"time": t, "state": "Green", "strain": Decimal("0.123456789123456789")}
                      for t in [30, 60, 90]]

    def test_exact_replay(self):
        compare_ticks(self.value, self.ticks, deepcopy(self.ticks))

    def test_does_not_round_numeric_difference(self):
        changed = deepcopy(self.ticks)
        changed[0]["strain"] += Decimal("0.000000000000000001")
        with self.assertRaisesRegex(RuntimeError, "numeric parity"):
            compare_ticks(self.value, self.ticks, changed)

    def test_missing_tick_and_duplicate_rejected(self):
        for changed in [self.ticks[:-1], [self.ticks[0]] + self.ticks,
                        list(reversed(self.ticks))]:
            with self.assertRaisesRegex(RuntimeError, "cadence/count"):
                compare_ticks(self.value, self.ticks, changed)

    def test_missing_field_rejected(self):
        changed = deepcopy(self.ticks)
        del changed[0]["strain"]
        with self.assertRaisesRegex(RuntimeError, "numeric parity"):
            compare_ticks(self.value, self.ticks, changed)

    def test_end_is_excluded(self):
        compare_ticks({"start": 30, "end": 90}, self.ticks[:2], self.ticks[:2])


if __name__ == "__main__":
    unittest.main()
