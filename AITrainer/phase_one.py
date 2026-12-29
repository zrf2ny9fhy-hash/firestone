"""Check event evidence independently of the Swift labels, then render local replay."""
from collections import Counter
import hashlib
import json
from pathlib import Path
import sys

import torch

import actions
import recruit
from action_review import join
from observer import analyze
from recruit_catalog import CATALOGS, verify

MARKET = set(actions.LABELS)
ZONE = {"buy": "shop", "spell": "spells", "sell": "board"}


def ids(cards):
    return [c["token"] for c in cards]


def classify(e):
    """Only observable deltas. A deferred resolution is not a confirmed effect."""
    kind = e["kind"]
    pre, post = e["before"], e.get("after")
    target, source = e.get("target"), e.get("source")
    if not e["optionOK"]:
        return "missing_option"
    if kind == "choice":
        return "selection" if target and target in e["candidates"] else "missing_target"
    if not post or e["boundary"] not in ("end", "options"):
        return "incomplete"
    if kind in ZONE:
        if not target or target not in e["candidates"] or target not in pre[ZONE[kind]]:
            return "missing_target"
        if kind in ("buy", "sell") and any(c not in e["candidates"] for c in pre[ZONE[kind]]):
            return "partial_menu"
        if kind == "sell":
            changed = target["token"] not in ids(post["board"]+post["hand"])
        else:
            changed = target in post["hand"] and target["token"] not in ids(post[ZONE[kind]])
    elif kind == "refresh":
        old, new = set(ids(pre["shop"])), set(ids(post["shop"]))
        changed = new-old and (not old or old-new)
    elif kind == "upgrade":
        changed = post["tier"] == pre["tier"]+1
    elif kind == "move":
        a, b = ids(pre["board"]), ids(post["board"])
        if source not in pre["board"] or sorted(a) != sorted(b):
            return "ambiguous"
        if pre == post:
            return "unchanged"
        changed = a.index(source["token"]) != b.index(source["token"])
    elif kind == "freeze":
        changed = set(pre["frozen"]) != set(post["frozen"])
    elif kind == "play":
        if target and target not in e["candidates"]:
            return "missing_target"
        changed = source in pre["hand"] and source["token"] not in ids(post["hand"])
    else:
        return "ambiguous"
    return "confirmed" if changed else "ambiguous"


def key(e):
    return e["group"], e["segment"], e["turn"]


def check_previous_shop(row, event, previous):
    # Swift omits the slot when the exact instance was not visible before
    # the previous linked action. A same-name replacement is a new target.
    tokens = ids(event["before"]["shop"])
    if any(type(t) is not int or t <= 0 for t in tokens) or len(tokens) != len(set(tokens)):
        raise ValueError("invalid or duplicate shop token")
    expected = None
    if row["linked"] and event["kind"] == "buy":
        target = event["target"]
        if type(target["token"]) is not int:
            raise ValueError("invalid purchase token")
        expected = next((i for i, card in enumerate(previous["before"]["shop"])
                         if card == target), None)
    if "previousShopSlot" in row and type(row["previousShopSlot"]) is not int:
        raise ValueError("invalid previousShopSlot")
    if row.get("previousShopSlot") != expected:
        raise ValueError("previousShopSlot does not match linked shop instance")


def audit(trace, batch):
    if (trace["build"] != batch["build"] or trace["build"] not in CATALOGS or
            trace["mode"] != batch["mode"] or trace["mode"] != "GT_BATTLEGROUNDS"):
        raise ValueError("incompatible trace")
    events, rows = trace["events"], batch["actions"]["rows"]
    counts = Counter()
    indices = []
    previous = None
    for e in events:
        status = classify(e)
        counts[status] += 1
        e["status"] = status
        e["gap"] = (previous is not None and key(e) == key(previous)
                    and previous.get("after") != e["before"])
        if "row" in e:
            ix = e["row"]
            if (type(ix) is not int or ix != len(indices) or ix >= len(rows)
                    or status != "confirmed" or e["kind"] not in MARKET):
                raise ValueError(f"unverified training event {ix}: {status}")
            indices.append(ix)
            row, pre = rows[ix], e["before"]
            if (row["group"], row["turn"], row["label"]) != (e["group"], e["turn"], e["kind"]):
                raise ValueError("action misalignment")
            if type(row.get("linked")) is not bool:
                raise ValueError("invalid action link")
            if row["linked"] and (e["gap"] or not previous or key(previous) != key(e) or previous.get("row") != ix-1):
                raise ValueError("link crosses a decision or reconnect")
            if (row.get("gold") != pre.get("gold") or row["tier"] != pre["tier"]
                    or row["hand"] != len(pre["hand"])
                    or any(row[k] != [c["card"] for c in pre[k]] for k in ("board", "shop"))
                    or row["spellCards"] != sorted(c["card"] for c in pre["spells"])):
                raise ValueError("pre-action snapshot drift")
            for kind, slot in (("sell", "soldSlot"), ("buy", "boughtSlot")):
                if e["kind"] == kind:
                    options = pre[ZONE[kind]]
                    if (type(row.get(slot)) is not int or not 0 <= row[slot] < len(options)
                            or options[row[slot]] != e["target"]
                            or any(c not in e["candidates"] for c in options)):
                        raise ValueError("illegal target in ranking data")
            check_previous_shop(row, e, previous)
            e["allowed"] = row["allowed"]
            if e["kind"] not in row["allowed"] or not set(row["allowed"]) <= MARKET:
                raise ValueError("illegal source")
        previous = e
    if len(indices) != len(rows) or not rows:
        raise ValueError("training rows missing evidence")
    purchases = batch["rows"]
    links = join(rows, purchases)
    if len(links) != len(purchases) or len(links) != sum(
            r["label"] == "buy" and len(r["shop"]) > 1 for r in rows):
        raise ValueError("unpaired purchase")
    for i, j in links.items():
        if rows[i]["boughtSlot"] != purchases[j]["target"]:
            raise ValueError("purchase target drift")
    exclusions = [dict(event=i, kind=e["kind"], status=e["status"])
                  for i, e in enumerate(events, 1) if e["kind"] in MARKET and "row" not in e]
    return dict(events=len(events), labels=len(rows), evidence=dict(counts), exclusions=exclusions,
                market_attempts=sum(e["kind"] in MARKET for e in events),
                gaps=sum(e["gap"] for e in events),
                groups=len({e["group"] for e in events}),
                by_action=dict(Counter(e["kind"] for e in events)))


