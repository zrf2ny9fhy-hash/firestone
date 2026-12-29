import unittest

import torch

import actions
from observer import infer, visible, annotate
from price_probe import price_vector
from stream_policy import validate_row


def state(**keys):
    return dict(dict(gold=2, tier=2, hand=[], shop=["a","b"], spells=["x"],
                     board=["c","d","e"], frozen=False), **keys)


class ObserverTests(unittest.TestCase):
    def test_no_click_or_unknown(self):
        a = state()
        for post in (a, None, state(gold=None), state(board=["c", ""]), state(gold=1)):
            self.assertEqual(infer(a, post)["kind"], "unknown")

    def test_order(self):
        a = state()
        self.assertIsNone(infer(a, state(board=["c","e","d"]))["slot"])
        m = infer(a, state(board=["e","c","d"]))
        self.assertEqual((m["kind"], m["slot"], m["destination"]), ("move",3,1))

    def test_same_card_no_identity_leak(self):
        card = dict(card="a", token=11)
        a = visible(state(shop=[card,dict(card,token=5)],board=[],spells=[]))
        b = visible(state(shop=[card],board=[],spells=[],hand=[dict(card,token=5)]))
        self.assertEqual(infer(a,b),dict(kind="buy",card="a",slot=None))

    def test_spell_or_refresh(self):
        self.assertEqual(infer(state(),state(spells=[], hand=["x"], gold=0))["kind"],"spell")
        self.assertEqual(infer(state(),state(shop=["x","y"],gold=1))["kind"],"refresh")
        self.assertEqual(infer(state(),state(tier=3,gold=0))["kind"],"upgrade")
        self.assertEqual(infer(state(),state(frozen=True))["kind"],"freeze")

    def test_intent_must_be_retrospective_and_contiguous(self):
        a = state()
        b = state(board=["c","e"],gold=3)
        c = dict(b, hand=["a"], shop=["b"],gold=0)
        steps = [dict(before=a,after=b,usable=True,continuous=False),
                 dict(before=b,after=c,usable=True,continuous=False)]
        annotate(steps)
        self.assertEqual(steps[0]["observation"]["intent"],"unknown")
        steps[1]["continuous"]=True
        annotate(steps)
        self.assertEqual(steps[0]["observation"]["intent"],"inferred")
        steps[1]["after"]=dict(c,gold=1)
        annotate(steps)
        self.assertEqual(steps[0]["observation"]["intent"],"unknown")

    def test_prices_keep_missing_separate_from_zero(self):
        values=[dict(kind="spell",cost=0),dict(kind="spell",cost=3)]
        self.assertEqual(price_vector(state(),values),price_vector(state(),values[::-1]))
        self.assertEqual(price_vector(state(),values)[:4],[True,0,True,False])
        self.assertEqual(price_vector(state(),values+[dict(kind="spell")])[:4],[False,0,False,False])

    def test_same_logits_at_initialization(self):
        x=torch.ones(2,len(actions.FEATURES),dtype=torch.double)
        mask=torch.ones(2,5,dtype=torch.bool)
        y=torch.tensor([0,1])
        def predict(x):
            return actions.infer("mlp",actions.fit("mlp",(x,mask,y),0),x,mask)
        torch.testing.assert_close(predict(x),predict(torch.cat((x,x),dim=1)))

    def test_only_verified_actor_enters_imitation(self):
        r=dict(reviewed=True,build="b",creator="a",source="s",game="g",rights_ref="local",
               frame_ms=[100,250,400],action_ms=500,legal=[1,8],target=8,split="train",
               view="self",outcome_confirmed=True)
        validate_row(r,"b")
        for other in (dict(view="unknown"),dict(view="spectator"),dict(outcome_confirmed=False),
                      dict(reviewed=False),dict(action_ms=400)):
            with self.assertRaises(ValueError):
                validate_row(dict(r,**other),"b")
