from dataclasses import replace
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase
from unittest.mock import patch

import hand_data as hd
import hand_policy as hp
import hand_run as hr
from hand_review import render

CARDS = {"A": dict(type="MINION", name="甲", mechanics=["BATTLECRY"], races=["BEAST"]),
         "B": dict(type="BATTLEGROUND_SPELL", name="乙"),
         "C": dict(type="MINION", name="丙", races=["ALL"])}
A, B, C = [dict(card=k, token=i) for i, k in enumerate(CARDS, 1)]
PRE = dict(hand=[A, B], board=[C], shop=[], spells=[], tier=3, gold=2)
POST = dict(PRE, board=[], gold=3)
CTX = dict(prices=[dict(kind="refresh")], health=10, armor=5)
SALE = dict(kind="sell", status="confirmed", group=1, turn=3, segment=1, row=0, linked=False,
            before=PRE, after=POST, offered=[hd.SELL, "B", "A"], context=CTX,
            allowed=["refresh", "sell"], target=C)
PLAY = dict(kind="play", status="confirmed", group=1, turn=3, segment=1, before=POST,
            offered=["B", "A"], context=CTX, source=A, after=dict(POST, hand=[B], board=[A]))


def visible(before=PRE, options=("B", "A"), **kwargs):
    return hd.visible(before, options, CTX, 3, [], CARDS, **kwargs)


def drill(row, events):
    def guesses(m):
        return dict.fromkeys(("plain", "memory", "split", "sale", "typed"), hp.Prediction(0., m.choices))
    return hr.exercise((row, guesses(row.menu), guesses(row.forecast), 1, events), CARDS)


class Menus(TestCase):
    def test_card_id_not_token_order_or_multiplicity(self):
        m = visible()
        self.assertEqual(m, visible(dict(PRE, hand=[dict(B, token=88), dict(A, token=92)]), ["A", "B"]))
        self.assertEqual(m.choices, ("A", "B"))
        self.assertEqual(visible(options=["A"]).choices, ("A",))
        dup = dict(PRE, hand=[A, dict(A, token=11)])
        self.assertEqual(visible(dup).choices, ("A",))
        self.assertTrue(visible(dup).ambiguous)
        self.assertFalse(visible(dup, ["A", "A"]).ambiguous)
        self.assertTrue(visible(dict(PRE, board=[dict(A, token=8)])).ambiguous)
        with self.assertRaises(ValueError):
            visible(dict(PRE, hand=[A, A]))

    def test_scene_and_unknown_gold(self):
        m = visible(dict(PRE, gold=None), sold=0)
        self.assertEqual(len(m.features[0]), len(hd.TARGET+hd.RECENT))
        s = dict(zip(hd.SCENE+hd.MEMORY, m.scene, strict=True))
        self.assertTrue(s["unknown_gold"] and s["life_low"] and s["last_sell"])
        self.assertEqual(s["board"], 0)
        self.assertFalse(any(hd.sale_features(m)[6:10]))
        self.assertTrue(hd.sale_features(visible(sold=0))[8])
        for bad in (True, -1, 1):
            with self.assertRaises(ValueError):
                visible(sold=bad)
        self.assertEqual(PRE["board"], [C])

    def test_breaks_reset_history(self):
        self.assertTrue(hd.connected(SALE, PLAY))
        for change in [dict(status="unverified"), dict(turn=8), dict(group=2), dict(segment=2),
                       dict(gap=True), dict(before=PRE)]:
            self.assertFalse(hd.connected(SALE, dict(PLAY, **change)))
        action = dict(PLAY, kind="refresh", row=1, linked=False)
        self.assertFalse(hd.connected(SALE, action))
        self.assertTrue(hd.connected(SALE, dict(action, linked=True)))
        last = list(hd.examples([SALE, dict(PLAY, status="unknown"), PLAY], CARDS))[-1]
        self.assertIsNone(last.forecast)
        self.assertFalse(any(last.menu.scene[len(hd.SCENE):]))

    def test_forecast_is_independent_of_future_evidence(self):
        row = list(hd.examples([SALE, PLAY], CARDS))[-1]
        self.assertTrue(row.multi_sale)
        later = dict(POST, hand=[B], gold=5)
        alt = dict(PLAY, before=later, source=B, offered=["B"],
                   context=dict(CTX, prices=[dict(kind="upgrade")]))
        other = list(hd.examples([dict(SALE, after=later), alt], CARDS))[-1]
        self.assertEqual(row.forecast, other.forecast)
        self.assertNotEqual(row.menu, other.menu)
        self.assertNotEqual(row.card, other.card)
        with self.assertRaises(ValueError):
            list(hd.examples([SALE, dict(PLAY, offered=["B"])], CARDS))

    def test_previously_unavailable_card_never_credited(self):
        selling = dict(SALE, before=dict(PRE, hand=[]), offered=[hd.SELL])
        row = list(hd.examples([selling, PLAY], CARDS))[-1]
        self.assertEqual(row.forecast.choices, ())
        self.assertEqual(hp.predict({}, row.forecast).play, 0.)
        record = drill(row, [selling, PLAY])
        self.assertIsNone(record["prior"])
        self.assertTrue(record["newInstance"])
        self.assertEqual(record["answer"], 0)

    def test_recent_purchase_needs_same_instance(self):
        purchase = dict(SALE, kind="buy", target=A, before=dict(PRE, hand=[B]))
        row = list(hd.examples([purchase, PLAY], CARDS))[-1]
        self.assertTrue(all(row.menu.features[0][-5:-2]))
        other = list(hd.examples([dict(purchase, target=dict(A, token=10)), PLAY], CARDS))[-1]
        self.assertFalse(other.menu.features[0][-3])

    def test_catalog_mismatch(self):
        with TemporaryDirectory() as root:
            fake = Path(root)/"catalog.json"
            fake.write_text("[]")
            with self.assertRaisesRegex(ValueError, "catalog"):
                hd.catalog(fake)


