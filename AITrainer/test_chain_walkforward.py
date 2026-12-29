"""Counterexamples for two-step evaluation, report privacy and fold isolation."""
import json
from pathlib import Path
import tempfile
from unittest import TestCase
from unittest.mock import patch

import torch

from chain_policy import BUY, SELL, ROLL, combine_roll, ROLL_COLUMNS
import chain_walkforward as cw
from chain_review import render
from test_operations import step, CARDS
from test_price_walkforward import fixture


def prediction(choice, sell=0, follow=BUY, target=1):
    p = [.05, 0., .05, .05, 0.]
    p[choice] = .90
    return dict(streak=0, plan=dict(sold=sell, follow=follow, target=target),
                **{name: p for name in cw.MODELS})


class ChainEvalTests(TestCase):
    @classmethod
    def setUpClass(cls):
        torch.set_num_threads(1)

    def test_non_sales_at_breaks_are_not_ignored(self):
        rows = [step("buy"), step("sell"), step("refresh")]
        scores = {i: prediction(SELL) for i in range(3)}
        summary = cw.metrics(cw.reveal(rows, scores, CARDS, 1))
        self.assertEqual(summary["sales"]["models"]["policy"]["falsePositive"], 2)
        self.assertEqual(summary["plan"]["unobserved"], 1)
        self.assertEqual(summary["plan"]["n"], 0)

    def test_recheck_and_complete_chain_require_different_evidence(self):
        rows = [step(), step("buy", True, previousShopSlot=1)]*5
        preds = {i: prediction(SELL if i % 2 == 0 else BUY) for i in range(10)}
        preds[2] = prediction(ROLL)  # Right hypothesis, wrong decision.
        preds[4] = prediction(SELL, sell=1)
        preds[6] = prediction(SELL, follow=ROLL)
        preds[9] = prediction(ROLL)
        rows[9] = step("buy", True)  # Not mappable to the earlier shop.
        stats = cw.metrics(cw.reveal(rows, preds, CARDS, 1))
        self.assertEqual(stats["sellBuy"], dict(
            n=5, mapped=4, conditional=2, complete=1, offeredOnFullBoard=0, evidence={"unknown": 5},
            firstResult=dict(correct=1, decision=1, sold=1, follow=1, unmapped=1)))
        self.assertEqual(stats["recheck"], dict(n=5, before=4, after=4, gained=1, lost=1,
                                               sameSale=dict(n=4, before=3, after=3)))
        self.assertEqual(stats["plan"]["withDecision"], 2)
        self.assertEqual(stats["afterSell"]["base"]["n"], 5)

    def test_forced_followup_does_not_inflate_recheck(self):
        rows = [step(), step("buy", True, allowed=["buy"], previousShopSlot=1)]
        stats = cw.metrics(cw.reveal(rows, {0: prediction(SELL)}, CARDS, 1))
        self.assertEqual(stats["recheck"]["n"], 0)
        self.assertEqual(stats["plan"]["n"], 1)

    def test_retrospective_cost_must_match_exact_instance(self):
        target = dict(card="A", token=3)
        sale = dict(before=dict(gold=2, shop=[dict(card="A", token=1), target]),
                    context=dict(prices=[dict(kind="buy", targets=[1], cost=2)]))
        price = dict(kind="buy", targets=[3], cost=3)
        purchase = dict(target=target, before=dict(gold=3, board=[]), context=dict(prices=[price]))
        def reason():
            return cw.purchase_evidence(sale, purchase)["kind"]
        self.assertEqual(reason(), "exact")
        sale["before"]["shop"].pop()
        self.assertEqual(reason(), "unknown")
        sale["before"]["shop"].append(target)
        purchase["context"]["prices"].append(price)
        self.assertEqual(reason(), "unknown")
        sale["context"]["prices"][0]["targets"] = [3]
        self.assertEqual(reason(), "offered")

    def test_price_head_only_changes_after_roll(self):
        rows = [step("refresh"), step("buy", True), step("sell")]
        menus = [[dict(kind="refresh", cost=1)]] * len(rows)
        with patch("chain_policy.guard"):
            weights, _ = cw.policy.train(rows, menus, CARDS)
        scores = cw.policy.predict(weights, rows, menus, CARDS)
        self.assertEqual(scores[0]["prices"], scores[0]["policy"])
        self.assertNotEqual(scores[1]["prices"], scores[1]["policy"])
        self.assertEqual(scores[2]["prices"], scores[2]["policy"])

    def test_roll_reweights_only_eligible_rows_and_preserves_mask(self):
        logits = torch.tensor([[.0, -torch.inf, .0, .0, .0], [.0, -torch.inf, .0, .0, .0],
                               [.0, .0, .0, -torch.inf, .0]], dtype=torch.double)
        w = torch.zeros(len(ROLL_COLUMNS)+4, dtype=torch.double)
        masks = logits.isfinite().tolist()
        result = combine_roll(dict(w=w, b=torch.tensor(0.)), logits, [[0.]*37]*3, masks, [1, 0, 1])
        self.assertEqual(result[0, ROLL], .5)
        self.assertTrue(torch.equal(logits[1:].softmax(1), result[1:]))
        self.assertEqual(result[0, 1], 0)
        self.assertAlmostEqual(result[0].sum().item(), 1.)
        self.assertTrue(torch.equal(combine_roll(None, logits, [], [], []), logits.softmax(1)))

    @patch("chain_policy.guard")
    @patch("chain_walkforward.guard")
    def test_reserved_group_and_output(self, *_):
        files = fixture()
        for row in files["batch.json"]["actions"]["rows"][:-1]:
            row.update(boardStrength=[], boardStars=[], golden=[], protectedUnit=[], entered=[])
        # There is only a group id in the last group's trace. Reading labels would fail.
        with patch("chain_walkforward.read", side_effect=lambda folder, name: files[name]), \
                tempfile.TemporaryDirectory() as tmp:
            dest = Path(tmp)/"first"
            summary = cw.export(None, dest)
            self.assertEqual(summary["reservedRows"], 1)
            self.assertEqual(summary["pooled"]["overall"]["policy"]["n"], 2)
            self.assertEqual(json.loads((dest/"metrics.json").read_text()), summary)
            state = torch.load(dest/"last-fold.pt", map_location="cpu", weights_only=True)
            self.assertEqual(state["trainingGroups"], 3)
            self.assertEqual(state["task"], "offline-sale-projection")
            with self.assertRaises(ValueError):
                cw.export(None, dest)

    def test_report_does_not_copy_private_metadata_or_inject_html(self):
        examples = cw.reveal([step()], {0: prediction(SELL)}, CARDS, 1)
        examples[0]["shop"] = ["</script>危险", "B"]
        examples[0]["nickname"] = "private-data"
        html = render("37.2.258741", examples)
        self.assertNotIn("private-data", html)
        self.assertNotIn("</script>危险", html)
        self.assertIn('data-filter="changed"', html)
