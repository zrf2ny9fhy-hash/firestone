"""Chronological hand-policy experiments. Keep the newest group outside development."""
import argparse
import json
import os
from pathlib import Path
import tempfile

from scene_guard import check_scene


def train(rows):
    import hand_policy as hp
    plain = hp.fit(rows, False)
    memory = hp.fit(rows, True)
    return dict(prior=hp.history_prior(rows), plain=plain, memory=memory, kind=hp.fit_type(rows),
                forecast=hp.fit_sale(rows, True), settled=hp.fit_sale(rows, False))


def predictions(weights, menu, sale=None):
    import hand_policy as hp
    plain = hp.predict(weights["plain"], menu)
    memory = hp.predict(weights["memory"], menu)
    split = hp.Prediction(plain.play, memory.order)
    return dict(prior=hp.baseline(weights["prior"], menu), plain=plain, memory=memory,
                typed=hp.with_type(weights["kind"], menu, split),
                split=split, sale=hp.with_sale(weights[sale], menu, split) if sale else split)


def metrics(records):
    from hand_data import SCENE
    from hand_policy import grade
    def compare(field, condition):
        selected = [r for r in records if condition(r[0])]
        return {model: grade((r[0].card, r[field][model]) for r in selected)
                for model in ("prior", "plain", "memory", "split", "sale", "typed")}
    return dict(choice=compare(1, lambda r: r.menu.decision),
                clean=compare(1, lambda r: r.menu.decision and not r.menu.ambiguous),
                forecast=compare(2, lambda r: r.multi_sale),
                settled=compare(1, lambda r: r.multi_sale),
                fullSale=compare(1, lambda r: r.multi_sale and r.forecast.scene[SCENE.index("board")] == 6/7),
                afterMinion=compare(1, lambda r: r.multi_sale and r.card in r.menu.minions),
                afterSpell=compare(1, lambda r: r.multi_sale and r.card is not None and r.card not in r.menu.minions),
                mixed=compare(1, lambda r: r.menu.decision and r.menu.mixed),
                commonForecast=compare(2, lambda r: r.multi_sale and r.forecast.decision and r.menu.decision),
                commonSettled=compare(1, lambda r: r.multi_sale and r.forecast.decision and r.menu.decision))


def run(folder, cache):
    check_scene()
    import hand_data as hd
    from price_walkforward import WARMUP, EPOCHS, guard
    from recruit_catalog import CATALOGS
    guard()
    events, groups, reserved, cards = hd.load(folder, cache)
    records, folds = [], []
    for i, g in enumerate(groups[WARMUP:], 1):
        guard()
        earlier = [e for e in events if e["group"] < g]
        testing = [e for e in events if e["group"] == g]
        train_rows = list(hd.examples(earlier, cards))
        weights = train(train_rows)
        test = list(hd.examples(testing, cards))
        batch = [(r, predictions(weights, r.menu, "settled" if r.forecast else None),
                  predictions(weights, r.forecast, "forecast") if r.forecast else None)
                 for r in test]
        # Grade after all decisions in this group have frozen predictions.
        folds.append(dict(fold=i, trainingRows=len(train_rows), trainingChoices=sum(r.menu.decision for r in train_rows),
                          trainingPairs=sum(r.forecast is not None for r in train_rows), metrics=metrics(batch)))
        records.extend((r, a, b, i, testing) for r, a, b in batch)
    sales = sum(e["kind"] == "sell" and "row" in e and len(set(e["allowed"])) > 1
                for e in events if e["group"] in groups[WARMUP:])
    report = dict(schema=1, build=hd.BUILD, labels=["market", "play"], epochs=EPOCHS,
                  groups=len(groups), reservedRows=reserved, multiSales=sales,
                  salesWithFollow=sum(r.multi_sale for r, *_ in records), pooled=metrics(records), folds=folds)
    report["sample"] = dict(events=len(events), confirmed=sum(hd.confirmed(e) for e in events),
                            plays=sum(hd.confirmed(e) and e["kind"] == "play" for e in events),
                            testSteps=len(records), testPlays=sum(r.card is not None for r, *_ in records))
    checkpoint = dict(schema=1, task="offline-hand", build=hd.BUILD, catalog=CATALOGS[hd.BUILD],
                      trainingGroups=len(groups)-1, scene=hd.SCENE, target=hd.TARGET, sale=hd.SALE,
                      memory=hd.MEMORY, recent=hd.RECENT, kind=hd.TYPE, weights=weights)
    return report, checkpoint, records, cards


def exercise(record, cards):
    from collections import Counter
    row, current, projected, fold, events = record
    event = events[row.index]
    action = event["kind"]

    def name(key):
        return cards[key].get("name") or key

    def snapshot(e, menu, guesses):
        before = e["before"]
        hand = Counter(c["card"] for c in before["hand"])
        context = e["context"]
        life = (context["health"] + context["armor"]
                if context.get("health") is not None and context.get("armor") is not None else None)
        def score(pred):
            return dict(p=pred.play, first=menu.choices.index(pred.order[0]) if pred.order else None)
        return dict(gold=before.get("gold"), board=[name(c["card"]) for c in before["board"]],
                    shop=[name(c["card"]) for c in before["shop"]+before["spells"]],
                    life=life, tier=before["tier"], ambiguous=menu.ambiguous,
                    hand=[dict(name=name(k), count=hand[k], unit=cards[k]["type"] == "MINION")
                          for k in menu.choices],
                    waiting=[name(c["card"]) for c in before["hand"] if c["card"] not in menu.choices],
                    guesses={k:score(guesses[k]) for k in ("plain", "memory", "split", "sale", "typed")})

    def answer(menu):
        if row.card is None:
            return -1
        return menu.choices.index(row.card) if row.card in menu.choices else None

    result = dict(fold=fold, turn=event["turn"], settled=snapshot(event, row.menu, current),
                  answer=answer(row.menu), action=action, multi=row.multi_sale)
    if row.card is None and action in ("sell", "buy", "spell"):
        result["target"] = name(event["target"]["card"])
    if row.forecast is not None:
        sale = events[row.index-1]
        result.update(forecast=snapshot(sale, row.forecast, projected),
                      sold=sale["before"]["board"].index(sale["target"]), prior=answer(row.forecast),
                      newInstance=(row.card is not None and event["source"] not in sale["before"]["hand"]))
    return result


def export(folder, cache, output):
    check_scene()
    import torch
    from hand_review import render
    if output.exists() or output.is_symlink():
        raise ValueError("choose an unused output directory")
    report, checkpoint, records, cards = run(folder, cache)
    check_scene()
    drills = [exercise(row, cards) for row in records if row[0].menu.decision or row[0].multi_sale]
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as temp:
        dest = Path(temp)
        (dest/"metrics.json").write_text(json.dumps(report, indent=2, allow_nan=False), encoding="utf8")
        (dest/"review.html").write_text(render(report["build"], drills), encoding="utf8")
        torch.save(checkpoint, dest/"last-fold.pt")
        check_scene()
        if output.exists() or output.is_symlink():
            raise ValueError("output appeared while training")
        dest.rename(output)
    return report


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("catalogs", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    os.umask(0o077)
    if hasattr(os, "nice"):
        os.nice(12)
    check_scene()
    import torch
    torch.set_num_threads(1)
    torch.set_num_interop_threads(1)
    print(json.dumps(export(args.folder, args.catalogs, args.output)["pooled"], indent=2))
