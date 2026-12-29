import unittest

import actions
from phase_one import CATALOGS, audit, classify

A = dict(card="A", token=1)
B = dict(card="A", token=2)


def fixture():
    config = dict(build=next(iter(CATALOGS)), mode="GT_BATTLEGROUNDS")
    before = dict(gold=5, tier=2, hand=[], board=[], shop=[A, B], spells=[], frozen=[])
    after = dict(before, gold=2, shop=[A], hand=[B])
    event = dict(group=1, segment=1, turn=3, before=before, after=after, kind="buy",
                 target=B, optionOK=True, candidates=[A, B], boundary="end", row=0)
    common = dict(group=1, turn=3, board=[], shop=["A", "A"], strength=[1, 1])
    row = dict(common, label="buy", allowed=["buy", "refresh"], tier=2, gold=5, hand=0,
               spellCards=[], spells=0, stars=[1, 1], linked=False, boughtSlot=1)
    return dict(config, events=[event]), dict(config, actions=dict(rows=[row]),
                                              rows=[dict(common, target=1)])


def sale_then_buy(shop=(B, A)):
    trace, batch = fixture()
    buy = trace["events"][0]
    buy["row"] = 1
    unit = dict(card="C", token=3)
    before = dict(buy["before"], gold=4, board=[unit], shop=list(shop))
    sale = dict(buy, kind="sell", target=unit, candidates=[unit], before=before,
                after=buy["before"], row=0)
    trace["events"].insert(0, sale)
    row = batch["actions"]["rows"][0]
    sold = dict(row, label="sell", allowed=["sell", "buy"], board=["C"], gold=4,
                shop=[c["card"] for c in shop], soldSlot=0)
    del sold["boughtSlot"]
    batch["actions"]["rows"].insert(0, sold)
    row["linked"] = True
    return trace, batch


class PhaseOneTests(unittest.TestCase):
    def test_previous_shop_tracks_instances_across_reordering(self):
        trace, batch = sale_then_buy()
        buy = batch["actions"]["rows"][1]
        with self.assertRaisesRegex(ValueError, "previousShopSlot"):
            audit(trace, batch)
        buy["previousShopSlot"] = 0
        self.assertEqual(audit(trace, batch)["labels"], 2)
        for bad in (1, -1, 2, False, True, 0.0, None):
            with self.subTest(slot=bad), self.assertRaisesRegex(ValueError, "previousShopSlot"):
                buy["previousShopSlot"] = bad
                audit(trace, batch)

    def test_new_and_transformed_targets_have_no_previous_slot(self):
        for replacement in (dict(B, token=4), dict(B, card="D")):
            trace, batch = sale_then_buy((replacement, A))
            self.assertEqual(audit(trace, batch)["labels"], 2)
            batch["actions"]["rows"][1]["previousShopSlot"] = 0
            with self.assertRaisesRegex(ValueError, "previousShopSlot"):
                audit(trace, batch)

    def test_duplicate_shop_tokens_are_ambiguous(self):
        for duplicate in (B, dict(B, card="D")):
            trace, batch = sale_then_buy((B, duplicate))
            batch["actions"]["rows"][1]["previousShopSlot"] = 0
            with self.assertRaisesRegex(ValueError, "duplicate shop token"):
                audit(trace, batch)

    def test_previous_slot_requires_linked_purchase(self):
        trace, batch = sale_then_buy()
        sold, buy = batch["actions"]["rows"]
        buy["linked"] = False
        self.assertEqual(audit(trace, batch)["labels"], 2)
        for row in (sold, buy):
            row["previousShopSlot"] = 0
            with self.assertRaisesRegex(ValueError, "previousShopSlot"):
                audit(trace, batch)
            del row["previousShopSlot"]

    def test_matching_token_cannot_bridge_reconnect_or_intervening_event(self):
        for boundary in ("reconnect", "intervening", "gap"):
            trace, batch = sale_then_buy()
            sold, buy = trace["events"]
            batch["actions"]["rows"][1]["previousShopSlot"] = 0
            if boundary == "reconnect":
                buy["segment"] += 1
            elif boundary == "intervening":
                extra = dict(sold, kind="move", before=sold["after"])
                del extra["row"]
                trace["events"].insert(1, extra)
            else:
                sold["after"] = dict(sold["after"], gold=6)
            with self.subTest(boundary=boundary), self.assertRaisesRegex(ValueError, "link crosses"):
                audit(trace, batch)

    def test_same_name_is_not_same_instance(self):
        trace, batch = fixture()
        self.assertEqual(audit(trace, batch)["labels"], 1)
        event = trace["events"][0]
        event["candidates"] = [A]
        self.assertEqual(classify(event), "missing_target")
        event["candidates"] = [B]
        self.assertEqual(classify(event), "partial_menu")
        with self.assertRaises(ValueError):
            audit(trace, batch)

    def test_ranker_label_must_match_action_and_evidence(self):
        trace, batch = fixture()
        batch["rows"][0]["target"] = 0
        with self.assertRaisesRegex(ValueError, "target drift"):
            audit(trace, batch)
        batch["actions"]["rows"][0]["boughtSlot"] = 0
        with self.assertRaisesRegex(ValueError, "illegal target"):
            audit(trace, batch)

    def test_drag_and_choice(self):
        event = fixture()[0]["events"][0]
        state = dict(event["before"], board=[A, B], shop=[])
        move = dict(event, kind="move", before=state, after=state, source=B)
        self.assertEqual(classify(move), "unchanged")
        self.assertEqual(classify(dict(move, after=dict(state, board=[B, A]))), "confirmed")
        self.assertEqual(classify(dict(move, after=dict(state, board=[B]))), "ambiguous")
        self.assertEqual(classify(dict(event, kind="choice", after=None)), "selection")

    def test_no_training_across_breaks(self):
        for segment in (1, 2):
            trace, batch = fixture()
            trace["events"].append(dict(trace["events"][0], row=1, segment=segment))
            batch["actions"]["rows"].append(dict(batch["actions"]["rows"][0], linked=True))
            with self.assertRaisesRegex(ValueError, "link crosses"):
                audit(trace, batch)

    def test_unlinked_step_forgets_last_action(self):
        row = fixture()[1]["actions"]["rows"][0]
        x, _, _ = actions.tensors([row, dict(row, linked=True), row], {"A": {}})
        self.assertEqual(x[:, -len(actions.LABELS):].sum(1).tolist(), [0, 1, 0])

    def test_missing_or_incompatible_evidence(self):
        trace, batch = fixture()
        e = trace["events"][0]
        self.assertEqual(classify(dict(e, after=None)), "incomplete")
        self.assertEqual(classify(dict(e, boundary="interrupted")), "incomplete")
        self.assertEqual(classify(dict(e, optionOK=False)), "missing_option")
        self.assertEqual(classify(dict(e, after=e["before"])), "ambiguous")
        with self.assertRaises(ValueError):
            audit(dict(trace, mode="DUOS"), batch)
        with self.assertRaises(ValueError):
            audit(dict(trace, events=[]), batch)
