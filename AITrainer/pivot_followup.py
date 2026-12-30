"""Display-only evidence of what happened to a purchase during recruitment."""
from itertools import groupby
from collections import Counter
import json
import subprocess

from phase_one import key


def zone(state, item):
    """Match one instance. A transformed or duplicated token is inconclusive."""
    matches = [(name, slot, card) for name in ("hand", "board", "shop", "spells")
               for slot, card in enumerate(state[name], 1) if card["token"] == item["token"]]
    if len(matches) != 1 or matches[0][2] != item:
        return None, None
    return matches[0][:2]


def outcome(sequence, index):
    purchase = sequence[index]
    item, state = purchase["target"], purchase["after"]
    result = dict(result="unknown", boughtGold=state.get("gold"))
    if zone(state, item)[0] != "hand":
        return result
    played = False
    for event in sequence[index+1:]:
        if (event["before"] != state or event.get("gap") or not event.get("after")
                or event["boundary"] not in ("options", "end")):
            return result
        state = event["after"]
        place, slot = zone(state, item)
        if event["kind"] == "play" and event.get("source") == item:
            if played or event["status"] != "confirmed" or place != "board":
                return result
            played = True
            result["playedAt"] = slot
        elif event["kind"] == "sell" and event.get("target") == item:
            if played and event["status"] == "confirmed" and not any(
                    c["token"] == item["token"] for k in ("board", "hand") for c in state[k]):
                result.update(result="sold", soldGold=state.get("gold"))
            return result
        elif place != ("board" if played else "hand"):
            return result
    if played:
        result.update(result="board", lastSlot=zone(state, item)[1])
    else:
        result["result"] = "hand"
    return result


def followups(events):
    # Input has already passed phase_one.audit. Include non-market actions.
    # BLOCK_END delimits an action, not the final combat formation.
    found = {}
    for _, series in groupby(events, key):
        sequence = list(series)
        for index, event in enumerate(sequence):
            if event["kind"] == "buy" and "row" in event:
                if event["row"] in found or event["status"] != "confirmed":
                    raise ValueError("unverified or duplicate purchase")
                found[event["row"]] = outcome(sequence, index)
    return found


def verify_lineups(probe, build, events, rows, purchases):
    """Compare card order only. Keep the final board out of combat inputs."""
    pending, requests, boards = [], [], []
    offsets = Counter()
    for _, series in groupby(events, key):
        seq = list(series)
        last = seq[-1]
        post = last.get("after") or {}
        board = [c["card"] for c in post.get("board", [])]
        for e in seq:
            if "row" not in e:
                continue
            group, index = e["group"], e["row"]
            offset = offsets[group]
            offsets[group] += 1
            if index not in purchases:
                continue
            usage = purchases[index]["usage"]
            usage["lineup"] = "missing"
            r = rows[index]
            if (group < 0 or not board or not all(board) or r.get("gold") is None or
                    last["boundary"] not in ("options", "end")):
                continue
            fields = "group turn tier gold hand board shop boardStrength strength"
            req = {k:r[k] for k in fields.split()}
            requests.append(dict(req, offset=offset, layouts=[], life=0, stress=False))
            boards.append(board)
            pending.append(usage)
    if pending:
        raw = json.dumps(dict(build=build, probes=requests, checkBoards=boards)).encode()
        res = subprocess.run([str(probe.resolve(strict=True)), "--verify-lineups"],
                             input=raw, stdout=subprocess.PIPE, check=True)
        labels = json.loads(res.stdout)
        if (not isinstance(labels, list) or len(labels) != len(pending) or
                any(v not in ("same", "different", "missing") for v in labels)):
            raise ValueError("invalid lineup response, rebuild the offline probe")
        for usage, label in zip(pending, labels, strict=True):
            usage["lineup"] = label
    return dict(Counter(x["usage"]["lineup"] for x in purchases.values()))
