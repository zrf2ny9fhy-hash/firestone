"""Run the shop comparison offline and generate a private, interactive review."""
import argparse
from dataclasses import replace, asdict
import json
import os
from pathlib import Path
import tempfile

from scene_guard import check_scene


def exercise(r, menu, cards, fold, previous, streak, frozen, updated, options, successor=None):
    """Whitelist the displayed facts. No raw log, identity or source path in the page."""
    from route_policy import LABELS, BUY
    for plan in updated[1]:
        if plan.action in options:
            slots = options[plan.action]
            best = max(range(len(slots)), key=lambda j: slots[j]["logit"])
            if best != (plan.target if plan.action == BUY else plan.sold):
                raise ValueError("review slot differs from evaluation")

    def zone(key, strength):
        return [dict(name=cards[c].get("name") or c, power=p)
                for c, p in zip(r[key], r[strength], strict=True)]

    after = None
    if r["label"] == "sell" and successor and successor["linked"]:
        if any(r[k] != successor[k] for k in ("group", "turn")):
            raise ValueError("invalid sale continuity")
        after = dict(action=LABELS.index(successor["label"]),
                     target=successor.get("previousShopSlot") if successor["label"] == "buy" else None,
                     listed=len(set(successor["allowed"])) > 1)
    return dict(fold=fold, turn=r["turn"], tier=r["tier"], gold=r.get("gold"), hand=r["hand"],
                life=menu.situation.life, board=zone("board", "boardStrength"), shop=zone("shop", "strength"),
                spells=r["spells"], buy=menu.buy, spell=menu.spell, roll=menu.roll, upgrade=menu.upgrade,
                previous=LABELS.index(previous) if previous else None, streak=streak,
                scores=frozen[0], plans=[asdict(q) for q in frozen[1]], slots=options,
                actual=LABELS.index(r["label"]), sold=r.get("soldSlot"), bought=r.get("boughtSlot"),
                after=after)


def run(folder):
    check_scene()
    import chain_policy as chain
    import directions
    import route_policy as route
    import shop_policy as shop
    from phase_one import read
    from price_walkforward import EPOCHS, WARMUP, development, guard
    from recruit_catalog import verify

    guard()
    batch, trace, library = (read(folder, name+".json") for name in ("batch", "trace", "library"))
    cards = verify(batch, library)
    rows, _, groups, reserved, reserved_groups = development(batch, trace)
    events = [e for e in trace["events"] if e["group"] in groups and "row" in e]
    menus = [replace(route.menu(e["before"], e["context"]["prices"]),
                     situation=directions.assess(batch["build"], e["context"], chain.visible(r), cards))
             for r, e in zip(rows, events, strict=True)]
    collected = {key: {} for key in ("anchor", "history", "paired", "reranked")}
    folds, cases = [], []
    for fold, group in enumerate(groups[WARMUP:], 1):
        guard()
        a = sum(r["group"] < group for r in rows)
        b = a + sum(r["group"] == group for r in rows)
        train, test = rows[:a], rows[a:b]
        pairs = shop.contrasts(train)
        train_items = list(shop.enriched(train, menus[:a], cards))
        plain = list(route.batches(train, menus[:a], cards))
        weights = dict(anchor=route.fit_decisions(train, plain),
                       conditional=route.fit_decisions(train, list(shop.conditional_items(plain, train))),
                       history=route.fit_decisions(train, train_items),
                       paired=route.fit_decisions(train, train_items, shop.contrast_loss(train_items, pairs)))
        guard()
        test_items = [x for x in shop.enriched(test, menus[a:b], cards) if sum(chain.mask_for(test[x[0]])) > 1]
        predictions = {k: route.predict_decisions(weights[k], test_items) for k in ("history", "paired")}
        predictions["anchor"] = route.predict(weights["anchor"], test, menus[a:b], cards)
        plain_test = [x for x in route.batches(test, menus[a:b], cards) if sum(chain.mask_for(test[x[0]])) > 1]
        conditional = route.predict_decisions(weights["conditional"], plain_test)
        predictions["reranked"] = shop.rerank(predictions["anchor"], conditional)
        slots = shop.slot_options(weights["conditional"], plain_test, test, cards)
        folds.append(dict(fold=fold, train=a, pairs=len(pairs), scores={
            k: shop.grade(test, v) for k, v in predictions.items()}))
        if fold == 1:
            start = a
        for k, pred in predictions.items():
            collected[k].update({a-start+i: item for i, item in pred.items()})
        for i, _, previous, streak, _ in chain.windows(test):
            if i in predictions["paired"]:
                cases.append(exercise(test[i], menus[a+i], cards, fold, previous, streak,
                                      predictions["anchor"][i], predictions["reranked"][i], slots[i],
                                      test[i+1] if i+1 < len(test) else None))
    pooled = {k: shop.grade(rows[start:], v) for k, v in collected.items()}
    report = dict(schema=1, mode=batch["mode"], build=batch["build"], epochs=EPOCHS,
                  labels=route.LABELS, pairWeight=shop.PAIR_WEIGHT, developmentRows=len(rows),
                  reservedRows=reserved, reservedGroups=reserved_groups, folds=folds, pooled=pooled)
    checkpoint = dict(schema=1, task="shop-history", build=batch["build"], mode=batch["mode"],
                      catalog=library["sha256"], labels=route.LABELS, trainingGroups=len(groups)-1,
                      scene=("bias",)+route.actions.FEATURES+directions.SCENE, historyExtra=shop.EXTRA,
                      follow=route.FOLLOW, weights=weights, objects=route.operations.SELL+route.operations.BUY+
                      route.BUDGET+route.SALE+directions.OBJECTS)
    return report, cases, checkpoint


def export(folder, output):
    check_scene()
    import torch
    from shop_review import render
    if output.exists() or output.is_symlink():
        raise ValueError("输出目录已存在")
    report, cases, checkpoint = run(folder)
    check_scene()
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as temp:
        dest = Path(temp)
        (dest/"metrics.json").write_text(json.dumps(report, indent=2, allow_nan=False), encoding="utf8")
        (dest/"review.html").write_text(render(report["build"], cases), encoding="utf8")
        torch.save(checkpoint, dest/"last-fold.pt")
        check_scene()
        if output.exists() or output.is_symlink():
            raise ValueError("输出目录已存在")
        dest.rename(output)
    return report


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    os.umask(0o077)
    if hasattr(os, "nice"):
        os.nice(12)
    check_scene()
    import torch
    torch.set_num_threads(1)
    torch.set_num_interop_threads(1)
    print(json.dumps(export(args.folder, args.output)["pooled"], indent=2))
