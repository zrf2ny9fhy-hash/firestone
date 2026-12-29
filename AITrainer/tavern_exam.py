"""Historical first-action exam. Generate all predictions before opening any scores."""
import argparse
import collections
import gzip
import hashlib
import json
import os
from pathlib import Path

import torch

from tavern_models import EntityPolicy, SeatPolicy
from tavern_train import HISTORICAL, ENGINES, IdleGuard, read, pack, validate

SCENARIOS = {"N1": 29, "N2": 27, "D4": 16}
HUMAN_STATS = {"D1": 8, "D2": 8}
STATES = "3f8ebeeae90c4a846344dd53672747d30f61b57203f8607d5b6bd55d8a54cdad"
LABELS = "99447d4fbafd9b3748a0460b02598a4b7244897ab4313a081bfdff0fb579f940"
REFERENCE = "f9332394d2d79fbb811e6fc92bf84ca49c9b5a2fbd98fe37eb52f17d33cff3a3"


def rows(path, digest):
    raw = path.read_bytes()
    if hashlib.sha256(raw).hexdigest() != digest:
        raise ValueError("unexpected historical exam file")
    if path.suffix == ".gz":
        raw = gzip.decompress(raw)
    return [json.loads(line) for line in raw.splitlines()]


def scenario(row):
    return row["id"].split("-")[0]


def check_coverage(records, scenarios=SCENARIOS):
    if (collections.Counter(map(scenario, records)) != scenarios or
            len({r["id"] for r in records}) != sum(scenarios.values())):
        raise ValueError("incomplete historical comparison")


def choose(logits, mapping):
    options = [int(i) for i in mapping]
    if not options or any(i < 0 or i >= logits.numel() for i in options):
        raise ValueError("invalid option index")
    if not torch.isfinite(logits[options]).all():
        raise ValueError("option outside the legal set")
    return mapping[str(max(options, key=lambda i: logits[i].item()))]


@torch.inference_mode()
def predict(gym, run, states, stats=False):
    scenarios = HUMAN_STATS if stats else SCENARIOS
    guard = IdleGuard()
    guard()
    torch.set_num_threads(1)
    layout = validate(gym, HISTORICAL)
    report = json.loads((run/"report.json").read_text())
    key = report["selected"]
    if key not in ("imitation", "ppo"):
        raise ValueError("unknown policy")
    checkpoint = torch.load(run/(key+".pt"), weights_only=True, map_location="cpu")
    rules, upstream, signature = ENGINES[HISTORICAL]
    expected = dict(build=HISTORICAL, rules=rules, upstream=upstream, engine=signature,
                    layout=layout, vocab=gym.N_CARDS, policy=key)
    if any(checkpoint.get(k) != v for k, v in expected.items()):
        raise ValueError("incompatible historical model")
    config = checkpoint["attention"]
    model = (EntityPolicy(layout, gym.N_CARDS, *config) if config
             else SeatPolicy(layout, gym.N_CARDS))
    model.load_state_dict(checkpoint["weights"])
    model.eval()
    predictions = []
    for row in rows(states, STATES):
        if scenario(row) not in scenarios:
            continue
        guard()
        if scenario(row) == "D1":
            # Each supplied state already has one hero selected. Extract only its ID.
            # Do not condition the decision on the subsequent shop or combat.
            ids = [read(gym.Game.from_json(saved), 0, layout)[1][0] for saved in row["states"]]
            if len(ids) != 4 or len(set(ids)) != 4 or not all(ids):
                raise ValueError("invalid hero options")
            template = gym.Game(seed=71, config_json=json.dumps(dict(hero_choices=4)))
            x, cards, mask = read(template, 0, layout)
            cards = cards.copy()
            cards[44:48] = ids
            point = x, cards, mask
            mapping = {str(30+i): answer for i, answer in enumerate(row["answers"])}
        else:
            game = gym.Game.from_json(row["state"])
            seat = 0 if scenario(row) == "D2" else row["seat"]
            if not game.needs_action(seat):
                raise ValueError("inactive player")
            point = read(game, seat, layout)
            mapping = row["map"]
        logits, _ = model(*pack([point]))
        answer = choose(logits[0], mapping)
        predictions.append(dict(id=row["id"], model=key, response=json.dumps(dict(answer=answer))))
    check_coverage(predictions, scenarios)
    with (run/("stats-predictions.jsonl" if stats else "predictions.jsonl")).open("x") as out:
        for row in predictions:
            print(json.dumps(row), file=out)


def score(run, folder, stats=False):
    scenarios = HUMAN_STATS if stats else SCENARIOS
    from tavernbench.score import score_answer
    mine = [json.loads(line) for line in (run/("stats-predictions.jsonl" if stats else "predictions.jsonl")).read_text().splitlines()]
    check_coverage(mine, scenarios)
    labels = {r["id"]:r for r in rows(folder/"data/eval/labels.jsonl", LABELS)}
    reference = {r["id"]:r for r in rows(folder/"results/eval/tavernagent/answers.jsonl", REFERENCE)}
    result = {}
    for kind, expected in scenarios.items():
        trial = [r for r in mine if scenario(r) == kind]
        def correct(r):
            return score_answer(labels[r["id"]], r)[0]
        result[kind] = dict(total=expected, ours=sum(map(correct, trial)),
                            reference=sum(correct(reference[r["id"]]) for r in trial))
    print(json.dumps(result, indent=2))
    with (run/("stats-exam.json" if stats else "exam.json")).open("x") as out:
        json.dump(result, out, indent=2)


if __name__ == "__main__":
    os.umask(0o077)
    parser = argparse.ArgumentParser()
    parser.add_argument("mode", choices=("predict", "score"))
    parser.add_argument("run", type=Path)
    parser.add_argument("bench", type=Path)
    parser.add_argument("--human-stats", action="store_true")
    args = parser.parse_args()
    if args.mode == "predict":
        import taverngym
        predict(taverngym, args.run, args.bench/"data/eval/states.jsonl.gz", args.human_stats)
    else:
        score(args.run, args.bench, args.human_stats)
