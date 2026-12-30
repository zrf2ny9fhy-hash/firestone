from dataclasses import replace
import json
from unittest import TestCase
from unittest.mock import patch

from position_data import Start, Side, Episode, side, check_stats
from position_policy import (approve, candidates, vector, scenarios, fit, pick, select_rivals,
                             attack_first, utility, precedence, preserves)
from position_run import past, summary, evaluate, render

CARDS = {"small":{"name":"A"}, "big":{"name":"B","mechanics":["BACON_RALLY"]}}
UNITS = tuple(dict(card=key,attack=a,health=4,shield=False,reborn=False,taunt=False,
                   poison=False,venom=False,windfury=False,tier=1)
              for key,a in (("small",1),("big",7)))
BOARD = Start(5,10,(),Side(UNITS,2,20))
LOW = scenarios(BOARD)["five"]
WIN = dict(wins=1.,ties=0.,losses=0.,deaths=0.,taken=0.)
LOSS = dict(wins=0.,ties=0.,losses=1.,deaths=0.,taken=6.)
ORDERS = [(0,1),(1,0)]


def episode(group):
    return Episode(group, group*10, group*10+8, {5:BOARD}, {5:BOARD.mine})


def simulate(jobs, budget, stage):
    return [[WIN if order[0]==1 else LOSS for order in job["layouts"]] for job in jobs]


