import unittest
from types import SimpleNamespace

import torch

from tavern_models import EntityPolicy, SeatPolicy
from tavern_train import BUILD, RULES, OFFSETS, schedule, validate, finish_with_bots
from tavern_audit import inventory


LAYOUT = dict(GLOBAL_F=53, N_QUESTS=3, QUEST_F=2, PENDING_KINDS=9, N_POWERS=2,
              N_SECRETS=5, MINION_F=31, ITEM_F=40, N_OPP=7, OPP_F=9,
              OBS_FLOATS=3227, OBS_CARDS=124, N_ACTIONS=245,
              **dict(zip(OFFSETS, [0, 8, 16, 23, 30, 46, 126, 196])))


class TavernTests(unittest.TestCase):
    def test_splits(self):
        s = schedule(16, 4, 24, 24, 48, start=5000)
        seeds = s["demonstrations"] + sum(s["rollouts"], []) + s["validation"] + s["test"]
        self.assertEqual(len(set(seeds)), len(seeds))
        self.assertEqual([sum(i % 8 == p for i in s["test"]) for p in range(8)], [6]*8)
        with self.assertRaises(ValueError):
            schedule(0, 4, 24, 24, 48)

    def test_version_and_schema(self):
        gym = SimpleNamespace(layout=lambda: LAYOUT, game_version=lambda: BUILD,
                              server_rules_version=lambda: RULES, N_ACTIONS=245,
                              OBS_FLOATS=3227, OBS_CARDS=124,
                              build_info=lambda: dict(source_hash="aabaff19d45b25ea"))
        self.assertEqual(validate(gym), LAYOUT)
        for k, v in dict(game_version=lambda: "37.2.258741", server_rules_version=lambda: "36.6.3",
                         N_ACTIONS=246, OBS_CARDS=123, OBS_FLOATS=3228,
                         layout=lambda: dict(LAYOUT, A_MOVE=197),
                         build_info=lambda: dict(source_hash="unverified")).items():
            with self.subTest(k=k), self.assertRaises(ValueError):
                validate(SimpleNamespace(**{**vars(gym), k:v}))

    def test_mask_and_gradient(self):
        for model in (SeatPolicy(LAYOUT, 16), EntityPolicy(LAYOUT, 16, 2, 4)):
            x = torch.zeros(2, 3227)
            ids = torch.zeros(2, 124, dtype=torch.int32)
            mask = torch.zeros(2, 245, dtype=torch.bool)
            with self.assertRaises(ValueError):
                model(x, ids, mask)
            mask[0, [0, 30, 244]] = True
            mask[1, 8] = True
            logits, value = model(x, ids, mask)
            self.assertEqual(tuple(logits.shape), (2, 245))
            self.assertEqual(logits[1].argmax().item(), 8)
            self.assertTrue(torch.isneginf(logits[~mask]).all())
            self.assertTrue(torch.isfinite(logits[mask]).all())
            self.assertTrue((value.abs() <= 1).all())
            (value.sum() + logits[mask].mean()).backward()
            self.assertTrue(all(torch.isfinite(p.grad).all() for p in model.parameters() if p.grad is not None))

    def test_absent_slots_cannot_change_valid_scores(self):
        x = torch.zeros(1, 3227)
        ids = torch.zeros(1, 124, dtype=torch.int32)
        mask = torch.zeros(1, 245, dtype=torch.bool)
        mask[0, :4] = True
        model = EntityPolicy(LAYOUT, 16, 1, 4).eval()
        expected = model(x, ids, mask)
        ids[:, 19:60] = 12
        ids[:, 75:] = 5
        torch.testing.assert_close(model(x, ids, mask), expected)

    def test_stalled(self):
        game = SimpleNamespace(is_over=lambda: False, needs_action=lambda seat: False)
        with self.assertRaises(RuntimeError):
            finish_with_bots(game, lambda: None)

    def test_inventory_compares_only_shared_pool_ids(self):
        left = dict(cards=[dict(kind="minion", pools=["minion"], id="a", tier=1, atk=2, hp=3),
                           dict(kind="minion", pools=[], id="b")])
        right = [dict(id="a", type="MINION", isBattlegroundsPoolMinion=True, techLevel=1,
                      attack=3, health=4), {}, dict(id="c", type="MINION", isBattlegroundsPoolMinion=True)]
        self.assertEqual(inventory(left, right), dict(simulator=1, client=2, shared=1,
                                                     stat_differences=1, tier=0, attack=1, health=1))

    def test_discovery_specialist_only_applies_to_discover(self):
        from tavern_branches import specialize, candidates
        import numpy as np
        model = SeatPolicy(LAYOUT, 16)
        x, ids = torch.zeros(2, 3227), torch.zeros(2, 124, dtype=torch.int32)
        x[0, 61], x[1, 63] = 1, 1
        mask = torch.zeros(2, 245, dtype=torch.bool)
        mask[:, 30:33] = True
        before, _ = model(x, ids, mask)
        specialize(model)
        self.assertTrue(all(k.startswith("discovery.") == p.requires_grad for k, p in model.named_parameters()))
        with torch.no_grad():
            model.discovery[-1].bias.add_(1)
        after, _ = model(x, ids, mask)
        torch.testing.assert_close(after[1], before[1])
        self.assertGreater(after[0, 30], before[0, 30])
        point = (x[0].numpy(), None, mask[0].numpy())
        self.assertEqual(candidates(point, np.random.default_rng(0)), ("discover", [30, 31, 32]))

    def test_exam_rejects_illegal_options_and_incomplete_sets(self):
        from tavern_exam import choose, check_coverage
        logits = torch.tensor([2., 3., -torch.inf, 5.])
        self.assertEqual(choose(logits, {"0":"A", "1":"B"}), "B")
        for options in ({"2":"C"}, {"-1":"D"}, {"4":"E"}, {}):
            with self.assertRaises(ValueError):
                choose(logits, options)
        with self.assertRaises(ValueError):
            check_coverage([dict(id="N1-000")]*72)

    def test_branch_keeps_source_unchanged(self):
        try:
            import taverngym as gym
        except ImportError:
            self.skipTest("TavernGym is optional")
        from tavern_branches import rollout
        if gym.game_version() != BUILD:
            self.skipTest("requires the current pinned sandbox engine")
        validate(gym)
        game = gym.Game(seed=5)
        action = game.bot_action(0)
        state = game.state_json()
        rank = rollout(game, 0, action, lambda: None)
        self.assertIn(rank, range(1, 9))
        self.assertEqual(game.state_json(), state)

    def test_paired_direction_and_length(self):
        from tavern_compare import paired
        result = paired([4, 5, 6], [3, 5, 8])
        self.assertEqual(result["better"], 1)
        self.assertEqual(result["equal"], 1)
        self.assertEqual(result["worse"], 1)
        self.assertAlmostEqual(result["delta"], 1/3)
        with self.assertRaises(ValueError):
            paired([1], [])

    def test_historical_requires_explicit_build(self):
        from tavern_train import HISTORICAL, ENGINES
        rules, _, signature = ENGINES[HISTORICAL]
        gym = SimpleNamespace(layout=lambda: LAYOUT, game_version=lambda: HISTORICAL,
                              server_rules_version=lambda: rules, N_ACTIONS=245,
                              OBS_FLOATS=3227, OBS_CARDS=124,
                              build_info=lambda: dict(source_hash=signature))
        with self.assertRaises(ValueError):
            validate(gym)
        self.assertEqual(validate(gym, HISTORICAL), LAYOUT)

    def test_catalog_projection_and_mapping(self):
        from tavern_cards import CardEmbedding, table
        gym = SimpleNamespace(N_CARDS=3, card_info=lambda i: ("ab"[i-1], "", "", i))
        def card(key, tier):
            return dict(id=key, kind="minion", races=[], keywords=["TAUNT"], tier=tier,
                        atk=1, hp=2, cost=3, armor=0)
        catalog = dict(meta=dict(client_version=BUILD), cards=[card("b", 2), card("a", 1)])
        facts = table(gym, catalog)
        self.assertGreater(facts[2, 0], facts[1, 0])
        self.assertEqual(facts[0].count_nonzero().item(), 0)
        ids = torch.nn.Embedding(4, 6, padding_idx=0)
        model = CardEmbedding(ids, facts)
        tokens = torch.tensor([0, 1, 2])
        torch.testing.assert_close(model(tokens), ids(tokens))
        model(tokens).sum().backward()
        self.assertGreater(model.projection.grad.abs().sum().item(), 0)
        self.assertNotIn("facts", model.state_dict())
        with self.assertRaises(ValueError):
            table(gym, dict(catalog, meta=dict(client_version="36.6.3.253932")))
        with self.assertRaises(ValueError):
            table(gym, dict(catalog, cards=[card("a", 1), card("a", 1)]))
        with self.assertRaises(ValueError):
            table(gym, dict(catalog, cards=[card("b", 3), card("a", 1)]))

    def test_large_pairs_disjoint_balanced_and_resumable(self):
        from tavern_large import SEEDS, BATCH, PER_REPLICA, lobbies, verify_block
        seeds = [s for k in SEEDS for i in range(PER_REPLICA//BATCH) for s in lobbies(k, i)]
        self.assertEqual(len(set(seeds)), 12288)
        self.assertEqual([sum(s % 8 == p for s in seeds) for p in range(8)], [1536]*8)
        scores = dict(games=2, first=1, top4=1, placements=[1, 8])
        row = dict(meta=dict(replica=42), seeds=[20000, 20001], control=scores, cards=scores)
        verify_block(row, row["meta"], row["seeds"])
        with self.assertRaises(ValueError):
            verify_block(row, dict(replica=43), row["seeds"])
        with self.assertRaises(ValueError):
            verify_block(row, row["meta"], [20001, 20000])
        scores["placements"] = [1, 9]
        with self.assertRaises(ValueError):
            verify_block(row, row["meta"], row["seeds"])
