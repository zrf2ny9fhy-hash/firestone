"""Check chronology, class leakage, slot recovery and the offline review boundary."""
from dataclasses import replace
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import torch

import chain_policy as chain
import directions
import route_policy as route
import shop_coach as coach
import shop_policy as shop
from shop_review import render
from test_operations import CARDS, step
from test_route_policy import MENU


def menus(rows):
    return [replace(MENU, situation=directions.assess(directions.BUILD, {}, chain.visible(r), CARDS))
            for r in rows]


class ShopTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        torch.set_num_threads(1)

    def test_matching_needs_two_groups_one_budget_and_common_alternative(self):
        origin = step()
        self.assertEqual(shop.contrasts([origin, step("buy")]), [])
        keep = step("buy", group=2)
        for change in (dict(gold=None), dict(gold=1), dict(tier=5), dict(allowed=["buy"]),
                       dict(label="spell", allowed=["sell", "spell"])):
            self.assertFalse(shop.contrasts([origin, dict(keep, **change)]))
        self.assertEqual(shop.contrasts([origin, keep, keep, origin]),
                         [(0, 1, route.BUY), (3, 2, route.BUY)])
        self.assertEqual(shop.contrasts([origin, keep, origin]), [(0, 1, route.BUY)])

    def test_contrast_pulls_in_the_correct_direction_and_ignores_rolls(self):
        rows = [step(), step("buy", group=2, spells=1, allowed=["buy", "spell", "sell"])]
        items = list(shop.enriched(rows, menus(rows), CARDS))
        data = route.tensors(items)
        scores = torch.zeros(data["index"].shape, requires_grad=True)
        loss = shop.contrast_loss(items, shop.contrasts(rows))(scores)
        loss.backward()
        for i, routes, _ in items:
            for j, q in enumerate(routes):
                sign = {route.SELL: -1, route.BUY: 1}.get(q.action, 0)
                self.assertEqual(scores.grad[i, j].sign().item(), sign if i == 0 else -sign)
            self.assertFalse(scores.grad[i, len(routes):].any())
        self.assertIsNone(shop.contrast_loss(items, []))
        with self.assertRaises(ValueError):
            shop.contrast_loss(items, [(0, 1, route.UPGRADE)])

    def test_history_stops_at_break_and_never_uses_current_choice(self):
        rows = [step("refresh"), step(linked=True), step("buy")]
        items = list(shop.enriched(rows, menus(rows), CARDS))
        extras = [x[2][0][-len(shop.EXTRA):] for x in items]
        self.assertEqual([x[shop.EXTRA.index("streak")] for x in extras], [0., .25, 0.])
        self.assertEqual([x[shop.EXTRA.index("new_battlecry")] for x in extras], [False, True, False])
        hidden = dict(rows[1])
        del hidden["label"], hidden["soldSlot"]
        prefix = [rows[0], hidden]
        self.assertEqual(list(shop.enriched(prefix, menus(prefix), CARDS)), items[:2])
        with self.assertRaises(ValueError):
            list(shop.enriched([rows[1]], menus([rows[1]]), CARDS))

    @patch("route_policy.guard")
    def test_conditional_fit_does_not_select_the_action_or_touch_validation(self, _):
        train = [step(), step("buy", True, previousShopSlot=1)]
        raw = list(route.batches(train, menus(train), CARDS))
        cond = list(shop.conditional_items(raw, train))
        self.assertEqual([{q.action for q in y} for _, y, _ in cond], [{route.SELL}, {route.BUY}])
        w = route.fit_decisions(train, cond)
        validation = [step("refresh"), step("buy", True)]
        items = list(route.batches(validation, menus(validation), CARDS))
        alt = route.predict_decisions(w, items)
        anchor = route.predict_decisions(route.fit_decisions(train, raw), items)
        combined = shop.rerank(anchor, alt)
        options = shop.slot_options(w, items, validation, CARDS)
        for i, (scores, plans) in combined.items():
            self.assertEqual(scores, anchor[i][0])
            self.assertEqual(plans, alt[i][1])
            self.assertEqual([p.action for p in plans], [route.BUY, route.SELL, route.ROLL])
            for q in plans:
                if q.action in options[i]:
                    slots = options[i][q.action]
                    j = max(range(len(slots)), key=lambda j: slots[j]["logit"])
                    self.assertEqual(j, q.sold if q.action == route.SELL else q.target)
        with self.assertRaises(ValueError):
            shop.rerank(anchor, {})
        with self.assertRaises(ValueError):
            route.fit_decisions(train, cond[::-1])

    def test_sales_require_a_link_exact_instance_and_correct_first_action(self):
        for linked, target, chosen, expected in [(False, 1, True, 0), (True, None, True, 0),
                                                 (True, 1, False, 0), (True, 1, True, 1)]:
            rows = [step(allowed=["sell", "refresh"]),
                    step("buy", linked, previousShopSlot=target, allowed=["buy"])]
            sale = route.Route(route.SELL, 0, route.BUY, 1, None, None, True)
            roll = route.Route(route.ROLL, None, None, None, 1, 1, False)
            p = .6 if chosen else .4
            stats = shop.grade(rows, {0: ([0., 0., p, 1-p, 0.], [sale, roll])})
            self.assertEqual(stats["complete"], expected)
            self.assertEqual(stats["sellBuy"], int(linked))
            self.assertEqual(stats["givenAction"]["sellBuy"], int(linked and target == 1))

    def test_roll_stop_requires_an_actual_choice(self):
        rows = [step("refresh", allowed=["refresh"]), step("buy", True, allowed=["buy", "sell"])]
        before = list(route.batches(rows, menus(rows), CARDS))[1][1]
        pred = {1: route.choose(before, [1/len(before)]*len(before))}
        self.assertEqual(shop.grade(rows, pred)["repeat"], [[0, 0], [0, 0]])
        rows[1]["allowed"].append("refresh")
        with self.assertRaises(ValueError):
            shop.grade(rows, pred)

    def test_export_escapes_card_names_and_excludes_log_metadata(self):
        r = step(identity="private-player", group=9876543)
        menu = menus([r])[0]
        cards = dict(CARDS, A=dict(name="</script><b>试</b>"))
        item = coach.exercise(r, menu, cards, 1, None, 0, ([0]*5, []), ([], []), {})
        page = render(directions.BUILD, [item])
        self.assertNotIn("private-player", page)
        self.assertNotIn("9876543", page)
        self.assertEqual(page.count("</script>"), 1)
        self.assertIn("default-src 'none'", page)
        self.assertIn(r"\u003c/script\u003e", page)

    def test_sale_review_only_reveals_linked_instances_in_the_same_turn(self):
        row = step()
        def review(nxt):
            return coach.exercise(row, menus([row])[0], CARDS, 1, None, 0,
                                  ([0]*5, []), ([], []), {}, nxt)["after"]
        self.assertIsNone(review(step("buy", False)))
        self.assertEqual(review(step("buy", True, previousShopSlot=0, boughtSlot=1)),
                         dict(action=route.BUY, target=0, listed=True))
        self.assertFalse(review(step("buy", True, allowed=["buy"]))["listed"])
        with self.assertRaises(ValueError):
            review(step("buy", True, turn=6))

    @patch("shop_coach.check_scene")
    def test_export_stops_before_read_and_refuses_overwrite(self, guard):
        with TemporaryDirectory() as temp, patch("shop_coach.run") as run:
            with self.assertRaises(ValueError):
                coach.export(Path(temp), Path(temp))
            guard.side_effect = SystemExit()
            with self.assertRaises(SystemExit):
                coach.export(Path(temp), Path(temp)/"new")
            run.assert_not_called()
