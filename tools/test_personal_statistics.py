import json
import sqlite3
import tempfile
import unittest
from contextlib import closing
from pathlib import Path

from personal_statistics import rebuild, read_db, report


class StatisticsTests(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        self.output = self.root / "out"

    def snapshot(self):
        return rebuild(self.root, self.output)

    def write_book(self, runs):
        (self.root / "arena-runs.json").write_text(json.dumps({"runs": runs}))

    def test_arena_counts_and_replay(self):
        game = dict(key="private-game-id", deck=["A"] * 30, won=True, draws=["A", "A", "B"])
        run = dict(id="private-run-id", mode="Underground", heroClass="Mage", season="S1", created=50,
                   games=[game, game, dict(key="2", won=False, draws=["B"]), dict(key="3")],
                   picks=[dict(offered=["A","B","C"], selected="A"), dict(offered=["B","C","D"], selected="A")])
        self.write_book([run,run])
        for _ in range(2):
            path = self.snapshot()
            self.assertNotIn(b"private-", path.read_bytes())
            with read_db(path) as db:
                self.assertEqual(db.execute("SELECT item,successes,samples FROM metrics WHERE metric='抽到胜率'").fetchall(),
                                 [("A",1,1)])
                self.assertEqual(db.execute("SELECT successes,samples FROM metrics WHERE metric='牌表完整率'").fetchone(), (1,2))
                self.assertEqual(db.execute("SELECT sum(successes),sum(samples) FROM metrics WHERE metric='选取率'").fetchone(), (1,3))
                self.assertEqual(db.execute("SELECT COUNT(*) FROM metrics WHERE metric='六胜档选取率' OR patch<>''").fetchone(), (0,))
        run["games"] += [dict(key=str(i), won=True) for i in range(10,15)]
        self.write_book([run,dict(run,id="other",mode="Arena",patch="new",games=[])])
        with read_db(self.snapshot()) as db:
            self.assertEqual(db.execute("SELECT mode,successes,samples FROM metrics WHERE item='B' AND metric='六胜档选取率'").fetchall(),
                             [("Underground",0,1)])

    def test_battlegrounds_segments_placement_and_duos(self):
        base = dict(id="main", mode="GT_BATTLEGROUNDS", ended=True, start=100,
                    offers=["H","H","Z"], hero="H", placement=3)
        games = [dict(base,segments=["main","piece"]),dict(base,id="piece"),
                 dict(base,id="duo",mode="DUO",placement=3),
                 dict(base,id="quit",placement=None,conceded=True,offers=[]),
                 dict(base,id="unfinished",ended=False)]
        with closing(sqlite3.connect(self.root/"battlegrounds.sqlite")) as db, db:
            db.execute("CREATE TABLE bg_games(ended INTEGER,snapshot BLOB)")
            db.executemany("INSERT INTO bg_games VALUES(?,?)",[(g["ended"],json.dumps(g)) for g in games])
        with read_db(self.snapshot()) as db:
            self.assertEqual(db.execute("SELECT metric,successes,samples FROM metrics WHERE metric IN ('前二率','前四率') ORDER BY successes").fetchall(),
                             [("前二率",0,1),("前四率",1,1)])
            self.assertEqual(db.execute("SELECT sum(successes),sum(samples) FROM metrics WHERE metric='名次记录率'").fetchone(), (2,3))
            self.assertEqual(db.execute("SELECT sum(successes),sum(samples) FROM metrics WHERE metric='选将率'").fetchone(), (2,4))

    def test_constructed_opening_impact_and_scope(self):
        with closing(sqlite3.connect(self.root/"tracker_stats.sqlite")) as db, db:
            db.executescript("""
                CREATE TABLE match_results(id,mode,rank,deck_id,won);
                CREATE TABLE live_openings(game_key,deck,card,kept,won);
                CREATE TABLE constructed_games(game_key,result_id,payload);
            """)
            for i,(rank,won,kept) in enumerate([("D5",1,1),("D5",0,0),("D4",1,1),("D5",None,0)]):
                game = dict(started=10,type="ranked",deck=dict(heroClass="Mage"), won=None if won is None else bool(won))
                db.execute("INSERT INTO match_results VALUES(?, 'Standard', ?, 'private-deck', ?)", (i,rank,won))
                db.execute("INSERT INTO live_openings VALUES(?,'private-deck','A',?,?)",(i,kept,won))
                db.execute("INSERT INTO constructed_games VALUES(?,?,?)",(i,i,json.dumps(game)))
            db.execute("INSERT INTO match_results VALUES(99,'Standard','D4','private-deck',0)")
        path = self.snapshot()
        self.assertNotIn(b"private-deck", path.read_bytes())
        with read_db(path) as db:
            self.assertEqual(db.execute("SELECT rank_band,impact_pp FROM opening_impact ORDER BY rank_band").fetchall(),
                             [("D4",None),("D5",100)])
            self.assertEqual(db.execute("SELECT sum(samples) FROM metrics WHERE metric='胜率'").fetchone(),(3,))
        self.assertIn("+100.0", report(path))
        self.assertIn("—", report(path))

    def test_bad_input_preserves_previous_result(self):
        self.write_book([dict(id="a",season="S",mode="Arena",heroClass="Mage",created=5,games=[dict(key="g",won=False)])])
        path = self.snapshot()
        before = path.read_bytes()
        self.write_book([])
        with self.assertRaises(ValueError):
            self.snapshot()
        (self.root/"arena-runs.json").write_text("{")
        with self.assertRaises(json.JSONDecodeError):
            self.snapshot()
        self.assertEqual(path.read_bytes(),before)


if __name__ == "__main__":
    unittest.main()
