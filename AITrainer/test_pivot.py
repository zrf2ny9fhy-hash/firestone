"""Exact targets, sale budgets, chronology and independent combat arms."""
from dataclasses import replace
import json
from unittest import TestCase
from unittest.mock import patch

import torch
import directions
import pivot_lab as lab
import pivot_walkforward as walk
from pivot_review import render
from pivot_followup import followups, verify_lineups
from pathlib import Path
from test_operations import step

CARDS = {"A": {}, "B": {}, "D": {"mechanics": ["DEATHRATTLE"]}, "BG25_354": {},
         "BGS_018": {"mechanics": ["DEATHRATTLE"], "races": ["BEAST"]}}


class PurchaseUsageTest(TestCase):
    def setUp(self):
        a, b = (dict(card="A", token=i) for i in (1, 2))
        def state(gold, board, hand):
            return dict(gold=gold, board=board, hand=hand, shop=[], spells=[])
        def event(kind, before, after, **kw):
            return dict(kind=kind, group=1, segment=2, turn=3, boundary="end",
                        status="confirmed", before=before, after=after, **kw)
        h = state(0, [b], [a])
        p = state(0, [b,a], [])
        m = state(0, [a,b], [])
        self.buy = event("buy", {}, h, target=a, row=0)
        self.play = event("play", h, p, source=a)
        self.move = event("move", p, m, source=a)
        self.sell = event("sell", m, state(1, [b], []), target=a)
        self.steps = [self.buy,self.play,self.move,self.sell]

    def test_placement_and_gold(self):
        self.assertEqual(followups(self.steps[:1])[0], dict(result="hand", boughtGold=0))
        self.assertEqual(followups(self.steps[:3])[0],
                         dict(result="board", boughtGold=0, playedAt=2, lastSlot=1))
        self.assertEqual(followups(self.steps)[0],
                         dict(result="sold", boughtGold=0, playedAt=2, soldGold=1))

    def test_same_name_sale_is_different(self):
        other = self.move["after"]["board"][1]
        self.sell["target"] = other
        self.sell["after"]["board"] = [self.buy["target"]]
        self.assertEqual(followups(self.steps)[0]["result"], "board")

    def test_disconnect_or_next_turn_never_supplies_sale(self):
        for name in ("segment","group","turn"):
            events = self.steps[:3] + [dict(self.sell, **{name:5})]
            self.assertEqual(followups(events)[0]["result"], "board")

    def test_insufficient_evidence(self):
        for change in (dict(gap=True), dict(after=None), dict(status="incomplete"),
                       dict(boundary="interrupted"), dict(before={})):
            self.assertEqual(followups([self.buy,dict(self.play,**change)])[0]["result"], "unknown")
        self.play["after"]["board"][1] = dict(card="B", token=1)
        self.assertEqual(followups(self.steps[:2])[0]["result"], "unknown")

    def test_duplicate_rejected(self):
        with self.assertRaises(ValueError):
            followups([self.buy,self.buy])

    @patch("pivot_followup.subprocess.run")
    def test_end_of_recruitment_is_checked_separately(self, process):
        row = dict(group=1, turn=3, tier=2, gold=3, hand=0, board=["A"], shop=["A"],
                   boardStrength=[5], strength=[2], boughtSlot=0)
        purchases = {0:dict(usage=followups(self.steps)[0])}
        def check(events):
            return verify_lineups(Path(__file__), "1", events, [row], purchases)
        self.assertEqual(check([dict(self.buy,group=-1)]), {"missing":1})
        process.assert_not_called()
        process.return_value.stdout = b'["different"]'
        self.assertEqual(check(self.steps), {"different":1})
        self.assertEqual(purchases[0]["usage"]["result"], "sold")
        request = json.loads(process.call_args.kwargs["input"])
        self.assertEqual(request["checkBoards"], [["A"]])
        self.assertEqual(process.call_args.args[0][-1], "--verify-lineups")
        self.assertNotIn("boughtSlot", request["probes"][0])
        self.assertEqual(request["probes"][0]["layouts"], [])
        for invalid in (b'[]', b'[{"trials":[]}]', b'["different","same"]'):
            process.return_value.stdout = invalid
            with self.assertRaises(ValueError):
                check(self.steps)


