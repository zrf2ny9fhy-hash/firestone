"""Offline Battlegrounds outlook. The active client's model and preferences are untouched."""
import argparse
import json
import os
from pathlib import Path
import tempfile

from directions import BUILD, IDEAS, normal
from horizon_data import archives, catalog, recruit_notes
from horizon_policy import evaluate, window
from scene_guard import check_scene as guard


def snapshot(board, notes, cards):
    units = []
    for card, stats in zip(board.cards,board.stats,strict=True):
        core = IDEAS.get(normal(card))
        units.append(dict(name=cards[card]["name"], stats=stats, core=core.name if core else None))
    return dict(turn=board.turn, tier=board.tier, life=board.life, strength=board.strength,
                units=units, notes=notes)


def display(cases, notes, cards):
    rows = []
    for fold,game,t,probabilities in cases:
        frames = [snapshot(game.turns[t],notes.get((game.group,t)),cards)]
        for distance in (1,2):
            seq = window(game,t,distance)
            frames.append(snapshot(seq[-1],notes.get((game.group,t+distance)),cards) if seq else None)
        rows.append(dict(fold=fold, frames=frames, predictions=probabilities))
    return rows


def run(folder,root,output):
    if output.exists() or output.is_symlink():
        raise ValueError("choose an unused output directory")
    guard()
    from phase_one import read
    from price_walkforward import development
    from recruit_catalog import verify
    from horizon_review import render
    guard()
    batch, trace = read(folder,"batch.json"), read(folder,"trace.json")
    verify(batch,read(folder,"library.json"))
    if batch["build"] != BUILD:
        raise ValueError("unsupported build")
    _,_,groups,reserved,_ = development(batch,trace)
    test = [g for g in groups if g >= 0]
    if not test:
        raise ValueError("no development games linked to local combat records")
    cards = catalog(root/"AITrainer"/"catalogs"/(BUILD.split(".")[-1]+".json"))
    guard()
    games, skipped = archives(root,max(test),cards)
    report, cases, model = evaluate(games,test,cards,guard)
    # Outcome and action annotations are assembled only after model evaluation.
    history = [e for e in trace["events"] if e["group"] in test]
    notes = recruit_notes(history,[g for g in games if g.group in test],cards)
    rows = display(cases,notes,cards)
    report.update(build=BUILD, reserved=reserved, skipped=skipped, starts=len(rows),
                  purchases=sum(m["kind"]=="buy" for n in notes.values() for m in n["moves"]))
    guard()
    output.parent.mkdir(parents=True,exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as tmp:
        dest = Path(tmp)
        for name, data in (("metrics",report),("last-fold",dict(build=BUILD,horizons=model))):
            (dest/(name+".json")).write_text(json.dumps(data,allow_nan=False,indent=2),encoding="utf8")
        (dest/"review.html").write_text(render(report,rows),encoding="utf8")
        guard()
        if output.exists() or output.is_symlink():
            raise ValueError("output path already exists")
        dest.rename(output)
    return report


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder",type=Path)
    parser.add_argument("output",type=Path)
    parser.add_argument("--root",type=Path,default=Path.home()/"Library/Application Support/FirestoneUIPrototype")
    args = parser.parse_args()
    os.umask(0o077)
    if hasattr(os,"nice"):
        os.nice(12)
    print(json.dumps(run(args.folder,args.root,args.output)["pooled"],allow_nan=False))