class Training(TestCase):
    @patch("hand_run.check_scene")
    @patch("price_walkforward.guard")
    @patch("hand_policy.guard")
    def test_expanding_window_refits_without_evaluation_labels(self, *_):
        import torch
        def trial(last):
            events = [dict(e, group=g) for g in (1, 2, 3, 4)
                      for e in (SALE, last if g == 4 else PLAY)]
            with patch("hand_data.load", return_value=(events, [1, 2, 3, 4], 19, CARDS)):
                report, checkpoint, records, _ = hr.run(None, None)
            self.assertEqual([f["trainingRows"] for f in report["folds"]], [4, 6])
            self.assertEqual(report["reservedRows"], 19)
            self.assertEqual(checkpoint["trainingGroups"], 3)
            self.assertEqual(report["pooled"]["settled"]["split"]["n"], 2)
            return checkpoint["weights"], [(a, b) for _, a, b, *_ in records]
        w, predictions = trial(PLAY)
        changed, other = trial(dict(PLAY, source=B, after=dict(POST, hand=[A])))
        self.assertEqual(predictions, other)
        for model in ("plain", "memory"):
            for head in ("gate", "rank"):
                self.assertTrue(torch.equal(w[model][head], changed[model][head]))

    @patch("hand_run.check_scene")
    def test_output_directory_is_never_reused(self, _):
        with TemporaryDirectory() as folder:
            with self.assertRaisesRegex(ValueError, "unused"):
                hr.export(None, None, Path(folder))

    def test_type_head_only_reorders_mixed_candidates(self):
        import torch
        w = torch.zeros(len(hd.TYPE))
        base = hp.Prediction(.7, ("A", "B"))
        self.assertEqual(hp.with_type(w, visible(), base), base)
        w[0] = -1.
        self.assertEqual(hp.with_type(w, visible(), base), hp.Prediction(.7, ("B", "A")))
        lone = hp.Prediction(.7, ("A",))
        self.assertEqual(hp.with_type(w, visible(options=["A"]), lone), lone)
        self.assertEqual(hp.with_type(None, visible(), base), base)

    @patch("hand_policy.guard")
    def test_masked_heads_and_split(self, _):
        rows = list(hd.examples([SALE, PLAY], CARDS))
        rows.append(replace(rows[-1], menu=visible(options=["A"]), forecast=None, multi_sale=False))
        w = hr.train(rows)
        self.assertIsNone(w["forecast"])
        self.assertIsNone(w["kind"])
        self.assertEqual(w["plain"]["rank"].numel(), len(hd.TARGET))
        self.assertEqual(w["memory"]["gate"].numel(), len(hd.SCENE+hd.MEMORY))
        p = hr.predictions(w, rows[1].menu, "settled")
        self.assertEqual(p["split"].play, p["plain"].play)
        self.assertEqual(p["split"].order, p["memory"].order)
        self.assertEqual(p["split"], p["sale"])
        self.assertEqual(hp.predict(w["memory"], rows[-1].menu).order, ("A",))
        with self.assertRaises(ValueError):
            hp.fit(rows[1:], True)

    def test_scoring_separates_gate_and_conditional_rank(self):
        score = hp.grade([("A", hp.Prediction(.8, ("A",))), ("B", hp.Prediction(.4, ("B","A"))),
                          ("C", hp.Prediction(0., ())), (None, hp.Prediction(.9, ("A",)))])
        self.assertEqual([score[k] for k in ("n", "correct", "available", "multiple", "card",
                                            "playAndCard", "missed", "falsePlay")], [4, 1, 2, 1, 1, 1, 2, 1])

    def test_output_escapes_data_and_excludes_raw_records(self):
        row = list(hd.examples([SALE, PLAY], CARDS))[-1]
        obj = drill(row, [SALE, dict(PLAY, player="private_user")])
        page = render(hd.BUILD, [obj, dict(name="</script><script>")])
        self.assertNotIn("private_user", page)
        self.assertNotIn('"token"', page)
        self.assertEqual(page.count("</script>"), 1)
        self.assertIn("default-src 'none'", page)

    @patch("hand_run.check_scene", side_effect=SystemExit)
    def test_guard_before_reading_files(self, _):
        with self.assertRaises(SystemExit):
            hr.export(None, None, None)
