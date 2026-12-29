import unittest
import torch

import budget as b
from test_operations import CARDS, step


def row(*args, **kwargs):
    kwargs.setdefault("allowed", ["sell", "buy", "refresh", "spell"])
    return dict(step(*args, **kwargs), spells=1, spellCards=["X"])


class BudgetTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        torch.set_num_threads(1)

    def test_no_future_mask_or_slot_in_projected_scores(self):
        plans = [{"sell_slot": 1}, {}]
        def project(r, following):
            data = b.samples([r, following], CARDS, {"X": 3}, plans)
            return next(p for p in data if p.task == "plan")
        x = project(row(), row("buy", True, gold=3))
        y = project(row(soldSlot=1), row("spell", True, allowed=["spell"], gold=10))
        self.assertNotEqual(x.target, y.target)
        self.assertEqual(x.x, y.x)
        self.assertEqual(x.mask, [True]*5)
        self.assertEqual(y.mask, x.mask)
        self.assertEqual(x.x[b.FEATURE_NAMES.index("spell_exact")], 1)

    def test_projection_does_not_change_original_or_assume_unknown_cost_free(self):
        r = row()
        x = b.features(r, CARDS, {}, [], 1)
        self.assertEqual(r["gold"], 2)
        self.assertEqual(r["board"], ["A", "B"])
        self.assertTrue(x[b.FEATURE_NAMES.index("spell_unknown")])
        self.assertFalse(x[b.FEATURE_NAMES.index("spell_in_budget")])
        r.pop("gold")
        x = b.features(r, CARDS, {"X": 1}, [], 0)
        self.assertTrue(x[b.FEATURE_NAMES.index("unknown_gold")])
        self.assertFalse(x[b.FEATURE_NAMES.index("spell_in_budget")])

    def test_reset_and_recheck_only_with_adjacent_action(self):
        data = b.samples([row(), row("buy"), row("refresh", True), row("spell")], CARDS, {})
        self.assertEqual({p.task for p in data}, {"ordinary"})
        self.assertFalse(data[-1].x[b.FEATURE_NAMES.index("recent_rolls")])
        data = b.samples([row(), row("refresh", True, allowed=["refresh"])], CARDS, {})
        self.assertEqual([p.task for p in data], ["ordinary", "plan", "recheck"])
        z = b.infer(b.fit("linear", data, 1), data)
        self.assertEqual(z[-1].isfinite().tolist(), [False, False, False, True, False])

    def test_negative_examples_for_precision_never_used_for_training(self):
        data = b.samples([row("refresh")], CARDS, {}, [{"sell_slot": 1}])
        self.assertEqual(data[-1].task, "hypothetical")
        with self.assertRaises(ValueError):
            b.fit("linear", data, 1)

    def test_roll_combines_other_actions(self):
        p = b.Point(1, [], [], b.ROLL, "roll")
        z, y = b.view(torch.tensor([[1., 1., 1., 2., 1.]]), [p], "roll")
        self.assertEqual(int(z.argmax()), 0)
        self.assertEqual(int(y[0]), 1)

    def test_feature_dimensions_and_ranker_validation(self):
        data = b.samples([row(), row("spell", True)], CARDS, {"X": 2})
        self.assertEqual(len(data[0].x), len(b.FEATURE_NAMES))
        for kind in ("linear", "mlp"):
            model = b.fit(kind, data, 2)
            scores = b.infer(model, data)
            for i, p in enumerate(data):
                torch.testing.assert_close(scores[i], b.infer(model, [p])[0])


if __name__ == "__main__":
    unittest.main()
