"""Display-only evidence of what happened to a purchase during recruitment."""
from itertools import groupby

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
