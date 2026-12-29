"""Controlled trial of public, patch-pinned card features. No TavernBench input."""
import argparse
import copy
import json
import os
from pathlib import Path
import tempfile

import numpy as np
import torch
from torch import nn
from torch.nn import functional as F

from tavern_audit import SIM_SHA, checked_json
from tavern_compare import paired
from tavern_models import SeatPolicy
from tavern_train import BUILD, UPSTREAM, IdleGuard, imitate, play, validate


def table(gym, catalog):
    if catalog["meta"]["client_version"] != BUILD:
        raise ValueError("card patch mismatch")
    cards = {c["id"]: c for c in catalog["cards"]}
    if len(cards) != gym.N_CARDS-1 or len(cards) != len(catalog["cards"]):
        raise ValueError("incomplete or duplicate card index")

    def flags(card):
        return ([f"kind/{card['kind']}"] + ["race/"+x for x in card["races"]]
                + ["keyword/"+x for x in card["keywords"]])

    columns = sorted({flag for card in cards.values() for flag in flags(card)})
    features = torch.zeros(gym.N_CARDS+1, 5+len(columns))
    seen = set()
    for i in range(1, gym.N_CARDS):
        key, _, _, tier = gym.card_info(i)
        if key in seen or key not in cards or cards[key]["tier"] != tier:
            raise ValueError("card index mismatch")
        seen.add(key)
        card = cards[key]
        active = set(flags(card))
        numbers = [tier, card["atk"], card["hp"], card["cost"], card["armor"]]
        features[i] = torch.tensor([np.sign(v)*np.log1p(abs(v)) for v in numbers]
                                   + [float(col in active) for col in columns])
    return features


class CardEmbedding(nn.Module):
    """Zero initialization keeps the two arms identical before the first update."""
    def __init__(self, ids, features):
        super().__init__()
        self.ids = ids
        self.register_buffer("facts", features, persistent=False)
        self.projection = nn.Parameter(torch.zeros(features.shape[1], ids.embedding_dim))

    def forward(self, ids):
        weights = self.ids.weight + self.facts @ self.projection
        return F.embedding(ids, weights, padding_idx=0)


def load_trial(gym, source, path):
    layout = validate(gym)
    data = torch.load(path, weights_only=True, map_location="cpu")
    if (data["build"] != BUILD or data["upstream"] != UPSTREAM or
            data["catalog_sha256"] != SIM_SHA or data["kind"] not in ("control", "cards")):
        raise ValueError("incompatible card trial")
    matrix = table(gym, checked_json(source/"crates/taverngym/data/cards.json", SIM_SHA))
    if data["kind"] == "control":
        matrix.zero_()
    model = SeatPolicy(layout, gym.N_CARDS)
    model.embedding = CardEmbedding(model.embedding, matrix)
    model.load_state_dict(data["weights"])
    return model.eval()


def experiment(gym, source, dest):
    guard = IdleGuard()
    guard()
    layout = validate(gym)
    torch.set_num_threads(1)
    torch.use_deterministic_algorithms(True)
    features = table(gym, checked_json(source/"crates/taverngym/data/cards.json", SIM_SHA))
    train = list(range(10000, 10032))
    test = list(range(10100, 10228))
    result = dict(build=BUILD, upstream=UPSTREAM, catalog_sha256=SIM_SHA,
                  cards=gym.N_CARDS-1, dimensions=features.shape[1], train=train, test=test, runs=[])
    for seed in (42, 43, 44):
        torch.manual_seed(seed)
        original = SeatPolicy(layout, gym.N_CARDS)
        order = torch.get_rng_state()
        row = dict(seed=seed)
        for kind in ("control", "cards"):
            model = copy.deepcopy(original)
            matrix = features if kind == "cards" else torch.zeros_like(features)
            model.embedding = CardEmbedding(model.embedding, matrix)
            torch.set_rng_state(order)
            history = imitate(gym, model, train, 8, guard)
            with (dest/f"{kind}-{seed}.pt").open("xb") as out:
                torch.save(dict(build=BUILD, upstream=UPSTREAM, catalog_sha256=SIM_SHA, seed=seed,
                                kind=kind, weights=model.state_dict()), out)
            scores = [play(gym, model, test[i:i+32], guard, "greedy")[0]
                      for i in range(0, len(test), 32)]
            places = [p for score in scores for p in score["placements"]]
            row[kind] = dict(history=history, placements=places, mean=sum(places)/len(places),
                             top4=sum(p <= 4 for p in places), first=places.count(1),
                             forced_end=sum(r["forced_end"] for r in scores))
            print(seed, kind, history["decisions"], row[kind]["mean"], row[kind]["top4"], flush=True)
        row["paired"] = paired(row["control"]["placements"], row["cards"]["placements"])
        result["runs"].append(row)
    (dest/"cards.json").write_text(json.dumps(result, indent=2))


if __name__ == "__main__":
    import taverngym
    os.umask(0o077)
    parser = argparse.ArgumentParser()
    parser.add_argument("source", type=Path, help="pinned AutoTavern checkout")
    args = parser.parse_args()
    base = Path.home()/"Library/Application Support/FirestoneUIPrototype/AITrainer/sandbox"/BUILD
    base.mkdir(parents=True, exist_ok=True)
    path = Path(tempfile.mkdtemp(dir=base))
    print(path, flush=True)
    experiment(taverngym, args.source, path)
