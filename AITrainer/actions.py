"""Conditional action imitation for confirmed, multi-option solo tavern steps."""
from collections import Counter
import json
from pathlib import Path
import sys

import torch
from torch import nn
from torch.nn import functional as F

from recruit import check_scene, partition
from recruit_catalog import verify


LABELS = ("buy", "spell", "sell", "refresh", "upgrade")
FEATURES = ("turn", "tier", "gold", "unknown_gold", "hand", "board", "full", "shop",
            "spells", "peak_strength", "peak_star", "same", "pair", "tribe", "battlecry",
            "low_gold", "hand_full", "empty_board") + tuple("last_" + k for k in LABELS)
KINDS = ("linear", "mlp")
EPOCHS = (8, 24, 64)


def encode(row, cards, last):
    board, shop = row["board"], row["shop"]
    gold = row.get("gold")
    if len(shop) != len(row["stars"]) or len(shop) != len(row["strength"]):
        raise ValueError("shop alignment")
    def tribe(c):
        return set(cards[c].get("races") or ())
    def overlap(left, right):
        return bool(left and right and (left & right or "ALL" in left or "ALL" in right))
    same = max((board.count(c) for c in shop), default=0)
    common = max((sum(overlap(tribe(c), tribe(b)) for b in board) for c in shop), default=0)
    cry = any("BATTLECRY" in (cards[c].get("mechanics") or ()) for c in shop)
    return [min(20, row["turn"])/20, row["tier"]/7, min(20, max(0, gold or 0))/10,
            gold is None, row["hand"]/10, len(board)/7, len(board) == 7, len(shop)/7,
            min(3, row["spells"])/3, min(60, max(row["strength"], default=0))/20,
            max(row["stars"], default=0)/7, same > 0, same >= 2, common/7, cry,
            gold is not None and gold < 3, row["hand"] == 10, not board,
            *(last == k for k in LABELS)]


def tensors(rows, cards):
    x, mask, labels = [], [], []
    state, last = None, None
    for row in rows:
        allowed = set(row["allowed"])
        if row["label"] not in allowed or not allowed.issubset(LABELS):
            raise ValueError("action not in prior options")
        current = row["group"], row["turn"]
        if current != state or row.get("linked") is False:
            state, last = current, None
        if len(allowed) > 1:
            x.append(encode(row, cards, last))
            mask.append([k in allowed for k in LABELS])
            labels.append(LABELS.index(row["label"]))
        last = row["label"]
    if not labels:
        raise ValueError("no nontrivial actions in split")
    return torch.tensor(x, dtype=torch.float64), torch.tensor(mask), torch.tensor(labels)


def model(kind, width=len(FEATURES)):
    if kind == "linear":
        layer = nn.Linear(width, len(LABELS))
        nn.init.zeros_(layer.weight)
        nn.init.zeros_(layer.bias)
        return layer.double()
    if kind == "mlp":
        return nn.Sequential(nn.Linear(width, 12), nn.Tanh(), nn.Linear(12, len(LABELS))).double()
    raise ValueError(kind)


def fit(kind, data, epochs, *, balance=False):
    x, mask, y = data
    weights = None
    if balance:
        counts = torch.bincount(y, minlength=len(LABELS)).double()
        weights = counts.clamp_min(1).rsqrt()
    states = []
    for seed in ((42,) if kind == "linear" else (42, 43, 44)):
        torch.manual_seed(seed)
        net = model(kind)
        if x.size(1) > len(FEATURES):
            # Preserve the baseline seed and initial logits for paired ablations.
            first = net if kind == "linear" else net[0]
            wider = nn.Linear(x.size(1), first.out_features).double()
            with torch.no_grad():
                wider.weight.zero_()
                wider.weight[:, :len(FEATURES)].copy_(first.weight)
                wider.bias.copy_(first.bias)
            if kind == "linear":
                net = wider
            else:
                net[0] = wider
        opt = torch.optim.Adam(net.parameters(), lr=.035, weight_decay=.015)
        for _ in range(epochs):
            opt.zero_grad()
            loss = F.cross_entropy(net(x).masked_fill(~mask, -torch.inf), y, weight=weights)
            loss.backward()
            opt.step()
        states.append(net.state_dict())
    return states


