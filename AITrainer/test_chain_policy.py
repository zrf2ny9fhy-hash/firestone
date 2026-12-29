"""Synthetic regressions for causal, pre-action shop predictions."""
from copy import deepcopy
import unittest
from unittest.mock import patch

import torch

import actions
import chain_policy as chain
import operations
from test_operations import CARDS, step


MENU = [{"kind": "buy", "cost": 3}, {"kind": "refresh", "cost": 1}]


class ChainPolicyTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        torch.set_num_threads(1)
        cls.rows = [step(), step("buy", True, previousShopSlot=1),
                    step("refresh", allowed=["refresh"]), step("refresh", True),
                    step("buy", True), step("refresh", group=2)]
        with patch("chain_policy.guard"):
            cls.weights, cls.counts = chain.train(cls.rows, [MENU] * len(cls.rows), CARDS)

    def test_baseline_matches_existing_linear_policy_exactly(self):
        self.assertEqual(self.counts, dict(steps=5, projections=1, sales=1, purchases=2))
        x, mask, y = actions.tensors(self.rows, CARDS)
        baseline = actions.fit("linear", (x, mask, y), 24)
        for key, tensor in baseline[0].items():
            self.assertTrue(torch.equal(tensor, self.weights["base"][0][key]))
        expected = actions.infer("linear", baseline, x, mask).softmax(1)
        result = chain.predict(self.weights, self.rows, [MENU] * len(self.rows), CARDS)
        self.assertEqual(list(result), [0, 1, 3, 4, 5])
        self.assertEqual([r["base"] for r in result.values()], expected.tolist())

    def test_contiguous_history_keeps_forced_steps_but_resets_on_gap(self):
        history = list(chain.windows(self.rows))
        self.assertEqual([last for _, _, last, _, _ in history], [None, "sell", None, "refresh", "refresh", None])
        self.assertEqual([n for _, _, _, n, _ in history], [0, 0, 0, 1, 2, 0])
        self.assertEqual(history[0][1]["entered"], [False, False])
        self.assertEqual(history[1][1]["entered"], [True, False])
        self.assertIsNone(history[2][4])
        for change in (dict(turn=6), dict(group=2), dict(linked=1)):
            with self.assertRaises(ValueError):
                list(chain.windows([step(), dict(step("buy", True), **change)]))
        with self.assertRaises(ValueError):
            list(chain.windows([step("refresh", True)]))

    def test_projection_preserves_source_and_removes_same_slot_everywhere(self):
        original = step(golden=[False, True])
        before = deepcopy(original)
        r = chain.visible(original)
        self.assertTrue(set(r).isdisjoint({"label", "soldSlot", "boughtSlot", "previousShopSlot", "allowed"}))
        sold = chain.project(r, 0)
        for key in ("board", "boardStrength", "boardStars", "golden", "protectedUnit", "entered"):
            self.assertEqual(sold[key], r[key][1:])
        self.assertEqual((sold["gold"], sold["shop"]), (3, original["shop"]))
        self.assertIsNone(chain.project(dict(r, gold=None), 0)["gold"])
        self.assertEqual(original, before)
        self.assertEqual(r, chain.visible(original))
        for bad in (-1, 2, True):
            with self.assertRaises(ValueError):
                chain.project(r, bad)

    @patch("chain_policy.guard")
    def test_projected_supervision_cannot_see_the_next_shop_or_mask(self, _):
        def inspect(nxt, future):
            rows = [step(), nxt]
            with patch("actions.fit") as fit, patch("operations.fit") as rank:
                _, counts = chain.train(rows, [MENU, future], CARDS)
            x, mask, y = fit.call_args.args[1]
            purchases = [call.args[1] for call in rank.call_args_list if call.args[0] == "buy_slot"]
            return counts, x[-1], mask[-1], y[-1].item(), purchases

        moved = step("buy", True, shop=["B", "A"], boughtSlot=0, previousShopSlot=1,
                     strength=[60, 40], gold=7, allowed=["buy"])
        a = inspect(step("buy", True, previousShopSlot=1), MENU)
        b = inspect(moved, [{"kind": "buy", "cost": 0}])
        self.assertEqual(a[0]["projections"], 1)
        self.assertTrue(torch.equal(a[1], b[1]))
        self.assertTrue(a[2].all() and b[2].all())
        self.assertEqual(a[3], chain.BUY)
        self.assertEqual(a[4], b[4])
        self.assertEqual(b[4], [[(0, operations.buy_options(chain.visible(step()), CARDS, 0), 1)]])
        counts, *_, purchases = inspect(step("buy", True), MENU)
        self.assertEqual(counts["purchases"], 0)
        self.assertEqual(purchases, [])
        self.assertEqual(inspect(step("buy"), MENU)[0]["projections"], 0)

    def test_blind_plan_uses_predicted_slots_and_not_future_answers(self):
        weights = deepcopy(self.weights)
        # Force a planned purchase even though buying is not currently legal.
        weights["joint"][0]["bias"][chain.BUY] = 100
        for name in ("sell_slot", "buy_slot"):
            weights[name]["w"].zero_()
            weights[name]["w"][0] = 1
        current = step(allowed=["sell", "refresh"])
        hidden = {k: v for k, v in current.items() if k not in ("label", "soldSlot")}
        expected = chain.predict(weights, [hidden], [MENU], CARDS)[0]
        self.assertEqual(expected["plan"], dict(sold=1, follow=chain.BUY, target=1))
        following = [
            (step("refresh", True, allowed=["refresh"]), [{"kind": "refresh", "cost": 0}]),
            (step("buy", True, shop=["B", "A"], strength=[90, 1], boughtSlot=0), MENU),
        ]
        for actual in ("refresh", "sell"):
            for future, menu in following:
                rows = [dict(current, label=actual, soldSlot=0, boughtSlot=0, previousShopSlot=0), future]
                original = deepcopy(rows)
                got = chain.predict(weights, rows, [MENU, menu], CARDS)
                self.assertEqual(got[0], expected)
                self.assertEqual(rows, original)

    def test_masks_and_missing_rankers(self):
        weights = dict(self.weights, sell_slot=None)
        rows = [step("refresh", allowed=["buy", "refresh"]), step()]
        for item in chain.predict(weights, rows, [MENU, MENU], CARDS).values():
            self.assertIsNone(item["plan"])
            for key in ("base", "context", "policy"):
                self.assertAlmostEqual(sum(item[key]), 1.)
                self.assertEqual(item[key][chain.UPGRADE], 0.)
                self.assertEqual(item[key][chain.SPELL], 0.)
        for allowed in ([], ["invalid"], ["refresh", "buy"]):
            with self.assertRaises(ValueError):
                chain.train([step(allowed=allowed)], [MENU], CARDS)
        with self.assertRaises(ValueError):
            chain.predict(weights, rows, [MENU], CARDS)