def read(folder, name):
    return json.loads((folder/name).read_text())


def predict(folder, batch, library, events):
    cards = verify(batch, library)
    _, _, held = recruit.partition(batch["actions"]["rows"])
    _, _, purchases = recruit.partition(batch["rows"])
    action_data = actions.tensors(held, cards)
    policy = torch.load(folder/"action-policy.pt", weights_only=True, map_location="cpu")
    ranker = torch.load(folder/"candidate.pt", weights_only=True, map_location="cpu")
    for checkpoint in (policy, ranker):
        if checkpoint["catalog"] != library["sha256"] or any(checkpoint[k] != batch[k] for k in ("build", "mode")):
            raise ValueError("incompatible checkpoint")
    logits = actions.infer(policy["kind"], policy["weights"], *action_data[:2])
    if actions.evaluate(logits, action_data) != read(folder,"action-metrics.json")["metrics"][policy["kind"]]:
        raise ValueError("prediction mismatch")
    data = recruit.tensors(purchases, cards, ranker["popularity"])
    scores = recruit.ensemble(ranker["kind"], ranker["weights"], data)
    if recruit.metrics(scores, data) != read(folder, "metrics.json")["evaluation"][ranker["kind"]]:
        raise ValueError("purchase prediction mismatch")
    ranks = scores.argmax(1)
    linked = join(held, purchases)
    by_row = {e["row"]: e for e in events if "row" in e}
    pos = {id(row):i for i,row in enumerate(batch["actions"]["rows"])}
    j = 0
    for i, row in enumerate(held):
        if len(row["allowed"]) < 2:
            continue
        e = by_row[pos[id(row)]]
        e["prediction"] = actions.LABELS[int(logits[j].argmax())]
        if i in linked:
            e["buy_rank"] = int(ranks[linked[i]])
        j += 1


def main(folder, render):
    recruit.check_scene()
    trace, batch = read(folder,"trace.json"), read(folder,"batch.json")
    report = audit(trace, batch)
    if not render:
        print("Phase 1 audit", report)
        (folder/"audit.json").write_text(json.dumps(report, indent=2))
        return
    if report != read(folder,"audit.json"):
        raise ValueError("audit changed")
    library = read(folder, "library.json")
    predict(folder, batch, library, trace["events"])
    path = folder.parent/"catalogs"/(trace["build"].split(".")[-1]+".json")
    raw = path.read_bytes()
    if hashlib.sha256(raw).hexdigest() != CATALOGS[trace["build"]]:
        raise ValueError("catalog mismatch")
    names = {c["id"]:c.get("name") or c["id"] for c in json.loads(raw)}
    used = {c["card"] for e in trace["events"] for c in e["candidates"]+[e.get("source"),e.get("target")] if c}
    used.update(c["card"] for e in trace["events"] for s in (e["before"],e.get("after") or {})
                for k in ("board","shop","spells","hand") for c in s.get(k, []))
    for e in trace["events"]:
        used.update(v for k,v in e.get("context", {}).items() if k in ("hero", "power") and v)
    observations = analyze(trace["events"])
    (folder/"observations.json").write_text(json.dumps(observations, indent=2))
    payload = dict(trace, report=report, names={k:names.get(k,k) for k in sorted(used)})
    html = Path(__file__).with_name("phase_one.html").read_text()
    data = json.dumps(payload, ensure_ascii=False, separators=(",",":")).replace("<", r"\u003c")
    (folder/"phase-one.html").write_text(html.replace("__TRACE__", data))


if __name__ == "__main__":
    torch.set_num_threads(1)
    main(Path(sys.argv[1]), "--render" in sys.argv)
