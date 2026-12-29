"""Offline, chronological shop imitation. Predictions never read the chosen slot."""
import collections
import json
import math
import pathlib
import subprocess
import sys
import time

import torch
from recruit_catalog import verify
from torch import nn
from torch.nn import functional as F

BASE = ["attack", "health", "tier", "shield", "taunt", "reborn", "windfury", "same", "early_stats"]
FEATURES = BASE + ["shared_tribe", "tribe_fraction", "pair_on_board", "battlecry",
                   "deathrattle", "spell", "magnetic", "battlecry_full", "prior_games"]
MODELS = ("linear", "mlp")
SEEDS = (42, 43, 44)


def check_scene():
    if sys.platform != "darwin" or subprocess.run(["pgrep", "-x", "Hearthstone"], stdout=subprocess.DEVNULL).returncode == 1:
        return
    path = max(pathlib.Path("/Applications/Hearthstone/Logs").glob("Hearthstone_*/LoadingScreen.log"))
    with path.open("rb") as f:
        f.seek(max(0, path.stat().st_size - 65536))
        modes = [s.split(b"=")[-1] for s in f.read().split()
                 if s.startswith((b"currMode=", b"nextMode="))]
    if not modes or modes[-1].startswith((b"GAMEPLAY", b"LOADING", b"FATAL_ERROR")):
        raise SystemExit("进入对局或场景不明，已停止。")


