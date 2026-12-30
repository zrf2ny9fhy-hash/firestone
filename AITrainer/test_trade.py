from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase
from unittest.mock import patch

import numpy as np
import torch

import trade_corpus as tc
import trade_league as league
import trade_policy as tp
import trade_replicas as tr
import trade_value as tv
from tavern_train import BUILD, ENGINES


def state():
    x = [0.]*3227
    ids = [0]*124
    mask = [False]*245
    mask[0] = mask[1] = mask[8] = mask[9] = True
    x[33] = 1.
    for slot in range(7):
        ids[tp.BOARD_ID+slot] = slot+1
        mask[16+slot] = True
        x[tp.BOARD+slot*31] = 1.
        x[tp.BOARD+slot*31+1] = slot/10
    for j in range(2):
        k = tp.SHOP+40*j
        x[k] = x[k+1] = 1.
        x[k+10] = 1.
        ids[tp.SHOP_ID+j] = j+10
    return x, ids, mask


class TradePolicyTests(TestCase):
    def test_trade_remembers_target_and_rechecks(self):
        x, ids, mask = state()
        a, plan = tp.propose(x, ids, mask, 1, None, 0, 9)
        self.assertEqual(a, 16)
        self.assertEqual(plan, tp.Plan(9, 9, 11))
        self.assertIsNone(tp.follow(plan, 9, x, ids, mask))
        x[33] = 6/7
        self.assertEqual(tp.follow(plan, 9, x, ids, mask), 9)
        self.assertIsNone(tp.follow(plan, 10, x, ids, mask))
        mask[0] = False
        self.assertIsNone(tp.follow(plan, 9, x, ids, mask))
        mask[0], mask[9] = True, False
        self.assertIsNone(tp.follow(plan, 9, x, ids, mask))
        mask[9] = True
        ids[tp.SHOP_ID+1] = 10
        self.assertIsNone(tp.follow(plan, 9, x, ids, mask))

    def test_hand_plan_ignores_locked_and_doomed(self):
        x, ids, mask = state()
        ids[tp.HAND_ID] = 17
        x[tp.HAND+1] = 1.
        x[tp.HAND+10] = 5.
        def choose():
            return tp.propose(x, ids, mask, 1, None, 0, 9)[1]
        plan = choose()
        self.assertEqual(plan, tp.Plan(9, 52, 17))
        for field in (3, 6):
            x[tp.HAND+field] = 1.
            self.assertLess(choose().action, 16)
            x[tp.HAND+field] = 0.
        x[33] = 6/7
        self.assertIsNone(tp.follow(plan, 9, x, ids, mask))
        mask[52] = True
        self.assertEqual(tp.follow(plan, 9, x, ids, mask), 52)

    def test_value_changes_target_only_when_legal(self):
        x, ids, mask = state()
        terms = [(0., 0., 0.)]*20
        terms[10] = (1., 0., 0.)
        out = tp.propose(x, ids, mask, 1, terms, 20, 7)
        self.assertEqual(out[1].action, 8)
        mask[8] = False
        self.assertEqual(tp.propose(x, ids, mask, 1, terms, 20, 7)[1].action, 9)
        self.assertEqual(tp.propose(x, ids, mask, 1, terms, 20, 7),
                         tp.propose(x, ids, mask, 1, None, 0, 7))

    def test_spell_and_triple_avoid_sale(self):
        x, ids, mask = state()
        x[tp.SHOP+1] = 0.
        self.assertEqual(tp.propose(x, ids, mask, 8, None, 0, 8), (8, None))
        ids[tp.BOARD_ID:tp.BOARD_ID+2] = [11, 11]
        self.assertEqual(tp.propose(x, ids, mask, 1, None, 0, 8), (9, None))

    def test_hidden_observations_do_not_enter_purchase_ranking(self):
        x, ids, mask = state()
        terms = [(0., .1, .2)]*20
        expected = tp.propose(x, ids, mask, 1, terms, 20, 7)
        x[-500:], ids[-49:] = [123.]*500, [10000]*49
        self.assertEqual(expected, tp.propose(x, ids, mask, 1, terms, 20, 7))


