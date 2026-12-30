"""Fit and review position choices locally. Never overwrite an active client model."""
import argparse
from collections import Counter
import json
import os
from pathlib import Path
from statistics import fmean
import tempfile

from directions import BUILD
from position_data import load, battle, Simulator
from position_policy import (candidates, scenarios, fit, pick, attack_first, utility,
                             approve, select_rivals)
from scene_guard import check_scene
from position_review import render

TRAIN, CHECK, EVALUATE = 128, 256, 1024


def past(games, game):
    earlier = [g for g in games if g.group < game.group and g.end is not None]
    if (len(earlier) < 2 or len({g.group for g in earlier}) != len(earlier) or
            any(not g.start < g.end < game.start for g in earlier) or
            any(g.end >= h.start for g,h in zip(earlier,earlier[1:]))):
        raise ValueError("need independent completed training games")
    return earlier


def labels(game, simulate):
    samples, jobs = [], []
    for turn, board in sorted(game.boards.items()):
        if turn not in game.rivals:
            continue
        for start in scenarios(board).values():
            samples.append(start)
            jobs.append(battle(start,game.rivals[turn],candidates(start)))
    return list(zip(samples, simulate(jobs,TRAIN,"train"), strict=True))


def decide(boards, earlier, model, cards, simulate):
    # This function has no argument for current opponents or observed outcomes.
    choices, jobs = [], []
    for turn, board in sorted(boards.items()):
        for tag, start in scenarios(board).items():
            original = tuple(range(len(start.mine.units)))
            raw, gain = pick(model,start,cards)
            unrestricted, _ = pick(model,start,cards,protect=False)
            orders = dict(keep=original, attack=attack_first(start), raw=unrestricted, model=raw)
            opponents = select_rivals(start,earlier) if original != raw else []
            jobs.extend(battle(start,other,[original,raw]) for other in opponents)
            choices.append((turn,tag,start,orders,gain,len(opponents)))
    checks = simulate(jobs,CHECK,"screen")
    frozen, offset = [], 0
    for turn,tag,start,orders,gain,count in choices:
        pairs = checks[offset:offset+count]
        offset += count
        status = "keep" if orders["model"] == orders["keep"] else approve(pairs)
        orders["screened"] = orders["model"] if status == "swap" else orders["keep"]
        frozen.append(dict(turn=turn, scenario=tag, life=start.mine.life, cap=start.cap, gain=gain,
                           orders=orders, gate=status, checks=pairs))
    if offset != len(checks):
        raise ValueError("incomplete screen")
    return frozen


def reveal(game, frozen, cards, simulate):
    jobs, scored = [], []
    for row in frozen:
        turn = row["turn"]
        start = scenarios(game.boards[turn])[row["scenario"]]
        row["units"] = [dict(name=cards[u["card"]]["name"],attack=u["attack"],health=u["health"],
                             shield=u["shield"],taunt=u["taunt"]) for u in start.mine.units]
        if turn not in game.rivals:
            continue
        unique = list(dict.fromkeys(row["orders"].values()))
        jobs.append(battle(start,game.rivals[turn],unique))
        scored.append((row,unique))
    for (row,unique), scores in zip(scored,simulate(jobs,EVALUATE,"audit"),strict=True):
        results = dict(zip(unique,scores,strict=True))
        row["scores"] = {key:results[order] for key,order in row["orders"].items()}


def summary(rows):
    usable = [r["scores"] for r in rows if "scores" in r]
    result = dict(scored=len(usable), missing=len(rows)-len(usable),
                  gate=dict(Counter(r["gate"] for r in rows)))
    if usable:
        for k in ("keep","attack","raw","model","screened"):
            diff = [utility(s[k])-utility(s["keep"]) for s in usable]
            result[k] = dict(win=fmean(s[k]["wins"] for s in usable),
                             death=fmean(s[k]["deaths"] for s in usable),
                             damage=fmean(s[k]["taken"] for s in usable),
                             changed=sum(r["orders"][k] != r["orders"]["keep"] for r in rows if "scores" in r),
                             worse=sum(d < -.05 for d in diff), better=sum(d > .05 for d in diff),
                             utility_delta=fmean(diff))
    return result


def report(rows):
    return {tag:summary([r for r in rows if r["scenario"] == tag]) for tag in ("observed","five")}


def evaluate(games, groups, cards, simulate):
    tests = [g for g in games if g.group in groups]
    if not tests or [g.group for g in tests] != groups:
        raise ValueError("unverified development games")
    trained, cases, folds, cache = [], [], [], {}
    for fold, game in enumerate(tests,1):
        check_scene()
        if not game.boards:
            raise ValueError("development game has no usable positioning choices")
        earlier = past(games, game)
        for g in earlier:
            if g.group not in cache:
                cache[g.group] = labels(g,simulate)
        check_scene()
        model = fit([cache[g.group] for g in earlier],cards)
        frozen = decide(game.boards, earlier, model, cards, simulate)
        reveal(game,frozen,cards,simulate)
        for r in frozen:
            r["fold"] = fold
        cases.extend(frozen)
        trained.append(model)
        folds.append(dict(fold=fold,games=model["games"],layouts=model["layouts"],scores=report(frozen)))
    return dict(folds=folds, pooled=report(cases)), cases, trained


def run(folder,root,output,probe):
    if output.exists() or output.is_symlink():
        raise ValueError("choose a fresh output path")
    check_scene()
    games, groups, cards, info = load(folder,root)
    import torch
    torch.set_num_threads(1)
    sim = Simulator(probe.resolve(strict=True))
    metrics, cases, models = evaluate(games,groups,cards,sim)
    metrics.update(info,build=BUILD,engine="2.1.7",simulations=dict(sim.counts),
                   budgets=dict(train=TRAIN,screen=CHECK,audit=EVALUATE))
    check_scene()
    output.parent.mkdir(parents=True,exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as tmp:
        dest = Path(tmp)
        for name,data in (("metrics",metrics),("folds",models),("review",cases)):
            (dest/(name+".json")).write_text(json.dumps(data,ensure_ascii=False,allow_nan=False,indent=2))
        (dest/"review.html").write_text(render(metrics,cases,models,games,groups,cards), encoding="utf8")
        check_scene()
        if output.exists() or output.is_symlink():
            raise ValueError("refusing to overwrite another run")
        dest.rename(output)
    return metrics


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder",type=Path)
    parser.add_argument("output",type=Path)
    parser.add_argument("probe",type=Path)
    parser.add_argument("--root",type=Path,default=Path.home()/"Library/Application Support/FirestoneUIPrototype")
    args = parser.parse_args()
    os.umask(0o077)
    os.nice(12)
    print(json.dumps(run(args.folder,args.root,args.output,args.probe)["pooled"],allow_nan=False))