def partition(rows):
    groups = sorted({r["group"] for r in rows})
    if len(groups) < 3:
        raise ValueError("need three independent games")
    n = max(1, len(groups) // 5)
    return tuple([r for r in rows if r["group"] in split]
                 for split in (groups[:-2*n], groups[-2*n:-n], groups[-n:]))


def prior(history):
    # Count once per game, not once per turn. Only games predating all labels.
    counts = collections.Counter()
    for rounds in history:
        counts.update({card for board in rounds for card in board})
    return {card: math.log1p(n) / math.log1p(len(history)) for card, n in counts.items()}


def features(row, cards, popularity):
    def races(key):
        return set(cards.get(key, {}).get("races") or ())

    def matches(a, b):
        return bool(a and b and ("ALL" in a or "ALL" in b or a & b))

    board = row["board"]
    if len(row["base"]) != len(row["shop"]) or not 2 <= len(row["shop"]) <= 12:
        raise ValueError("invalid shop")
    result = []
    for card, base in zip(row["shop"], row["base"]):
        if len(base) != len(BASE) or not all(math.isfinite(x) for x in base):
            raise ValueError("invalid candidate")
        tribe = races(card)
        common = sum(matches(tribe, races(u)) for u in board)
        tags = set(cards.get(card, {}).get("mechanics") or ())
        cry = "BATTLECRY" in tags
        result.append(base + [common / 7, common / max(1, len(board)), board.count(card) >= 2,
                              cry, "DEATHRATTLE" in tags,
                              bool(tags & {"GENERATES_SPELL", "GENERATES_TAVERN_SPELL", "BACON_SPELLCRAFT_ID"}),
                              "MODULAR" in tags, cry and len(board) == 7, popularity.get(card, 0)])
    return torch.tensor(result, dtype=torch.float64)


def tensors(rows, cards, popularity):
    items = [features(r, cards, popularity) for r in rows]
    x = nn.utils.rnn.pad_sequence(items, batch_first=True)
    mask = torch.arange(x.size(1))[None, :] < torch.tensor([len(i) for i in items])[:, None]
    y = torch.tensor([r["target"] for r in rows])
    if (y < 0).any() or (y >= mask.sum(1)).any():
        raise ValueError("target outside shop")
    return x, mask, y


def policy(kind):
    if kind == "linear":
        layer = nn.Linear(len(FEATURES), 1, bias=False)
        nn.init.zeros_(layer.weight)
        return layer.double()
    if kind != "mlp":
        raise ValueError(kind)
    return nn.Sequential(nn.Linear(len(FEATURES), 8), nn.Tanh(), nn.Linear(8, 1, bias=False)).double()


def predict(model, data):
    x, mask, _ = data
    return model(x).squeeze(-1).masked_fill(~mask, -torch.inf)


def fit(kind, data, seed, epochs):
    torch.manual_seed(seed)
    model = policy(kind)
    optimizer = torch.optim.Adam(model.parameters(), lr=0.035, weight_decay=0.04)
    for _ in range(epochs):
        optimizer.zero_grad()
        loss = F.cross_entropy(predict(model, data), data[2])
        loss.backward()
        optimizer.step()
    return {k: v.detach().clone() for k, v in model.state_dict().items()}


@torch.no_grad()
def ensemble(kind, states, data):
    model = policy(kind)
    logits = []
    for state in states:
        model.load_state_dict(state)
        logits.append(predict(model, data))
    return torch.stack(logits).mean(0)


def metrics(logits, data):
    _, mask, y = data
    logits = logits.masked_fill(~mask, -torch.inf)
    ranking = logits.argsort(dim=1, descending=True, stable=True)
    rank = (ranking == y[:, None]).long().argmax(1) + 1
    return dict(n=len(y), top1=int((rank == 1).sum()), top3=int((rank <= 3).sum()),
                nll=round(F.cross_entropy(logits, y).item(), 6),
                mrr=round((1.0 / rank.double()).mean().item(), 6))


def train(kind, data, epochs):
    seeds = SEEDS if kind == "mlp" else SEEDS[:1]
    return [fit(kind, data, seed, epochs) for seed in seeds]


def sequential(logits, data, groups):
    """Simulate a temporary, per-match preference update after each purchase."""
    x, _, labels = data
    delta = x.new_zeros(x.shape[-1])
    predictions = []
    previous = None
    for i, group in enumerate(groups):
        if group != previous:
            delta.zero_()
            previous = group
        scores = logits[i] + x[i] @ delta
        predictions.append(scores)
        # Only the next prediction may see the current action.
        error = x[i, labels[i]] - scores.softmax(0) @ x[i]
        delta = 0.98 * delta + 0.1 * error
        delta /= max(1.0, float(delta.norm()))
    return torch.stack(predictions)


def diagnostics(kind, epochs, development, test, replay, test_rows):
    # Exploratory only. Keep validation selection and saved weights untouched.
    comparison = {}
    for label, remove in {"no_tribe": [9, 10], "no_history": [17],
                          "no_mechanics": [12, 13, 14, 15, 16]}.items():
        check_scene()
        def masked(data):
            x, valid, y = data
            z = x.clone()
            z[:, :, remove] = 0
            return z, valid, y
        states = train(kind, masked(development), epochs)
        comparison[label] = metrics(ensemble(kind, states, masked(test)), test)
    stream = sequential(replay, test, [r["group"] for r in test_rows])
    frozen_hit = replay.argmax(1) == test[2]
    online_hit = stream.argmax(1) == test[2]
    return dict(ablations=comparison, sequential=metrics(stream, test),
                corrected=int((~frozen_hit & online_hit).sum()),
                regressed=int((frozen_hit & ~online_hit).sum()))


def experiment(batch, cards, folder):
    train_rows, valid_rows, test_rows = partition(batch["rows"])
    popularity = prior(batch["historicalBoards"])

    def make(rows):
        return tensors(rows, cards, popularity)

    training, validation = make(train_rows), make(valid_rows)
    development = make(train_rows + valid_rows)
    choices = {}
    models = {}
    for kind in MODELS:
        check_scene()
        candidates = {}
        for epochs in (8, 24, 64):
            scores = ensemble(kind, train(kind, training, epochs), validation)
            candidates[epochs] = metrics(scores, validation)["nll"]
        epochs = min(candidates, key=candidates.get)
        choices[kind] = dict(epochs=epochs, validation=candidates)
        models[kind] = train(kind, development, epochs)
    selected = min(MODELS, key=lambda k: min(choices[k]["validation"].values()))
    check_scene()
    # Freeze the model selection before evaluating the most recent group.
    test = make(test_rows)
    x, mask, y = test
    baseline = x[:, :, :len(BASE)] @ torch.tensor(batch["legacyWeights"], dtype=x.dtype)
    scores = {"legacy": baseline.masked_fill(~mask, -torch.inf)}
    scores.update({k: ensemble(k, models[k], test) for k in MODELS})
    results = {name: metrics(value, test) for name, value in scores.items()}
    rule = [max(range(len(r["shop"])), key=r["strength"].__getitem__) for r in test_rows]
    results["strength"] = {"top1": int((torch.tensor(rule) == y).sum()), "n": len(y)}
    results["random"] = {"expected": sum(1 / len(r["shop"]) for r in test_rows)}
    checkpoint = dict(version=2, build=batch["build"], mode=batch["mode"], catalog=batch["catalog"], features=FEATURES, kind=selected, weights=models[selected],
                      popularity=popularity, epochs=choices[selected]["epochs"])
    model_path = folder / "candidate.pt"
    with model_path.open("xb") as f:
        torch.save(checkpoint, f)
    alternative = next(k for k in MODELS if k != selected)
    challenger = dict(checkpoint, kind=alternative, weights=models[alternative],
                      epochs=choices[alternative]["epochs"])
    with (folder/"challenger.pt").open("xb") as f:
        torch.save(challenger, f)
    other = torch.load(folder/"challenger.pt", weights_only=True, map_location="cpu")
    torch.testing.assert_close(ensemble(other["kind"], other["weights"], test),
                               scores[alternative], rtol=0, atol=0)
    saved = torch.load(model_path, weights_only=True, map_location="cpu")
    replay = ensemble(saved["kind"], saved["weights"], test)
    torch.testing.assert_close(replay, scores[selected], rtol=0, atol=0)

    # Independent one-step replay. Do not feed predictions into future real snapshots.
    runs = [make([r]) for r in test_rows]
    learners = [policy(selected).eval() for _ in models[selected]]
    for m, state in zip(learners, models[selected]):
        m.load_state_dict(state)
    latency, predictions = [], []
    with torch.inference_mode():
        for i, item in enumerate(runs):
            start = time.perf_counter_ns()
            logits = torch.stack([predict(m, item) for m in learners]).mean(0)
            best = logits.argmax(1).item()
            latency.append((time.perf_counter_ns() - start) / 1e6)
            if best != replay[i].argmax().item() or not item[1][0, best]:
                raise ValueError("batch/single mismatch or padded choice")
            predictions.append(best)
    report = dict(build=batch["build"], mode=batch["mode"], catalog=batch["catalog"], counts=[len(train_rows), len(valid_rows), len(test_rows)], attempts=batch["attempts"],
                  history_games=len(batch["historicalBoards"]), history_boards=sum(map(len, batch["historicalBoards"])),
                  missing_card_entries=sum(c not in cards for r in batch["rows"] for c in r["shop"]),
                  choices=choices, selected=selected, evaluation=results, reload_verified=True,
                  forward_p95_ms=round(sorted(latency)[math.ceil(.95*len(latency))-1], 4),
                  replayed=len(predictions), illegal_indices=0)
    report.update(diagnostics(selected, checkpoint["epochs"], development, test, replay, test_rows))
    # Neither checkpoint contains test labels. No automatic deployment.
    with (folder/"metrics.json").open("x") as f:
        json.dump(report, f, indent=2)
    return report


if __name__ == "__main__":
    torch.set_num_threads(1)
    check_scene()
    base = pathlib.Path(sys.argv[1])
    data = json.loads((base/"batch.json").read_text())
    library = json.loads((base/"library.json").read_text())
    cards = verify(data, library)
    data["catalog"] = library["sha256"]
    print(json.dumps(experiment(data, cards, base), indent=2))
