"""Synthetic checks for route probabilities, partial observations and pre-action inputs."""
import unittest
from unittest.mock import patch

import torch

import route_policy as rp
from test_operations import CARDS, step


MENU = rp.Menu((0, 2), None, 1, None)


class RoutePolicyTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        torch.set_num_threads(1)

    def test_zero_weights_and_partially_observed_sales(self):
        # Three first actions, two sale slots and three possible follow-ups per slot.
        for n in (1, 4):
            row = step(tier=6, shop=["A"]*n, strength=[4]*n, stars=[1]*n)
            prices = rp.Menu((2,)*n, None, 1, None)
            items = list(rp.batches([row], [prices], CARDS))
            routes = items[0][1]
            data = rp.tensors(items)
            w = dict(scene=data["scene"].new_zeros(data["scene"].size(1), 5),
                     objects=data["objects"].new_zeros(data["objects"].size(1)),
                     second=data["second"].new_zeros(5, data["second"].size(1)))
            scores = rp.logits(w, data)[0]
            self.assertEqual(scores.tolist(), rp.log_prior(routes))
            p = scores.softmax(0).tolist()
            masses, _ = rp.choose(routes, p)
            for value, expected in zip(masses, (1/3, 0., 1/3, 1/3, 0.), strict=True):
                self.assertAlmostEqual(value, expected)

            def mass(nxt):
                matched = rp.matching(routes, row, nxt)
                return sum(v for v, ok in zip(p, matched, strict=True) if ok)
            self.assertAlmostEqual(mass(None), 1/6)
            self.assertAlmostEqual(mass(step("buy", False, previousShopSlot=0)), 1/6)
            self.assertAlmostEqual(mass(step("spell", True)), 1/6)
            self.assertAlmostEqual(mass(step("buy", True)), 1/18)
            self.assertAlmostEqual(mass(step("buy", True, previousShopSlot=n-1)), 1/(18*n))

    def test_pool_targets_before_selecting_branch(self):
        routes = list(rp.enumerate_routes(step(), [False, False, True, True, False], MENU))
        # A pair of individually weaker leaves outranks both competing singletons.
        dist = [(q, .40 if q.action == rp.ROLL else .22 if q.sold == 1 and q.follow == rp.ROLL
                 else [.18, .20][q.target] if q.sold == 0 and q.follow == rp.BUY else 0.)
                for q in routes]
        for ordered in (dist, dist[::-1]):
            p, plans = rp.choose(*zip(*ordered))
            self.assertAlmostEqual(p[rp.SELL], .60)
            self.assertAlmostEqual(p[rp.ROLL], .40)
            self.assertEqual([q.action for q in plans], [rp.SELL, rp.ROLL])
            self.assertEqual((plans[0].sold, plans[0].follow, plans[0].target), (0, rp.BUY, 1))

    @patch("route_policy.guard")
    def test_predictions_ignore_current_answer_and_future(self, _):
        row = step()
        nxt = step("buy", True, previousShopSlot=1)
        w = rp.fit([row, nxt], [MENU, MENU], CARDS)
        hidden = {k: v for k, v in row.items() if k not in ("label", "soldSlot")}
        before = next(rp.batches([hidden], [MENU], CARDS))
        prediction = rp.predict(w, [hidden], [MENU], CARDS)[0]
        for current, future in ((row, nxt), (step("buy", boughtSlot=0),
                                            step("refresh", True, gold=9, shop=["B", "A"]))):
            menus = [MENU, rp.Menu((2, 1), None, 0, None)]
            self.assertEqual(next(rp.batches([current, future], menus, CARDS)), before)
            mass, plans = rp.predict(w, [current, future], menus, CARDS)[0]
            self.assertEqual(plans, prediction[1])
            for actual, expected in zip(mass, prediction[0], strict=True):
                self.assertAlmostEqual(actual, expected)

    @patch("route_policy.guard")
    def test_disabled_actions_and_padding_have_zero_mass(self, _):
        rows = [step(), step("refresh", allowed=["refresh", "buy"]), step(allowed=["sell"])]
        w = rp.fit(rows, [MENU]*3, CARDS)
        pred = rp.predict(w, rows, [MENU]*3, CARDS)
        self.assertEqual(list(pred), [0, 1])
        probabilities, routes = pred[1]
        self.assertAlmostEqual(sum(probabilities), 1.)
        self.assertEqual([q.action for q in routes], [rp.BUY, rp.ROLL])
        for kind in (rp.SELL, rp.SPELL, rp.UPGRADE):
            self.assertEqual(probabilities[kind], 0.)

    def test_prices_align_by_token_and_unknown_cost_is_not_free(self):
        before = dict(shop=[dict(token=2), dict(token=1)], spells=[dict(token=3)], gold=2)
        menu = rp.menu(before, [dict(kind="buy", targets=[1], cost=2),
                                dict(kind="buy", targets=[2], cost=0),
                                dict(kind="spell", targets=[3]), dict(kind="refresh", cost=3)])
        self.assertEqual(menu, rp.Menu((0, 2), None, None, None))
        r = step(spells=1)
        routes = list(rp.enumerate_routes(r, [True, True, True, True, False], menu))
        actual = [q for q in routes if q.sold is None]
        self.assertEqual([(q.cost, q.left) for q in actual], [(0, 2), (2, 0), (None, None), (None, None)])
        for q in routes:
            if q.sold is not None:
                self.assertTrue(q.assumed)
                self.assertEqual(q.left, None if q.cost is None else 3-q.cost)

    def test_reject_ambiguous_or_invalid_quote(self):
        before = dict(shop=[dict(token=1)], spells=[], gold=3)
        quote = dict(kind="buy", targets=[1], cost=2)
        with self.assertRaisesRegex(ValueError, "incomplete purchase"):
            rp.menu(dict(before, shop=[dict(token=1), dict(token=2)]), [quote])
        with self.assertRaises(ValueError):
            rp.menu(dict(before, spells=[dict(token=1)]), [])
        for prices in ([quote, quote], [dict(quote, targets=[2])], [dict(quote, targets=[1, 1])],
                       [dict(quote, cost=True)], [dict(quote, cost=-1)]):
            with self.subTest(prices=prices), self.assertRaises(ValueError):
                rp.menu(before, prices)

    def test_tier_six_respects_visible_upgrade(self):
        for upgrade in (False, True):
            r = step(tier=6)
            routes = list(rp.enumerate_routes(r, [True, False, True, True, upgrade], MENU))
            self.assertEqual(any(q.follow == rp.UPGRADE for q in routes), upgrade)
            _, _, second = rp.describe(r, CARDS, None, routes)
            self.assertEqual({f[-1] for f, q in zip(second, routes) if q.sold is not None}, {not upgrade})

    def test_sale_majority_and_tie(self):
        self.assertEqual(rp.conservative([.25, 0., .5, .25, 0.]), rp.BUY)
        self.assertEqual(rp.conservative([0., .23, .42, 0., .35]), rp.UPGRADE)
        self.assertEqual(rp.conservative([.24, 0., .51, .25, 0.]), rp.SELL)
