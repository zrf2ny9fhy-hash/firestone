"""Chronology, attribution and privacy checks for offline route comparison."""
import json
from pathlib import Path
import tempfile
from unittest import TestCase
from unittest.mock import patch

import torch

import route_walkforward as walk
from route_policy import BUY, SELL, ROLL, Route
from route_review import render
from test_chain_walkforward import prediction
from test_operations import CARDS, step
from test_price_walkforward import fixture


def proposed(choice, sold=0, target=1):
    return prediction(choice)["policy"], [
        Route(BUY, None, None, 1, 2, 0, False),
        Route(SELL, sold, BUY, target, 2, 1, True),
        Route(ROLL, None, None, None, 1, 1, False)]


class RouteWalkTests(TestCase):
    @classmethod
    def setUpClass(cls):
        torch.set_num_threads(1)

    def test_models_keep_their_own_decision_plan_and_recheck(self):
        rows = [step(), step("buy", True, previousShopSlot=1)] * 4
        old = {i: prediction(SELL if i % 2 == 0 else BUY) for i in range(8)}
        new = {i: proposed(ROLL) for i in range(8)}
        new[2] = proposed(SELL, sold=1)
        new[4] = proposed(SELL, target=0)
        new[6] = proposed(SELL)
        examples = walk.compare(rows, None, CARDS, old, new, 1)
        result = walk.metrics(examples)
        self.assertEqual(result["old"]["sellBuy"]["complete"], 4)
        self.assertEqual(result["new"]["sellBuy"]["firstResult"],
                         dict(decision=1, sold=1, target=1, correct=1))
        self.assertEqual(result["old"]["recheck"]["after"], 4)
        self.assertEqual(result["new"]["recheck"]["after"], 0)
        self.assertEqual((result["gained"], result["lost"]), (0, 5))
        self.assertEqual(result["conservative"]["complete"], 1)
        self.assertEqual(examples[0]["policy"], old[0]["policy"])

    def test_majority_only_changes_the_decision(self):
        rows = [step(), step("buy", True, previousShopSlot=1)]
        old = {0: prediction(SELL), 1: prediction(SELL)}
        p = [.4, 0., .45, .15, 0.]
        new = {i: (p, proposed(SELL)[1]) for i in range(2)}
        examples = walk.compare(rows, None, CARDS, old, new, 2)
        result = walk.metrics(examples)
        self.assertEqual(result["conservative"], dict(n=2, correct=1, sales=0, falseSales=0,
                                                       missedSales=1, sellBuy=1, complete=0))
        self.assertEqual(result["new"]["sellBuy"]["complete"], 1)
        self.assertEqual(result["new"]["sales"]["falsePositive"], 1)
        self.assertEqual(p, [.4, 0., .45, .15, 0.])

    def test_buy_type_is_not_an_exact_card_hit(self):
        rows = [step("buy", boughtSlot=i) for i in (0, 1, 1)]
        old = {i: prediction(BUY) for i in range(3)}
        new = {i: proposed(ROLL if i == 2 else BUY) for i in range(3)}
        examples = walk.compare(rows, None, CARDS, old, new, 1)
        examples[0]["outlook"] = dict(ideas=[dict(target=0)])
        self.assertEqual(walk.purchase_metrics(examples), dict(all=dict(n=3, action=2, exact=1),
                                                              core=dict(n=1, action=1, exact=0)))

    def test_incomplete_or_illegal_predictions_rejected(self):
        p, plans = proposed(SELL)
        for new in ({}, {0: (p, plans[1:])}, {0: ([.05, .05, .9, 0., 0.], plans)}):
            with self.assertRaises(ValueError):
                walk.compare([step()], None, CARDS, {0: prediction(SELL)}, new, 1)

    @patch("chain_policy.guard")
    @patch("route_policy.guard")
    @patch("route_walkforward.guard")
    def test_export_with_unreadable_reserved_labels(self, *_):
        files = fixture()
        for row in files["batch.json"]["actions"]["rows"][:-1]:
            row.update(boardStrength=[], boardStars=[], golden=[], protectedUnit=[], entered=[])
        for event in files["trace.json"]["events"][:-1]:
            event["context"]["prices"][0]["targets"] = [1]
        with patch("route_walkforward.read", side_effect=lambda folder, name: files[name]), \
                tempfile.TemporaryDirectory() as tmp:
            dest = Path(tmp)/"result"
            report = walk.export(None, dest)
            self.assertEqual(report["reservedRows"], 1)
            self.assertEqual(report["pooled"]["new"]["first"]["n"], 2)
            self.assertEqual(report["strategic"]["slices"]["known"]["n"], 0)
            self.assertEqual(report["strategic"]["controls"]["life"]["n"], 2)
            self.assertEqual(report["strategic"]["controls"]["core"]["n"], 2)
            self.assertEqual(json.loads((dest/"metrics.json").read_text()), report)
            model = torch.load(dest/"last-fold.pt", map_location="cpu", weights_only=True)
            self.assertEqual(model["trainingGroups"], 3)
            self.assertEqual(model["task"], "offline-route-ranking")
            self.assertEqual(model["weights"]["objects"].numel(), len(model["objects"]))
            self.assertEqual(model["strategic"]["weights"]["objects"].numel(),
                             len(model["objects"])+len(model["strategic"]["objectsExtra"]))
            self.assertIn('id="cautious"', (dest/"review.html").read_text())
            with self.assertRaises(ValueError):
                walk.export(None, dest)

    def test_review_redacts_metadata_in_nested_fields_and_escapes_card_text(self):
        row, = walk.compare([step()], None, CARDS, {0: prediction(SELL)}, {0: proposed(SELL)}, 1)
        row.update(shop=["</script>危险", "B"], nickname="private-data", evidence=dict(raw="private-data"))
        row["routes"][0]["token"] = "private-data"
        row["strategic"] = dict(new=row["new"], routes=row["routes"], extra="private-data")
        row["outlook"] = dict(health=12, armor=0, life=12, positions=[], ideas=[], raw="private-data")
        html = render("37.2.258741", [row])
        self.assertNotIn("private-data", html)
        self.assertNotIn("</script>危险", html)
        self.assertIn("default-src 'none'", html)
