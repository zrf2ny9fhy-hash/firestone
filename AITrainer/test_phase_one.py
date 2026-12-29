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


class PhaseOneTests(unittest.TestCase):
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
