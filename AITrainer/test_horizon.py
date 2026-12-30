"""Synthetic cases. No live clients, user accounts or actual replay files."""
from dataclasses import replace
import json
from pathlib import Path
import sqlite3
import tempfile
from unittest import TestCase
from unittest.mock import patch

from directions import BUILD
from horizon_data import Board, Game, archives, board, catalog, recruit_notes
from horizon_policy import answer, evaluate, examples, fit, forecast, score, vector, window
from horizon_review import render
from horizon_run import display
from scene_guard import busy, check_scene


CORE = "BG25_354"
CARDS = {CORE:dict(name="提图斯"), "A":dict(name="亡语", mechanics=["DEATHRATTLE"])}


def game(group):
    rounds = {i:Board(i,2,life,("A",CORE),(stats-1,1),0)
              for i,(life,stats) in enumerate([(38,4),(35,7),(35,8),(35,19)],1)}
    return Game(group, group*100, group*100+80,rounds)


class HorizonTests(TestCase):
    def test_measures_net_life_and_current_to_future_stats(self):
        g = game(1)
        self.assertEqual(answer(g,1,1),(1,0))
        self.assertEqual(answer(g,1,2),(1,1))
        self.assertEqual(answer(g,2,1),(0,0))
        self.assertEqual(answer(g,2,2),(0,1))
        self.assertIsNone(answer(g,3,2))
        g.turns[3] = replace(g.turns[3],life=40)
        self.assertEqual(answer(g,1,2),(0,1))

    def test_no_bridging_missing_turn_or_empty_start(self):
        g = game(1)
        del g.turns[2]
        self.assertIsNone(window(g,1,2))
        self.assertIsNone(answer(g,1,1))
        g.turns[3] = Board(3,2,30,(),(),0)
        self.assertIsNone(answer(g,3,1))
        with self.assertRaises(ValueError):
            vector(g.turns[3],g.turns[1],CARDS)

    def test_only_friendly_start_and_hero_vitals(self):
        r = dict(id=1,players=[dict(id=2,health=38,tier=2)],
                 mine=[dict(card="A",attack=3,health=5,shield=True)],
                 damageToMine=3000,damage=-44,theirs=[{"private":"secret"}])
        self.assertEqual(board(r,2,CARDS),Board(1,2,38,("A",),(8,),1))
        self.assertIsNone(board(r,0,CARDS))
        self.assertIsNone(board(r,2,{}))
        self.assertIsNone(board(dict(r,players=r["players"]*2),2,CARDS))

    def test_no_self_enabling_or_unknown_prior_direction(self):
        b = Board(5,3,18,(CORE,),(10,),0)
        self.assertEqual(vector(b,None,CARDS)[6:9],(1,0,0))
        self.assertEqual(vector(game(1).turns[2],None,CARDS)[7],1)

    def test_future_corruption_does_not_change_a_prediction(self):
        g = game(2)
        def run():
            return evaluate([game(0),game(1),g],[2],CARDS,lambda:None)
        a,examples1,model1 = run()
        g.turns[3] = replace(g.turns[3],life=40,stats=(40,50))
        b,examples2,model2 = run()
        self.assertEqual(model1,model2)
        self.assertEqual(examples1[0][3],examples2[0][3])
        self.assertNotEqual(a["pooled"][2],b["pooled"][2])
        self.assertEqual(a["pooled"][2]["missing"],2)
        self.assertEqual(a["lowLife"][2],dict(eligible=0,missing=0))
        g.turns[4] = replace(g.turns[4],life=12)
        c,_,_ = run()
        self.assertEqual(c["lowLife"][2],dict(eligible=0,missing=1))

    def test_no_training_on_incomplete_or_overlapping_game(self):
        for end in (None,210,200):
            with self.assertRaises(ValueError):
                evaluate([game(0),replace(game(1),end=end),game(2)],[2],CARDS,lambda:None)
        with self.assertRaises(ValueError):
            evaluate([replace(game(0),end=110),game(1),game(2)],[2],CARDS,lambda:None)

    def test_balanced_prior_and_json_restore(self):
        g = game(1)
        rows = examples(g,1,CARDS)
        model = fit([[rows[0]]*5,[rows[1]]])
        saved = json.loads(json.dumps(model,allow_nan=False))
        def predict(m):
            return forecast(m,g.turns[2],g.turns[1],CARDS)
        self.assertEqual(predict(model),predict(saved))
        self.assertAlmostEqual(predict(model)["mean"][0],.5)
        stats = score([(predict(model),(1,0)),(predict(model),None)])
        self.assertAlmostEqual(stats["life_drop"]["brier"]["mean"],.25)
        self.assertEqual((stats["eligible"],stats["missing"]),(1,1))
        with self.assertRaises(ValueError):
            predict(dict(saved,fields=[]))

    def test_display_drops_identifiers_and_handles_truncated_tail(self):
        g = game(1)
        rows = display([(1,g,3,{})],{},CARDS)
        self.assertIsNone(rows[0]["frames"][2])
        self.assertNotIn("group",rows[0])
        rows[0]["frames"][0]["units"][0]["name"] = "</script><script>unsafe"
        page = render({},rows)
        self.assertNotIn("</script><script>unsafe",page)
        self.assertIn("default-src 'none'",page)
        self.assertEqual(json.loads(page.split('id="dataset">')[1].split('</script>')[0])["rows"],rows)


