import hashlib
import unittest
from opponents import MODE, crps, experiment

BUILD = "37.2.258741"


def game(n, **changes):
    unit = dict(card="A", attack=n, health=3, id=142, scripts={"42":5})
    row = dict(id=1, theirs=[unit], rival=2, damage=5)
    return dict(dict(id=f"Hearthstone_{n}", start=n*100, duration=30, ended=True, mode=MODE,
                     clientBuild=BUILD, me=1, rounds=[row, row]), **changes)


class OpponentTests(unittest.TestCase):
    def test_scope_and_private_fields(self):
        games = [game(1), game(2), game(3), game(4, mode="GT_BATTLEGROUNDS_DUO"),
                 game(5, clientBuild="other"), game(6, ended=False), game(7), game(1)]
        excluded = {hashlib.sha256(b"bg:Hearthstone_7").hexdigest()}
        bank, report = experiment(games, BUILD, excluded)
        self.assertEqual(report["boards"], 2)
        self.assertEqual(report["compared"], 1)
        self.assertEqual(bank["by_turn"][1][0], [dict(card="A", attack=1, health=3)])

    def test_heldout_and_overlapping_games_never_enter_bank(self):
        prior = [game(1), game(2), game(3, duration=500)]
        bank, _ = experiment(prior+[game(4)], BUILD, set())
        self.assertEqual(bank, experiment(prior+[game(5)], BUILD, set())[0])
        self.assertEqual(len(bank["by_turn"][1]), 2)
        with self.assertRaises(ValueError):
            experiment(prior+[game(4)], "latest", set())

    def test_reconnection_keeps_only_merged_game(self):
        games = [game(1), game(2, segments=["Hearthstone_1"]), game(3), game(4)]
        _, report = experiment(games, BUILD, set())
        self.assertEqual(report["training_games"], 2)

    def test_score_matches_pairwise_definition(self):
        values = [1., 2., 2., 4.]
        expected = sum(abs(v-3) for v in values)/4 - sum(abs(i-j) for i in values for j in values)/32
        self.assertAlmostEqual(crps(values, 3), expected)
