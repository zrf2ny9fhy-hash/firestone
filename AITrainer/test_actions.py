from collections import Counter
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import torch

import actions as a
from action_review import join
from recruit_catalog import CATALOGS


def example(group=1, label="buy", turn=1):
    return dict(group=group, label=label, turn=turn, allowed=["buy", "refresh"],
                gold=4, tier=1, hand=1, board=[], shop=["A"], spells=0, stars=[1], strength=[3])


class ActionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        torch.set_num_threads(1)
        cls.cards = {"A": {"id": "A", "races": ["BEAST"]}}

    def test_action_is_never_a_current_feature(self):
        x, mask, y = a.tensors([example(), example()], self.cards)
        u, other, _ = a.tensors([example(label="refresh"), example()], self.cards)
        self.assertTrue(torch.equal(mask, other))
        self.assertTrue(torch.equal(x[0], u[0]))
        self.assertFalse(torch.equal(x[1], u[1]))
        self.assertEqual(x.shape[1], len(a.FEATURES))

    def test_singletons_omitted_and_history_reset(self):
        rows = [dict(example(), allowed=["buy"]), example(), example(turn=2), example(group=2, turn=2)]
        x, _, _ = a.tensors(rows, self.cards)
        self.assertEqual(len(x), 3)
        self.assertEqual(x[:, -5:].sum(1).tolist(), [1, 0, 0])

    def test_join_excludes_seen_games_and_detects_drift(self):
        actions = [example(group=2), example(group=3)]
        for row in actions:
            row.update(shop=["A", "B"], strength=[3, 5])
        choices = [dict(actions[1])]
        self.assertEqual(join(actions, choices), {1: 0})
        choices[0]["shop"] = ["B", "A"]
        with self.assertRaises(ValueError):
            join(actions, choices)

    def test_option_mask(self):
        with self.assertRaises(ValueError):
            a.tensors([example(label="sell")], self.cards)
        x, mask, _ = a.tensors([example()], self.cards)
        net = a.model("linear")
        with torch.no_grad():
            net.bias[a.LABELS.index("sell")] = 1000
        scores = a.infer("linear", [net.state_dict()], x, mask)
        self.assertTrue(torch.equal(scores.isfinite(), mask))

    @patch("actions.check_scene")
    def test_holdout_does_not_change_parameters(self, _):
        build = "37.2.258741"
        lib = dict(build=build, sha256=CATALOGS[build], minions=list(self.cards.values()))
        saved = []
        with tempfile.TemporaryDirectory() as tmp:
            for answer in ["buy", "refresh"]:
                directory = Path(tmp) / answer
                directory.mkdir()
                rows = [example(), example(label="refresh"), example(group=2), example(group=3, label=answer)]
                audit = dict(rows=rows, attempts=dict(Counter(r["label"] for r in rows)), rejected={}, recovered={})
                report = a.run(dict(build=build, mode="GT_BATTLEGROUNDS", actions=audit), lib, directory)
                self.assertEqual(report["split_counts"], [2, 1, 1])
                saved.append(torch.load(directory/"action-policy.pt", weights_only=True))
        self.assertEqual(saved[0]["kind"], saved[1]["kind"])
        for left, right in zip(saved[0]["weights"], saved[1]["weights"]):
            for name in left:
                self.assertTrue(torch.equal(left[name], right[name]))
