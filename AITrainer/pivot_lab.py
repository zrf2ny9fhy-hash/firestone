"""Select a shop slot independently of action type, then propose combat-only contrasts."""
from collections import Counter
from dataclasses import dataclass

import torch

from chain_policy import visible
from directions import IDEAS, Situation, assess, normal, support
from operations import BUY, buy_options
from price_walkforward import EPOCHS, guard
from route_policy import Menu, menu


FEATURES = BUY + ("shield", "reborn", "rally", "magnetic", "cheap", "core", "setup",
                  "synergy", "enables_owned", "early_power", "under_pressure", "keeps_budget")


@dataclass(frozen=True)
class Frame:
    view: dict
    allowed: frozenset
    hand: tuple
    prices: Menu
    state: Situation


def frame(row, event, cards, build):
    r = visible(row)
    ctx = event["context"]
    quotes = menu(event["before"], ctx["prices"])
    if "buy" in row["allowed"] and (not r["shop"] or not any(p["kind"] == "buy" for p in ctx["prices"])):
        raise ValueError("missing purchase menu")
    return Frame(r, frozenset(row["allowed"]), tuple(u["card"] for u in event["before"]["hand"]),
                 quotes, assess(build, ctx, r, cards))


def features(f, cards):
    r, state = f.view, f.state
    values = buy_options(r, cards)
    for j, card in enumerate(r["shop"]):
        tags = cards[card].get("mechanics", ())
        price = f.prices.buy[j]
        fit = state.support[None][j]
        added = r["board"] + [card]
        enables = any(support(k, added, cards) > support(k, r["board"], cards)
                      for k in set(state.active) if k)
        stats = min(40, r["strength"][j])/40
        danger = state.life is not None and state.life <= 15
        values[j].extend(["DIVINE_SHIELD" in tags, "REBORN" in tags, "BACON_RALLY" in tags,
                          "MAGNETIC" in tags, price is not None and price < 3,
                          bool(state.offered[j]), min(fit, 3)/3, state.reinforces[j], enables,
                          stats if r["turn"] <= 6 else 0., stats if danger else 0.,
                          price is not None and r["gold"] is not None and r["gold"]-price >= 3])
    return values


def fit(rows, frames, cards):
    guard()
    xs, ys = [], []
    for row, f in zip(rows, frames, strict=True):
        if row["label"] != "buy" or len(f.view["shop"]) < 2:
            continue
        xs.append(torch.tensor(features(f, cards), dtype=torch.double))
        ys.append(row["boughtSlot"])
    if not xs:
        raise ValueError("no training purchase with alternatives")
    x = torch.nn.utils.rnn.pad_sequence(xs, batch_first=True)
    mask = torch.arange(x.size(1))[None, :] < torch.tensor([len(a) for a in xs])[:, None]
    target = torch.tensor(ys, dtype=torch.long)
    w = torch.zeros(len(FEATURES), dtype=torch.double, requires_grad=True)
    opt = torch.optim.Adam([w], lr=.035, weight_decay=.015)
    for epoch in range(EPOCHS):
        if epoch % 8 == 0:
            guard()
        z = (x @ w).masked_fill(~mask, -torch.inf)
        loss = torch.nn.functional.cross_entropy(z, target)
        if not torch.isfinite(loss):
            raise ValueError("invalid loss")
        opt.zero_grad()
        loss.backward()
        opt.step()
    return w.detach(), len(ys)


def rank(weights, f, cards):
    if "buy" not in f.allowed:
        raise ValueError("buy button disabled")
    x = torch.tensor(features(f, cards), dtype=torch.double)
    probs = (x @ weights).softmax(0).tolist()
    first = probs.index(max(probs))
    ideas = f.state.review(f.view, f.prices, True)["ideas"]
    # A transparent sensitivity test. Do not change the action, probabilities or training labels.
    preferred = [i["target"] for i in ideas if i["trial"]]
    choice = max(preferred, key=probs.__getitem__, default=None)
    return dict(probs=probs, learned=first, priority=choice if choice is not None else first, ideas=ideas)


def reorder(layout, board, shop, cards):
    # Stable order within each role. Relative placement depends on our cards only.
    def priority(slot):
        k = board[slot] if slot >= 0 else shop[-slot-1]
        base = normal(k)
        if base == "BGS_078":
            return -4
        if base in ("BGS_018", "BG37_014", "BGS_071", "BG26_817"):
            return -3
        if base in ("BG25_354", "BG33_884", "BG37_876", "BG37_019", "BG26_802", "BG34_Giant_595"):
            return 2
        if "BACON_RALLY" in cards[k].get("mechanics", ()):
            return -1
        return 0
    return sorted(layout, key=priority)


def alternatives(f, cards, previous, prediction):
    """Hold the original seven slots fixed until a purchase needs a free space."""
    r, state = f.view, f.state
    board, shop, prices = r["board"], r["shop"], f.prices.buy
    if ("buy" not in f.allowed or not board or r["hand"] >= 10 or r["gold"] is None
            or not state.life or not any(state.offered)):
        return []
    layouts, plans = [], []

    def index(seq):
        if seq not in layouts:
            layouts.append(seq)
        return layouts.index(seq)

    def add(targets, label):
        if len(targets) > 10-r["hand"] or any(prices[j] is None for j in targets):
            return
        # Only compare two ordinary three-gold purchases. Discounts can expire.
        if len(targets) == 2 and any(prices[j] != 3 for j in targets):
            return
        needed = max(0, len(board)+len(targets)-7)
        if needed and "sell" not in f.allowed:
            return
        cost = sum(prices[j] for j in targets)
        if r["gold"]+needed < cost:
            return
        removed = []
        anchor = state.offered[targets[0]] if targets else None
        for _ in range(needed):
            possible = [i for i in range(len(board)) if i not in removed and not state.active[i]
                        and not r["golden"][i] and not r["protectedUnit"][i]]
            if not possible:
                return
            def harm(i):
                remaining = [k for a, k in enumerate(board) if a != i and a not in removed]
                return (-(support(anchor, remaining, cards) if anchor else 0), r["boardStrength"][i], i)
            removed.append(min(possible, key=harm))
        kept = [i for i in range(len(board)) if i not in removed]
        remaining = [board[i] for i in kept]
        if len(targets) == 2:
            # A second purchase has to supply a relevant trigger after the proposed sales.
            n = support(anchor, remaining, cards)
            if support(anchor, remaining+[shop[targets[1]]], cards) <= n:
                return
        counts = Counter(board + list(f.hand))
        for j in targets:
            counts[shop[j]] += 1
            if counts[shop[j]] >= 3:
                return
        layout = kept + [-j-1 for j in targets]
        original = index(layout)
        if prior := next((a for a in plans if a["base"] == original), None):
            prior["labels"].append(label)
            return
        plan = dict(labels=[label], targets=list(targets), sold=removed, cost=cost,
                    left=r["gold"]+needed-cost, base=original,
                    moved=index(reorder(layout, board, shop, cards)))
        plans.append(plan)

    add((), "原阵")
    add((previous,), "路线模型")
    add((prediction["learned"],), "购买模型")
    for j, key in enumerate(state.offered):
        if not key:
            continue
        add((j,), IDEAS[key].name)
        for k in range(len(shop)):
            if k != j:
                add((j, k), IDEAS[key].name+"双卡")
    return (layouts, plans) if len(plans) > 1 else []


def request(f, comparison, group, offset):
    return dict(group=group, offset=offset, life=f.state.life, layouts=comparison[0], stress=False,
                **{k: f.view[k] for k in "turn tier gold hand board shop boardStrength strength".split()})
