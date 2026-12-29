"""Check public benchmark coverage and two exact card snapshots. No trainer imports this."""
import argparse
import hashlib
import json
from pathlib import Path

from recruit_catalog import CATALOGS
from recruit import check_scene

CLIENT = "37.2.258741"
SIM_SHA = "7a02d10794cf80c56fa77b1dd235d49b892c8d3e31c2cf56887f696e2cf922a6"


def checked_json(path, expected):
    raw = path.read_bytes()
    if hashlib.sha256(raw).hexdigest() != expected:
        raise ValueError("unexpected card snapshot")
    return json.loads(raw)


def inventory(engine, client):
    # These selectors are source-specific. Disagreement alone is not proof of a patch change.
    old = {c["id"]: (c["tier"], c["atk"], c["hp"]) for c in engine["cards"]
           if c["kind"] == "minion" and "minion" in c["pools"]}
    new = {c["id"]: (c.get("techLevel"), c.get("attack"), c.get("health")) for c in client
           if c.get("type") == "MINION" and c.get("isBattlegroundsPoolMinion")}
    overlap = old.keys() & new.keys()
    return dict(simulator=len(old), client=len(new), shared=len(overlap),
                stat_differences=sum(old[k] != new[k] for k in overlap),
                **{key: sum(old[k][i] != new[k][i] for k in overlap)
                   for i, key in enumerate(("tier", "attack", "health"))})


def benchmark(folder):
    def ids(relpath, expected):
        with (folder/relpath).open() as f:
            keys = [json.loads(line)["id"] for line in f]
        if len(keys) != expected or len(set(keys)) != expected:
            raise ValueError("missing or duplicate task")
        return set(keys)

    tasks = {}
    for name, count in (("full", 960), ("eval", 368)):
        tasks[name] = ids(f"data/{name}/prompts.jsonl", count)
        if tasks[name] != ids(f"data/{name}/labels.jsonl", count):
            raise ValueError("task and label IDs disagree")
    answers = ids("results/eval/tavernagent/answers.jsonl", 368)
    if answers != tasks["eval"] or not answers <= tasks["full"]:
        raise ValueError("answer coverage mismatch")
    return dict(tasks=len(tasks["full"]), published_answer_rows=len(answers), patch="36.6.3")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("upstream", type=Path)
    parser.add_argument("catalog", type=Path)
    args = parser.parse_args()
    check_scene()
    engine = checked_json(args.upstream/"crates/taverngym/data/cards.json", SIM_SHA)
    client = checked_json(args.catalog, CATALOGS[CLIENT])
    print(json.dumps(dict(benchmark=benchmark(args.upstream/"tavernbench"),
                          simulator=engine["meta"]["client_version"], client=CLIENT,
                          inventory=inventory(engine, client)), indent=2))
