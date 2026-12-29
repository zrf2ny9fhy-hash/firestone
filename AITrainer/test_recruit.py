import pathlib
import tempfile
import unittest
from unittest.mock import patch

import torch

import recruit as r
from recruit_catalog import CATALOGS, verify


def row(group, target=1):
    return dict(group=group, turn=4, target=target, shop=["a", "b"], board=["a"],
                strength=[6, 2], base=[[1.] * 9, [0.] * 9])


class RecruitmentTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        torch.set_num_threads(1)

    def test_version_gate(self):
        key = "37.2.258741"
        library = dict(build=key, sha256=CATALOGS[key], minions=[])
        batch = dict(build=key, mode="GT_BATTLEGROUNDS")
        self.assertEqual(verify(batch, library), {})
        for bad in ("37.2.0", "37.2.258740", "unknown", "last-patch"):
            with self.assertRaises(ValueError):
                verify(dict(batch, build=bad), library)
        with self.assertRaises(ValueError):
            verify(dict(batch, mode="GT_BATTLEGROUNDS_DUO"), library)
        with self.assertRaises(ValueError):
            verify(batch, dict(library, sha256="wrong"))

    def test_game_groups(self):
        parts = r.partition([row(1), row(2), row(2), row(3)])
        self.assertEqual([[v["group"] for v in p] for p in parts], [[1], [2, 2], [3]])
        with self.assertRaises(ValueError):
            r.partition([row(1), row(2)])

    def test_no_leakage(self):
        cards = {"a": {"races": ["ALL"]}, "b": {"races": ["BEAST"]}}
        x = r.features(row(1), cards, {})
        self.assertTrue(torch.equal(x, r.features(row(1, 0), cards, {})))
        self.assertEqual(x[1, 10], 1)
        self.assertEqual(r.prior([[["a"], ["a"]], [["b"]]])["a"], r.prior([[["a"]], [["b"]]])["b"])
        with self.assertRaises(ValueError):
            r.tensors([row(1, -1)], {}, {})

    def test_padding(self):
        extra = row(2, 2)
        extra["shop"].append("c")
        extra["base"].append([1.] * 9)
        data = r.tensors([row(1), extra], {}, {})
        logits = r.predict(r.policy("linear"), data)
        self.assertEqual(logits[0, 2].item(), -torch.inf)
        self.assertTrue(torch.isfinite(logits[1, 2]))

    def test_label_applied_after_prediction_and_reset_between_games(self):
        logits = torch.zeros(3, 2, dtype=torch.float64)
        data = r.tensors([row(1), row(1), row(2)], {}, {})
        scores = r.sequential(logits, data, [1, 1, 2])
        self.assertTrue(torch.equal(scores[0], logits[0]))
        self.assertGreater(scores[1, 1], scores[1, 0])
        self.assertTrue(torch.equal(scores[2], logits[2]))
        self.assertTrue(torch.equal(logits, torch.zeros_like(logits)))

    @patch("recruit.check_scene")
    def test_holdout_cannot_change_weights(self, _):
        with tempfile.TemporaryDirectory() as temp:
            states = []
            for label in [0, 1]:
                folder = pathlib.Path(temp) / str(label)
                folder.mkdir()
                batch = dict(build="test", mode="solo", catalog="fixture", rows=[row(1), row(2), row(3, label)],
                             attempts=3, historicalBoards=[], legacyWeights=[0.] * 9)
                report = r.experiment(batch, {}, folder)
                self.assertTrue(report["reload_verified"])
                states.append(torch.load(folder / "candidate.pt", weights_only=True))
            self.assertEqual(states[0]["kind"], states[1]["kind"])
            self.assertEqual(states[0]["epochs"], states[1]["epochs"])
            for a, b in zip(states[0]["weights"], states[1]["weights"]):
                for name in a:
                    self.assertTrue(torch.equal(a[name], b[name]))
