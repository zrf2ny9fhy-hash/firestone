import unittest
from unittest.mock import patch

import torch
import operations as o
from operations_review import TERMS


CARDS = {"A": {"mechanics": ["BATTLECRY"]}, "B": {"races": ["BEAST"]}}


def step(action="sell", linked=False, **kw):
    row = dict(group=1, turn=5, tier=2, hand=1, gold=2, board=["A", "B"],
               shop=["A", "B"], strength=[4, 5], stars=[1, 2], spells=0,
               allowed=["sell", "buy", "refresh"], label=action, linked=linked,
               boardStrength=[3, 6], boardStars=[1, 2], entered=[True, False],
               protectedUnit=[False, True], golden=[False, False])
    if action == "sell":
        row["soldSlot"] = 0
    if action == "buy":
        row["boughtSlot"] = 1
    return dict(row, **kw)


class OperationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        torch.set_num_threads(1)

    def test_gap_or_reconnect_cannot_be_a_followup(self):
        samples = o.examples([step(), step("buy"), step("refresh"), step()], CARDS)
        self.assertFalse(samples["follow"])
        self.assertFalse(samples["reroll"])
        for change in (dict(turn=6), dict(group=2)):
            with self.assertRaises(ValueError):
                o.examples([step(), step("buy", True, **change)], CARDS)

    def test_pausing_requires_an_observable_choice(self):
        rows = [step("refresh"), step("refresh", True), step("sell", True),
                step("refresh"), step("sell", True, allowed=["sell"]), step("refresh")]
        samples = o.examples(rows, CARDS)
        self.assertEqual([y for _, _, y in samples["reroll"]], [1, 0])
        self.assertEqual([s for _, _, _, _, s in o.timeline(rows, CARDS)], [0, 1, 2, 0, 1, 0])

    def test_mapping_and_future_shop_changes(self):
        a, b = step(), step("buy", True, previousShopSlot=1)
        samples = o.examples([a, b], CARDS)
        self.assertEqual(samples["buy_slot"][0][0], 0)
        b.update(shop=["B", "A"], boughtSlot=0, strength=[45, 20], hand=8)
        changed = o.examples([a, b], CARDS)
        for task in samples:
            self.assertEqual([v for v in samples[task] if v[0] == 0],
                             [v for v in changed[task] if v[0] == 0])
        self.assertNotEqual(samples["sell_now"][1], changed["sell_now"][1])
        with self.assertRaises(ValueError):
            o.examples([a, dict(b, previousShopSlot=0)], CARDS)
        del b["previousShopSlot"]
        self.assertFalse(o.examples([a, b], CARDS)["buy_slot"])

    def test_duplicate_names_use_instance_slot(self):
        a, b = step(shop=["A", "A"]), step("buy", True, shop=["A", "A"], previousShopSlot=0)
        self.assertEqual(o.examples([a, b], CARDS)["buy_slot"][0][-1], 0)

    def test_invalid_slot_and_missing_stats(self):
        for row in (step(soldSlot=-1), step(golden=[]), step("buy", boughtSlot=2)):
            with self.assertRaises(ValueError):
                task = "buy_slot" if row["label"] == "buy" else "sell_slot"
                o.pack(task, o.examples([row], CARDS)[task])

    @patch("operations.check_scene")
    def test_inference_never_requires_answer(self, _):
        rows = [step(), step("buy", True, previousShopSlot=1), step("refresh"),
                step("refresh", True), step("sell", True)]
        sets = o.examples(rows, CARDS)
        models = o.train(sets, sets)
        self.assertEqual(set(models), set(o.SCHEMAS))
        self.assertEqual(len(TERMS), len(o.CONTEXT))
        def before(r):
            return o.forecast(models, r, CARDS, o.context(r, CARDS, None, 0), None)
        plan = before(rows[0])
        self.assertIn("planned_slot", plan)
        self.assertEqual(plan, before({k:v for k,v in rows[0].items() if k not in ("label", "soldSlot")}))
        self.assertEqual(plan, o.evaluate(models, [step(soldSlot=1), step("refresh", True)], CARDS)[2][0])

    def test_false_positive_is_counted(self):
        rows = [step("refresh"), step("buy", True)]
        plans = [dict(sell_now=1, sell_slot=1, planned_slot=0, follow=0), {}]
        self.assertEqual(o.observable_points(rows, plans), [0])
        rows[1]["linked"] = False
        self.assertEqual(o.observable_points(rows, plans), [])


if __name__ == "__main__":
    unittest.main()
