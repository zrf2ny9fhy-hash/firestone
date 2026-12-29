from unittest import TestCase
from unittest.mock import patch

import torch

import actions
import price_walkforward as probe
from recruit_catalog import CATALOGS
from test_actions import example


def fixture():
    build = "37.2.258741"
    header = dict(build=build, mode="GT_BATTLEGROUNDS")
    events, rows = [], []
    for group in range(4):
        row = dict(example(group, "refresh"), spellCards=[], linked=False)
        before = dict(gold=4, tier=1, hand=[{}], board=[], shop=[dict(card="A", token=1)], spells=[])
        events.append(dict(group=group, turn=1, segment=0, row=group, kind="refresh",
                           boundary="end", optionOK=True, before=before, after=dict(shop=[dict(token=2)]),
                           context=dict(prices=[dict(kind="buy", cost=3), dict(kind="refresh", cost=1)])))
        rows.append(row)
    # Deliberately unusable reserved labels and evidence: only the group key may be read.
    rows.append(dict(group=4))
    events.append(dict(group=4, row=4))
    return {"batch.json": dict(header, rows=[], actions=dict(rows=rows)),
            "trace.json": dict(header, events=events),
            "library.json": dict(build=build, sha256=CATALOGS[build], minions=[dict(id="A")])}


class PriceWalkForwardTests(TestCase):
    @classmethod
    def setUpClass(cls):
        torch.set_num_threads(1)

    @patch("price_walkforward.guard")
    def test_prefixes_and_reserved_boundary(self, _):
        files = fixture()
        with patch("price_walkforward.read", side_effect=lambda folder, name: files[name]):
            review = []
            report = probe.run(None, review)
        self.assertEqual([row["fold"] for row in review], [1, 2])
        self.assertEqual(set(review[0]), {"fold", "turn", "tier", "gold", "hand", "board", "previous",
                                          "actual", "scores", "canRefresh"})
        self.assertTrue(review[0]["canRefresh"])
        self.assertEqual([(f["train_n"], f["valid_group"]) for f in report["folds"]], [(2, 2), (3, 3)])
        self.assertEqual(report["reserved_rows"], 1)
        for key in ("frequency", "base", "prices", "blend"):
            self.assertEqual(report["pooled"][key]["n"], 2)
        self.assertEqual(report["pooled"]["frequency"]["correct"], 2)
        self.assertEqual(report["followups"], {"sell": {"n": 0}, "refresh": {"n": 0}})

    def test_previous_only_from_immediately_adjacent_rows(self):
        def forced(label):
            return dict(example(label=label), allowed=[label])
        decision = dict(example(), linked=True)
        rows = [forced("sell"), decision, forced("refresh"), decision,
                forced("sell"), forced("upgrade"), decision]
        self.assertEqual(probe.previous_actions(rows), ["sell", "refresh", "upgrade"])
        # Never select on the current decision or look through a forced action.
        for answer in ("buy", "refresh"):
            rows[1] = dict(decision, label=answer)
            self.assertEqual(probe.previous_actions(rows), ["sell", "refresh", "upgrade"])
        for overrides in (dict(linked=False), dict(linked=1), dict(group=2), dict(turn=2)):
            self.assertEqual(probe.previous_actions([forced("sell"), dict(decision, **overrides)]), [None])
        self.assertEqual(probe.previous_actions([decision, example()]), [None, None])

    def test_followup_metrics_and_review_agree(self):
        rows = [dict(example(label="sell"), allowed=["sell"]), dict(example(), linked=True),
                dict(example(label="refresh"), allowed=["refresh"]), dict(example(), linked=True)]
        y = torch.tensor([0, 0])
        base = torch.tensor([[1., 0, 0, 0, 0], [0., 0, 0, 1, 0]])
        scores = dict(base=base, prices=base.flip(0), blend=base, frequency=base)
        review = probe.examples(rows, scores, 1)
        previous = [r["previous"] for r in review]
        self.assertEqual(previous, ["sell", "refresh"])
        summary = probe.followups(previous, scores, torch.ones_like(base, dtype=torch.bool), y)
        self.assertEqual(summary["sell"]["n"], 1)
        self.assertEqual(summary["sell"]["paired"]["lost"], 1)
        self.assertEqual(summary["refresh"]["paired"]["gained"], 1)

    def test_reject_unordered_groups_and_inconsistent_prices(self):
        files = fixture()
        batch, trace = files["batch.json"], files["trace.json"]
        rows = batch["actions"]["rows"]
        rows.reverse()
        with self.assertRaisesRegex(ValueError, "chronological"):
            probe.development(batch, trace)
        rows.reverse()
        trace["events"][1]["context"]["prices"].pop()
        with self.assertRaisesRegex(ValueError, "price menu"):
            probe.development(batch, trace)

    def test_single_option_skipped_and_paired_initialization(self):
        rows = [dict(example(), allowed=["buy"]), example(), dict(example(), linked=False)]
        x, wide, mask, y = probe.features(rows, {"A": {}}, [[0], [1], [2]])
        self.assertEqual(wide[:, -1].tolist(), [1, 2])
        self.assertEqual(x[:, -5].tolist(), [1, 0])
        self.assertTrue(torch.equal(wide[:, :-1], x))
        def initial(tensor):
            weights = actions.fit("linear", (tensor, mask, y), 0)
            return actions.infer("linear", weights, tensor, mask)
        self.assertTrue(torch.equal(initial(x), initial(wide)))

    def test_current_label_does_not_enter_features(self):
        def pair(answer):
            return probe.features([example(label=answer)], {"A": {}}, [[1, 2]])
        left, right = pair("buy"), pair("refresh")
        for a, b in zip(left[:3], right[:3]):
            self.assertTrue(torch.equal(a, b))
        self.assertFalse(torch.equal(left[3], right[3]))

    @patch("price_walkforward.guard")
    def test_blend_keeps_mask_and_averages_probabilities(self, _):
        features = probe.features([example(), example(label="refresh")], {"A": {}}, [[0], [1]])
        scores = probe.predict(features, features[:3])
        expected = (scores["base"].softmax(1) + scores["prices"].softmax(1)) / 2
        self.assertTrue(torch.allclose(scores["blend"].exp(), expected))
        self.assertTrue(torch.isneginf(scores["blend"][~features[2]]).all())