def scene(board=("A", "BGS_018"), shop=("D", "BG25_354"), gold=5, life=30, cost=3, **kw):
    r = step("buy", board=list(board), shop=list(shop), hand=0, gold=gold,
             boardStrength=list(range(1, len(board)+1)), boardStars=[2]*len(board),
             protectedUnit=[False]*len(board), entered=[False]*len(board), golden=[False]*len(board),
             strength=[8]*len(shop), stars=[5]*len(shop))
    r.update(**kw)
    pre = dict(shop=[dict(token=i+1) for i in range(len(shop))], gold=gold, spells=[], hand=[])
    event = dict(before=pre, context=dict(health=life, armor=0, prices=[
        dict(kind="buy", cost=cost, targets=list(range(1,len(shop)+1)))]))
    return r, event, lab.frame(r, event, CARDS, directions.BUILD)


def proposals(f):
    return lab.alternatives(f, CARDS, 0, dict(learned=0))


class PurchaseTests(TestCase):
    @classmethod
    def setUpClass(cls):
        torch.set_num_threads(1)

    def test_unchanged_by_the_answer_or_future_opponent(self):
        row, event, f = scene()
        altered = lab.frame(dict(row, label="sell", boughtSlot=0, soldSlot=1),
                            dict(event, target={"token":2}, after=dict(gold=0), opponent="unseen"),
                            CARDS, directions.BUILD)
        self.assertEqual(f, altered)
        self.assertEqual(proposals(f), proposals(altered))
        payload = lab.request(f, proposals(f), 2, 0)
        self.assertFalse({"label","actual","opponent","boughtSlot","target","after"} & payload.keys())

    @patch("pivot_lab.guard")
    def test_variable_width_and_frozen_rule_control(self, _):
        row, _, f = scene()
        wide, _, g = scene(shop=("D", "BG25_354", "B"), boughtSlot=2)
        weights, count = lab.fit([row,wide], [f,g], CARDS)
        self.assertEqual(count, 2)
        self.assertEqual(len(weights), len(lab.FEATURES))
        for sample in (f,g):
            p = lab.rank(weights, sample, CARDS)
            self.assertAlmostEqual(sum(p["probs"]), 1.)
            self.assertEqual(len(p["probs"]), len(sample.view["shop"]))
        zero = torch.zeros_like(weights)
        result = lab.rank(zero, f, CARDS)
        self.assertEqual((result["learned"],result["priority"]), (0,1))
        self.assertEqual(result["probs"], [.5,.5])
        _, _, low = scene(life=10)
        self.assertEqual(lab.rank(zero, low, CARDS)["priority"], 0)
        with self.assertRaises(ValueError):
            lab.rank(zero, replace(f, allowed=frozenset(["sell"])), CARDS)

    def test_two_card_setup_must_keep_the_trigger_and_pay_for_both(self):
        full = ("A", "A", "A", "A", "A", "A", "A")
        _, _, f = scene(board=full, gold=4)
        layouts, plans = proposals(f)
        pair, = [p for p in plans if len(p["targets"]) == 2]
        self.assertEqual(pair["sold"], [0,1])
        self.assertEqual((pair["targets"], pair["cost"], pair["left"]), ([1,0],6,0))
        self.assertEqual(layouts[pair["base"]][-2:], [-2,-1])
        self.assertEqual(layouts[pair["moved"]][-2:], [-1,-2])
        self.assertEqual(len(layouts), len(set(map(tuple, layouts))))
        for seq in layouts:
            self.assertEqual(len(seq),7)
            self.assertEqual(len(set(seq)),7)
        for args in [dict(gold=3),dict(cost=1),dict(hand=9),dict(shop=("B","BG25_354"))]:
            _, _, blocked = scene(board=full, **args)
            self.assertFalse(any(len(p["targets"])==2 for p in proposals(blocked)[1]))
        self.assertFalse(proposals(replace(f,allowed=frozenset(["buy"]))))

    def test_protect_core_avoid_triples_and_duplicate_simulations(self):
        _, _, f = scene(board=("BGS_018",)+("A",)*6, gold=4)
        layouts, plans = proposals(f)
        self.assertTrue(all(0 in layout for layout in layouts))
        self.assertEqual(len(plans[1]["labels"]),2)
        _, _, protected = scene(board=("A",)*7, protectedUnit=[True]*7)
        self.assertFalse(proposals(protected))
        self.assertFalse(proposals(replace(f, hand=("D","D","BG25_354","BG25_354"))))
        self.assertFalse(proposals(replace(f, prices=replace(f.prices, buy=(None,None)))))

    def test_measure_conditional_and_complete_separately(self):
        sample = dict(actual=1, buy=True, original=0, learned=0, priority=1, routePriority=1, ideas=[dict(target=1)])
        rows = [sample, dict(sample,buy=False), dict(sample,actual=None)]
        s = walk.score(rows)
        self.assertEqual(s["available"],3)
        self.assertEqual(s["purchase"]["routePriority"],2)
        self.assertEqual(s["withDecision"]["routePriority"],1)
        self.assertEqual(s["core"]["n"],2)

    def test_simulation_requires_matched_layouts_and_trial_counts(self):
        t = dict(wins=512,losses=500,ties=12,deaths=5,taken=3100,engine="Firestone 2.1.7")
        x = dict(probe=0,layouts=[[0,1],[1,0]],plans=[dict(targets=[],base=0,moved=1)])
        for results in ([], [dict(trials=[t])], [dict(trials=[t,dict(t,wins=511)])],
                        [dict(trials=[t,dict(t,deaths=501)])], [dict(trials=[t,dict(t,engine="Basic estimate")])]):
            with self.assertRaises(ValueError):
                walk.attach([dict(x)],results)
        out = walk.attach([x],[dict(trials=[t,t])])
        self.assertEqual((out["layouts"], out["draws"], out["reordered"]), (2,2048,1))

    @patch("pivot_walkforward.subprocess.run")
    def test_stress_opponent_does_not_replace_missing_fight(self, process):
        from pathlib import Path
        t = dict(wins=1024, losses=0, ties=0, deaths=0, taken=0, engine="Firestone 2.1.7")
        plans = [dict(targets=[0,1], base=0, moved=0)]
        examples = [dict(probe=i, layouts=[[-1,-2]], plans=plans) for i in range(2)]
        process.return_value.stdout = json.dumps([dict(trials=[t]),dict(skipped="opponent",trials=[]),
                                                  dict(trials=[t]),dict(trials=[t])]).encode()
        a, b = walk.simulate(examples, [dict(stress=False)]*2, Path(__file__), directions.BUILD)
        self.assertEqual((a["spots"],b["spots"]), (1,2))
        self.assertEqual(a["skipped"], {"opponent":1})
        self.assertNotIn("trials",examples[1])
        self.assertIn("stress",examples[1])
        request = json.loads(process.call_args.kwargs["input"])
        self.assertEqual([r["stress"] for r in request["probes"]], [False,False,True,True])

    def test_review_escapes_payload_and_drops_internal_fields(self):
        row = dict(board=["</script>"], profile="private-data", ideas=[dict(target=1,raw="private-data")],
                   usage=dict(result="sold", token="private-data", source="private-data"))
        page = render(dict(build=directions.BUILD,combat={}),[row])
        self.assertNotIn("private-data",page)
        self.assertNotIn('["</script>"]',page)
        self.assertIn("default-src 'none'",page)
        self.assertEqual(json.loads(page.split('id="data">')[1].split("</script>")[0])["rows"][0]["board"],row["board"])