class PositionTests(TestCase):
    def test_no_extra_unit_or_teleport(self):
        seven = replace(BOARD,mine=Side(UNITS*3+UNITS[:1],2,20))
        orders = candidates(seven)
        self.assertEqual(len(set(orders)),22)
        self.assertEqual(orders[0],tuple(range(7)))
        for order in orders[1:]:
            self.assertEqual(sorted(order),list(range(7)))
            self.assertEqual(sum(i!=j for i,j in enumerate(order)),2)
        self.assertEqual(attack_first(BOARD), ORDERS[1])
        with self.assertRaises(ValueError):
            vector(BOARD,(1,1),CARDS)

    def test_life_changes_risk_not_cards(self):
        self.assertEqual(BOARD.mine.life,20)
        self.assertEqual(LOW.mine.units,BOARD.mine.units)
        x,y = (vector(b,ORDERS[1],CARDS) for b in (BOARD,LOW))
        self.assertNotEqual(x,y)
        self.assertEqual(vector(replace(LOW,cap=4),ORDERS[1],CARDS),x)
        self.assertEqual(vector(replace(LOW,cap=0),ORDERS[1],CARDS),y)
        self.assertLess(utility(dict(LOSS,deaths=1.)),utility(LOSS))

    def test_screen_veto(self):
        good = [LOSS,WIN]
        self.assertEqual(approve([good]),"insufficient")
        self.assertEqual(approve([good,good]),"swap")
        self.assertEqual(approve([good,good[::-1]]),"disagree")
        self.assertEqual(approve([good,[LOSS,dict(LOSS,deaths=.1)]]),"risk")
        tiny = [LOSS,dict(LOSS,taken=5.99)]
        self.assertEqual(approve([tiny,tiny]),"small")

    def test_roles_do_not_undo_existing_triggers(self):
        pairs = [
            ("TB_BaconUps_085","big",dict(races=["BEAST"])),
            ("BGS_071","BG29_611",{}),
            ("BGS_078","BGS_018",{}),
            ("big","BG25_354",dict(mechanics=["DEATHRATTLE"])),
            ("big","BG33_884",dict(mechanics=["BACON_RALLY"])),
            ("big","BG37_019",{}),
        ]
        for left,right,meta in pairs:
            units = (dict(UNITS[0],card=left,shield=True),dict(UNITS[1],card=right))
            start = replace(BOARD,mine=Side(units,2,20))
            cards = {left:meta, right:meta}
            edges = precedence(start,cards)
            self.assertEqual(edges,{(0,1)})
            self.assertTrue(preserves(ORDERS[0],edges))
            self.assertFalse(preserves(ORDERS[1],edges))
            self.assertTrue(preserves(ORDERS[1],{(1,0)}))
            model = fit([[(start,[LOSS,WIN])]]*2,cards)
            self.assertEqual(pick(model,start,cards,protect=False)[0],ORDERS[1])
            self.assertEqual(pick(model,start,cards)[0],ORDERS[0])

    def test_unrelated_pairs_remain_free(self):
        start = replace(BOARD,mine=Side((dict(UNITS[0],card="BGS_018"),UNITS[1]),2,20))
        cards = {"BGS_018":{}, "big":{"races":["MECHANICAL"]}}
        self.assertFalse(precedence(start,cards))
        self.assertTrue(preserves((2,1,0,3),{(1,3)}))

    def test_independent_sources(self):
        a,b,c = map(episode,range(3))
        self.assertEqual(past([a,b,c],c),[a,b])
        for bad in (replace(b,end=None),replace(b,start=8),replace(b,end=20),a):
            with self.assertRaises(ValueError):
                past([a,bad,c],c)
        # One rival per prior game, only within one turn.
        self.assertEqual(len(select_rivals(BOARD,[replace(a,rivals={4:BOARD.mine,5:BOARD.mine}),
                                                  replace(b,rivals={7:BOARD.mine})])),1)

    def test_fit_restore_and_balanced_games(self):
        examples = [(BOARD,[LOSS,WIN]),(LOW,[LOSS,WIN])]
        model = fit([examples,examples],CARDS)
        more = fit([examples*4,examples],CARDS)
        for start in (BOARD,LOW):
            order,gain = pick(json.loads(json.dumps(model)),start,CARDS)
            self.assertEqual(order,ORDERS[1])
            self.assertAlmostEqual(gain,pick(more,start,CARDS)[1])
        with self.assertRaises(ValueError):
            pick(dict(model,build="old"),BOARD,CARDS)
        flat = fit([[(BOARD,[WIN,WIN])]]*2,CARDS)
        self.assertEqual(pick(flat,BOARD,CARDS), (ORDERS[0],0.))

    @patch("position_run.check_scene")
    def test_opponent_only_revealed_after_freezing_and_no_double_count(self,_):
        a,b,c = map(episode,range(3))
        seen = []
        def mock(jobs,budget,stage):
            seen.append((stage, len(jobs),len(jobs[0]["layouts"])))
            return simulate(jobs,budget,stage)
        rep,rows,models = evaluate([a,b,c],[2],CARDS,mock)
        self.assertEqual(seen,[("train",2,2),("train",2,2),("screen",4,2),("audit",2,2)])
        self.assertEqual(rep["pooled"]["observed"]["screened"]["better"],1)
        self.assertEqual(rep["pooled"]["five"]["scored"],1)
        self.assertEqual(len(models),1)
        _,blind,other = evaluate([a,b,replace(c,rivals={})],[2],CARDS,simulate)
        self.assertEqual(models,other)
        self.assertEqual([{k:v for k,v in r.items() if k!="scores"} for r in rows],blind)
        self.assertEqual(summary(blind)["missing"],2)
        cards = dict(CARDS, small=dict(name="</script><script>bad"))
        rows[0]["units"][0]["name"] = cards["small"]["name"]
        html = render(dict(build=models[0]["build"],budgets=dict(audit=1024)), rows, models,
                      [a,b,c],[2],cards)
        self.assertIn("default-src 'none'",html)
        self.assertNotIn("</script><script>bad",html)
        parsed = json.loads(html.split('id="data">')[1].split("</script>")[0])
        self.assertEqual(len(parsed["rows"][0]["choices"]),2)
        self.assertNotIn("rivals",parsed["rows"][0])

    def test_validate_damage_caps_and_budget(self):
        result = dict(wins=0,ties=0,losses=128,deaths=0,taken=640)
        self.assertEqual(check_stats(result,128,5,10)["taken"],5)
        for bad in (dict(result,taken=641),dict(result,losses=127),dict(result,deaths=1),
                    dict(result,ties=-1),dict(result,wins=True)):
            with self.assertRaises(ValueError):
                check_stats(bad,128,5,10)

    def test_no_ids_and_no_dead_rival(self):
        record = dict(players=[dict(id=7,tier=2,health=10)],
                      theirs=[dict(u,id=991,enchantments=["x"]) for u in UNITS])
        rival = side(record,7,"theirs",CARDS)
        self.assertEqual([u["id"] for u in rival.units],[2000,2001])
        self.assertNotIn("enchantments",rival.units[0])
        record["players"][0]["health"] = 0
        self.assertIsNone(side(record,7,"theirs",CARDS))