@torch.no_grad()
def infer(kind, states, x, mask):
    logits = []
    for state in states:
        net = model(kind, x.size(1))
        net.load_state_dict(state)
        logits.append(net(x))
    return torch.stack(logits).mean(0).masked_fill(~mask, -torch.inf)


def evaluate(scores, data):
    _, mask, y = data
    ranked = scores.argsort(dim=1, descending=True, stable=True)
    if not mask.gather(1, ranked[:, :1]).all():
        raise ValueError("unavailable prediction")
    matrix = torch.bincount(y * len(LABELS) + ranked[:, 0], minlength=len(LABELS)**2).reshape(
        len(LABELS), len(LABELS))
    support = matrix.sum(1)
    return dict(n=len(y), correct=int(matrix.diag().sum()),
                top2=int((ranked[:, :2] == y[:, None]).any(1).sum()),
                nll=round(F.cross_entropy(scores, y).item(), 6),
                macro_recall=round((matrix.diag()/support)[support > 0].mean().item(), 5),
                confusion=matrix.tolist())


def run(batch, library, folder):
    cards = verify(batch, library)
    audit = batch["actions"]
    rows = audit["rows"]
    if sum(audit["attempts"].values()) != len(rows) + sum(audit["rejected"].values()):
        raise ValueError("unaccounted action boundary")
    train, validation, heldout = partition(rows)
    a, b, dev = (tensors(part, cards) for part in (train, validation, train+validation))
    choices = {}
    for kind in KINDS:
        check_scene()
        losses = {n: F.cross_entropy(infer(kind, fit(kind, a, n), *b[:2]), b[2]).item()
                  for n in EPOCHS}
        choices[kind] = dict(epochs=min(losses, key=losses.get), loss=min(losses.values()))
    selected = min(KINDS, key=lambda k: choices[k]["loss"])
    trained = {k: fit(k, dev, choices[k]["epochs"]) for k in KINDS}
    check_scene()
    test = tensors(heldout, cards)
    counts = torch.bincount(dev[2], minlength=len(LABELS)).double()
    freq = (counts+1).log().expand_as(test[1]).masked_fill(~test[1], -torch.inf)
    scores = {kind: infer(kind, states, *test[:2]) for kind, states in trained.items()}
    metrics = {k: evaluate(s, test) for k, s in scores.items()}
    metrics["frequency"] = evaluate(freq, test)
    path = folder/"action-policy.pt"
    with path.open("xb") as f:
        torch.save(dict(version=1, build=batch["build"], mode=batch["mode"], catalog=library["sha256"],
                        labels=LABELS, features=FEATURES, kind=selected, weights=trained[selected],
                        epochs=choices[selected]["epochs"]), f)
    saved = torch.load(path, weights_only=True, map_location="cpu")
    restored = infer(saved["kind"], saved["weights"], *test[:2])
    torch.testing.assert_close(scores[selected], restored, rtol=0, atol=0)
    report = dict(build=batch["build"], mode=batch["mode"], selected=selected, choices=choices,
                  labels=LABELS, eligible=dict(Counter(r["label"] for r in rows)),
                  attempts=audit["attempts"], rejected=audit["rejected"], recovered=audit["recovered"],
                  single_option=sum(len(set(r["allowed"])) == 1 for r in rows),
                  split_counts=[len(part[2]) for part in (a, b, test)], metrics=metrics,
                  random_expected=float((1.0/test[1].sum(1).double()).sum()), reload_verified=True)
    with (folder/"action-metrics.json").open("x") as f:
        json.dump(report, f, indent=2)
    return report


if __name__ == "__main__":
    torch.set_num_threads(1)
    check_scene()
    folder = Path(sys.argv[1])
    print(json.dumps(run(json.loads((folder/"batch.json").read_text()),
                         json.loads((folder/"library.json").read_text()), folder)))
