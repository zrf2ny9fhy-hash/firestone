"""CPU hand-vs-market decision and conditional hand ranking."""
from collections import Counter
from dataclasses import dataclass
import math

import torch
from torch.nn import functional as F

from hand_data import SCENE, MEMORY, TARGET, RECENT, SALE, TYPE, sale_features, type_features
from price_walkforward import guard, EPOCHS


@dataclass(frozen=True)
class Prediction:
    play: float
    order: tuple

    @property
    def chosen(self):
        return self.order[0] if self.play > .5 else None


def history_prior(train):
    """Smoothed binary prevalence and card selection per earlier appearance."""
    choices = [r for r in train if r.menu.decision]
    rate = (1+sum(r.card is not None for r in choices))/(2+len(choices))
    shown, used = Counter(), Counter()
    for r in train:
        if r.card is not None and len(r.menu.choices) > 1:
            shown.update(r.menu.choices)
            used[r.card] += 1
    return rate, {c:(1+used[c])/(2+n) for c, n in shown.items()}


def baseline(prior, menu):
    rate, scores = prior
    ranked = tuple(sorted(menu.choices, key=lambda c: scores.get(c, .5), reverse=True))
    return Prediction(rate if menu.decision else float(bool(ranked)), ranked)


def fit(train, memory):
    """No forecast labels in the optimizer. Fit on the actual available menus only."""
    guard()
    gate = [r for r in train if r.menu.decision]
    ranks = [r for r in train if r.card is not None and len(r.menu.choices) > 1]
    if not ranks or len({r.card is not None for r in gate}) < 2:
        raise ValueError("need independent examples of each decision")
    d = len(SCENE) + (len(MEMORY) if memory else 0)
    h = len(TARGET) + (len(RECENT) if memory else 0)
    x = torch.tensor([r.menu.scene[:d] for r in gate], dtype=torch.double)
    y = torch.tensor([r.card is not None for r in gate], dtype=torch.double)
    labels = torch.tensor([r.menu.choices.index(r.card) for r in ranks])
    width = max(len(r.menu.choices) for r in ranks)
    targets = torch.zeros(len(ranks), width, h, dtype=torch.double)
    blocked = torch.ones(len(ranks), width, dtype=torch.bool)
    for i, r in enumerate(ranks):
        n = len(r.menu.choices)
        targets[i, :n] = torch.tensor([v[:h] for v in r.menu.features], dtype=torch.double)
        blocked[i, :n] = False
    decision = torch.zeros(d, dtype=torch.double, requires_grad=True)
    rank = torch.zeros(h, dtype=torch.double, requires_grad=True)
    adam = torch.optim.Adam([decision, rank], lr=.035, weight_decay=.015)
    for epoch in range(EPOCHS):
        if epoch % 8 == 0:
            guard()
        loss = (F.binary_cross_entropy_with_logits(x @ decision, y)
                + F.cross_entropy((targets @ rank).masked_fill(blocked, -torch.inf), labels))
        if not torch.isfinite(loss):
            raise ValueError("nonfinite hand loss")
        adam.zero_grad()
        loss.backward()
        adam.step()
    return dict(gate=decision.detach(), rank=rank.detach())


def predict(weights, menu):
    def score(key, features):
        return sum(w*v for w, v in zip(weights[key].tolist(), features[:len(weights[key])], strict=True))
    if not menu.choices:
        if not menu.market:
            raise ValueError("no choices")
        return Prediction(0., ())
    p = 1/(1+math.exp(-score("gate", menu.scene))) if menu.market else 1.
    ordered = sorted(zip(menu.choices, menu.features, strict=True),
                     key=lambda entry: score("rank", entry[1]), reverse=True)
    return Prediction(p, tuple(k for k, _ in ordered))


def fit_sale(train, forecast):
    """Learn the post-sale timing only on earlier contiguous sale pairs."""
    samples = [(r.forecast if forecast else r.menu, r.card is not None)
               for r in train if r.forecast is not None]
    choices = [(sale_features(m), label) for m, label in samples if m.decision]
    return fit_binary(choices, len(SALE))


def fit_type(train):
    choices = [(type_features(r.menu), r.card in r.menu.minions)
               for r in train if r.card is not None and r.menu.mixed]
    return fit_binary(choices, len(TYPE))


def fit_binary(choices, width):
    guard()
    if len({label for _, label in choices}) < 2:
        return None
    x = torch.tensor([v for v, _ in choices], dtype=torch.double)
    y = torch.tensor([label for _, label in choices], dtype=torch.double)
    w = torch.zeros(width, dtype=torch.double, requires_grad=True)
    optimizer = torch.optim.Adam([w], lr=.035, weight_decay=.015)
    for epoch in range(EPOCHS):
        if epoch % 8 == 0:
            guard()
        loss = F.binary_cross_entropy_with_logits(x @ w, y)
        optimizer.zero_grad()
        loss.backward()
        optimizer.step()
    if not torch.isfinite(w).all():
        raise ValueError("nonfinite binary weights")
    return w.detach()


def with_sale(gate, menu, base):
    if gate is None or not menu.decision:
        return base
    z = sum(w*v for w, v in zip(gate.tolist(), sale_features(menu), strict=True))
    return Prediction(1/(1+math.exp(-z)), base.order)


def with_type(weights, menu, base):
    """Stable reorder. No candidate is deleted and timing is unchanged."""
    if weights is None or not menu.mixed:
        return base
    z = sum(w*v for w, v in zip(weights.tolist(), type_features(menu), strict=True))
    if z == 0:
        return base
    minions = menu.minions
    ordered = sorted(base.order, key=lambda c: (c in minions) != (z > 0))
    return Prediction(base.play, tuple(ordered))


def grade(results):
    """Rank scores are conditional on playing, and never credit a single forced card."""
    cm = [[0, 0], [0, 0]]
    joint = available = multiple = hits = top3 = 0
    loss = 0.
    for answer, pred in results:
        actual, picked = answer is not None, pred.chosen is not None
        cm[int(actual)][int(picked)] += 1
        joint += actual and answer == pred.chosen
        loss -= math.log(max(1e-12, pred.play if actual else 1-pred.play))
        if actual and answer in pred.order:
            available += 1
            if len(pred.order) > 1:
                multiple += 1
                hits += answer == pred.order[0]
                top3 += answer in pred.order[:3]
    n = sum(map(sum, cm))
    return dict(n=n, correct=cm[0][0]+cm[1][1], plays=sum(cm[1]), falsePlay=cm[0][1], missed=cm[1][0],
                playAndCard=joint, available=available, multiple=multiple, card=hits, top3=top3,
                nll=loss/n if n else None)