class TradeTrainingTests(TestCase):
    def test_exact_lobby_partition(self):
        sets = [set(range(a+tc.BLOCK*i, a+tc.BLOCK*(i+1))) for a in (tc.TRAIN_START, tc.MIX_START)
                for shard in range(tv.REPLICAS) for i in tv.blocks(shard)]
        sets.extend([set(league.VALIDATE)] + [set(seeds) for seeds in league.POOLS.values()])
        sets.append(set(range(tr.START, tr.START+tv.REPLICAS*tr.SIZE)))
        self.assertEqual(len(set.union(*sets)), sum(map(len, sets)))
        self.assertEqual(sum(len(s) for s in sets[:2*tc.BLOCKS]), 12288)
        for seeds in league.POOLS.values():
            self.assertEqual(len({sum(s%8 == i for s in seeds) for i in range(8)}), 1)

    def test_turn_and_tribe_features(self):
        board = torch.zeros(2, 7, tc.WIDTH)
        board[:, :4, 20] = 1.
        board[:, 0, 1] = 2.
        x = torch.zeros(2, len(tc.GLOBAL))
        x[:, 0] = torch.tensor([.15, .8])
        stats, factors = tv.inputs(x, board)
        self.assertEqual(stats.shape, (2, 20))
        self.assertEqual(factors[0, 0].tolist(), [1., 1., .5])
        self.assertEqual(factors[1, 0].tolist(), [1., 0., .5])
        self.assertEqual(factors[0, 6, 2].item(), 0.)
        model = tv.BoardValue(5)
        ids = torch.zeros(2, 7, dtype=torch.int32)
        ids[:, 0] = 3
        model(x, stats, ids, factors).sum().backward()
        self.assertTrue(model.card.weight.grad[3].any())
        self.assertFalse(model.card.weight.grad[0].any())

    @patch("trade_value.BLOCK", 1)
    def test_wrong_build_parent_or_lobby_is_rejected(self):
        with TemporaryDirectory() as temp:
            folder = Path(temp)
            d = dict(build=BUILD, signature=ENGINES[BUILD][-1], seed=[tc.TRAIN_START],
                     seat=[3], turn=[5], place=[2], context=np.zeros((1,len(tc.GLOBAL))),
                     board=np.zeros((1,7,31)), ids=np.zeros((1,7), dtype=int))
            d["context"][0,0] = .25
            path = folder/"games-00.npz"
            np.savez(path, **d)
            tv.read_block(folder, 0, 5)
            with self.assertRaises(ValueError):
                tv.read_block(folder, 0, 5, "different")
            for bad in (dict(seed=[tc.MIX_START]), dict(build="other"), dict(place=[0]),
                        dict(ids=np.ones((1,7), dtype=int))):
                np.savez(path, **dict(d, **bad))
                with self.assertRaises(ValueError):
                    tv.read_block(folder, 0, 5)

    def test_frozen_scale_and_pair_checks(self):
        scores = {str(s): dict(places=[2, 4]) for s in league.SCALES}
        self.assertEqual(league.selected(scores), 20)
        scores["90"]["places"] = [1, 4]
        self.assertEqual(league.selected(scores), 90)
        good = dict(places=[1, 8], counts=dict(steps=8, planned=3, changed=1, follow_buy=2))
        league.check_batch(good, 2)
        with self.assertRaises(ValueError):
            league.check_batch(good, 3)
        for bad in (dict(places=[0, 8]), dict(counts=dict(steps=3, planned=1))):
            with self.assertRaises(ValueError):
                league.check_batch(dict(good, **bad), 2)


class TradeSimulatorTests(TestCase):
    def test_replay_and_script_parity(self):
        try:
            import taverngym as gym
        except ImportError:
            self.skipTest("requires pinned simulator")
        from tavern_train import play
        from types import SimpleNamespace
        guard = lambda: None
        model = SimpleNamespace(layout=tc.verify(gym))
        seeds = [1820101, 1820102]
        control = play(gym, model, seeds, guard, "script")[0]
        self.assertEqual(control["placements"], [tp.play(gym, s, None, None, guard)[0] for s in seeds])
        terms = [(0., 0., 0.)]*gym.N_CARDS
        for s in seeds:
            self.assertEqual(tp.play(gym, s, terms, 20, guard), tp.play(gym, s, None, 0, guard))
            rivals = [(None, 0), (terms, 16), (terms, 32), (terms, 64)]
            paired = tp.play(gym, s, terms, 20, guard, rivals)
            self.assertEqual(paired, tp.play(gym, s, terms, 20, guard, rivals))
            league.check_batch(dict(places=[paired[0]], counts=paired[1]), 1)
            samples = tc.outcomes(gym, s, guard, terms)
            self.assertTrue(samples)
            self.assertEqual(len(samples), len({(row[1], row[2]) for row in samples}))
