"""Rules describe possibilities, separately from imitating a player's action."""
import unittest
from dataclasses import replace

import directions as d
from route_policy import BUY, SELL, Menu, Route
from test_operations import step


CARDS = {"A": {}, "B": {"mechanics": ["BACON_RALLY"]}, "C": {"mechanics": ["DEATHRATTLE"]},
         "D": {"mechanics": ["BATTLECRY"]}, "U": {"races": ["UNDEAD"]},
         "BG28_595": {}, "BG33_884": {}, "BG22_403": {}, "BGS_078": {"races": ["BEAST"]},
         "BGS_018": {"races": ["BEAST"], "mechanics": ["DEATHRATTLE"]}}
PRICE = Menu((3,), None, 1, None)


def situation(row, hp=30, armor=0):
    return d.assess(d.BUILD, dict(health=hp, armor=armor), row, CARDS)


def trial(row, hp=30, armor=0, price=PRICE, allowed=True):
    return situation(row, hp, armor).review(row, price, allowed)["ideas"][0]


class DirectionTests(unittest.TestCase):
    def setUp(self):
        self.row = step(board=["A", "B"], shop=["BG33_884"], strength=[8], gold=3)

    def test_risk_uses_armor_and_keeps_missing_vitals_unknown(self):
        self.assertTrue(trial(self.row, 12, 14)["trial"])
        self.assertFalse(trial(self.row, 12, 13)["trial"])
        self.assertFalse(trial(self.row, 12, 0)["trial"])
        self.assertIsNone(situation(self.row, 30, None).life)
        self.assertFalse(trial(self.row, 30, None)["trial"])
        self.assertFalse(trial(self.row, None, 40)["trial"])
        self.assertTrue(trial(dict(self.row, board=["B", "B"]), 16)["trial"])
        with self.assertRaises(ValueError):
            situation(self.row, True)
        with self.assertRaises(ValueError):
            situation(self.row, 20, -1)
        with self.assertRaises(ValueError):
            d.assess("different", {}, self.row, CARDS)

    def test_pressure_distinguishes_future_shop_from_this_fight(self):
        slow = dict(self.row, shop=["BG28_707"], board=["BG28_595", "A"])
        self.assertTrue(trial(slow, 26)["trial"])
        self.assertEqual(trial(slow, 15)["decision"], "暂缓慢成长")
        self.assertEqual(trial(self.row, 15)["decision"], "只比较本轮即战力")

    def test_deathrattle_multiplier_for_present_engine_is_not_a_pivot(self):
        wolf = dict(self.row, shop=["BG25_354"], board=["BGS_018", "B"])
        self.assertEqual(trial(wolf)["decision"], "沿原体系补强")
        self.assertEqual(trial(self.row)["decision"], "买入试转")

    def test_no_immediate_pivot_without_price_space_or_support(self):
        self.assertFalse(trial(self.row, allowed=False)["trial"])
        self.assertFalse(trial(self.row, price=replace(PRICE, buy=(None,)))["trial"])
        for override in [dict(gold=2), dict(hand=10), dict(board=[]), dict(board=["BG33_884", "B"])]:
            self.assertFalse(trial(dict(self.row, **override))["trial"])

    def test_never_trade_away_the_only_enabler_or_protected_carry(self):
        full = dict(self.row, board=["B"]+["A"]*6, boardStrength=[1, 2, 2]+[20]*4,
                    golden=[False, True]+[False]*5, protectedUnit=[False, False, True]+[False]*4)
        self.assertFalse(trial(full)["trial"])
        full["protectedUnit"][2] = False
        self.assertEqual(trial(full)["replace"], 2)
        sale = Route(SELL, 0, BUY, 0, 3, 1, True)
        _, features = situation(full).features(full, [sale])
        values = dict(zip(d.OBJECTS, features[0], strict=True))
        self.assertTrue(values["lose_support"])
        self.assertFalse(values["healthy_entry"])

    def test_different_resources_cannot_be_interchanged(self):
        self.assertEqual(d.support("BG37_876", ["C"], CARDS), 0)
        self.assertEqual(d.support("BG37_876", ["U", "C"], CARDS), 1)
        self.assertEqual(d.support("BG37_876", ["U"], CARDS), 0)
        cards = {"dual": {"races": ["PIRATE", "DEMON"]}, "any": {"races": ["ALL"]}, **CARDS}
        self.assertEqual(d.support("BG37_318", ["dual", "U", "any"], cards), 0)
        self.assertEqual(d.support("BG37_318", ["dual", "dual", "U"], cards), 1)

    def test_never_replace_the_only_source_of_self_damage(self):
        full = dict(self.row, shop=["BG26_523"], board=["BG26_174", "BG32_892"]+["A"]*5,
                    boardStrength=[2, 1]+[20]*5, golden=[False]*7, protectedUnit=[False]*7)
        self.assertTrue(trial(full)["supported"])
        self.assertFalse(trial(full)["trial"])
        full["boardStrength"][2] = 1
        self.assertEqual(trial(full)["replace"], 2)

    def test_current_positions_and_golden_ids(self):
        def tip(board):
            return " ".join(d.positioning(board, CARDS))
        self.assertIn("第 3 位移到小瞎眼", tip(["BG22_403", "A", "D"]))
        self.assertNotIn("移到小瞎眼", tip(["D", "BG22_403", "A"]))
        self.assertIn("第 2 位移到第 1 位之前", tip(["BG33_884", "B"]))
        self.assertIn("已排在核心前", tip(["B", "BG33_884"]))
        self.assertIn("先触发第 2 位", tip(["BGS_078", "C", "BGS_018"]))
        self.assertIn("先触发第 2 位", tip(["TB_BaconUps_135", "C", "BGS_018"]))
        self.assertNotIn("先触发第", tip(["BGS_078", "BGS_018", "C"]))
        self.assertEqual(d.normal("TB_BaconUps_109"), "BGS_041")
        self.assertEqual(d.normal("BG33_884_G"), "BG33_884")

    def test_controls_remove_the_other_source_and_its_interactions(self):
        def features(row, life, subset):
            current = replace(situation(row, life), subset=subset)
            return current.features(row, [Route(BUY, None, None, 0, 3, 0, False)])
        self.assertEqual(features(self.row, 8, "core"), features(self.row, 30, "core"))
        self.assertEqual(features(self.row, 30, "life"), features(dict(self.row, shop=["A"]), 30, "life"))
        self.assertNotEqual(features(self.row, 8, "both"), features(self.row, 30, "both"))

    def test_observed_choice_and_outcome_do_not_enter_situation(self):
        context = dict(health=30, armor=0, selected="secret", after=dict(health=0))
        altered = dict(self.row, label="buy", soldSlot=1, boughtSlot=0, outcome=1)
        self.assertEqual(situation(self.row), d.assess(d.BUILD, context, altered, CARDS))
        for core in d.IDEAS:
            with self.subTest(core=core):
                self.assertGreaterEqual(d.support(core, [], CARDS), 0)