class SourceTests(TestCase):
    def test_limit_restored_and_reconnect(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            db = sqlite3.connect(root/"battlegrounds.sqlite")
            db.execute("create table bg_games (snapshot text)")
            for i in range(5):
                g = dict(mode="GT_BATTLEGROUNDS",clientBuild=BUILD,id=str(i),start=100*i,
                         duration=80,ended=True,me=1,rounds=[])
                if i == 0:
                    g["clientBuild"] = "older"
                if i == 2:
                    g["reconnectRound"] = 3
                if i == 4:
                    del g["rounds"]  # reserved. Decoding its turns would fail
                db.execute("insert into bg_games values (?)",(json.dumps(g),))
            db.commit()
            db.close()
            import hashlib
            (root/"restored-ids.json").write_text(json.dumps([hashlib.sha256(b"bg:3").hexdigest()]))
            games, skips = archives(root,2,CARDS)
            self.assertEqual([g.start for g in games],[100])
            self.assertEqual(skips,dict(restored=1,reconnect=1))
            with self.assertRaises(ValueError):
                catalog(root/"restored-ids.json")

    def test_hand_link_requires_same_instance_and_segment(self):
        g = game(1)
        g.turns[1] = replace(g.turns[1],cards=("A",), stats=(4,))
        a,u = dict(card="A",token=2),dict(card=CORE,token=3)
        buy = dict(group=1,turn=1,row=1,segment=1,status="confirmed",boundary="end",
                   kind="buy",target=u,allowed=["buy"],before=dict(shop=[u],gold=3),
                   after=dict(hand=[u],board=[a],gold=0))
        play = dict(group=1,turn=2,segment=1,status="confirmed",boundary="options",
                    kind="play",source=u,before=dict(hand=[u],gold=4),
                    after=dict(hand=[],board=[a,u],gold=4))
        def origin(action):
            return recruit_notes([buy,action],[g],CARDS)[1,2]["moves"][0]["origin"]
        self.assertTrue(recruit_notes([buy,play],[g],CARDS)[1,1]["moves"][0]["inHand"])
        self.assertEqual(origin(play),1)
        self.assertIsNone(origin(dict(play,segment=2)))
        self.assertIsNone(origin(dict(play,source=dict(u,token=4))))
        self.assertIsNone(origin(dict(play,before=dict(hand=[]))))
        misaligned = dict(play,after=dict(hand=[],board=[u,a],gold=4))
        self.assertNotIn((1,2),recruit_notes([buy,misaligned],[g],CARDS))


class SceneTests(TestCase):
    def test_avoid_play_and_transitions(self):
        self.assertTrue(busy(b"currMode=BACON nextMode=GAMEPLAY"))
        self.assertTrue(busy(b"currMode=GAMEPLAY nextMode=BACON"))
        self.assertTrue(busy(b"nextMode=HUB"))
        self.assertTrue(busy(b"currMode=GAMEPLAY_LOADING"))
        self.assertTrue(busy(b""))
        self.assertFalse(busy(b"currMode=GAMEPLAY nextMode=BACON currMode=BACON"))

    @patch("scene_guard.sys.platform","darwin")
    @patch("scene_guard.subprocess.run")
    def test_unknown_process_status_stops_work(self, run):
        run.return_value.returncode = 2
        with self.assertRaises(SystemExit):
            check_scene()
        run.return_value.returncode = 1
        check_scene()
