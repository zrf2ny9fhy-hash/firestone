"""Visible hand choices and audited transitions after a proposed sale."""
from collections import Counter
from dataclasses import dataclass
import hashlib
import json

from directions import BUILD, IDEAS, normal
from recruit_catalog import CATALOGS

SELL = "TB_BaconShop_DragSell"
KINDS = ("buy", "spell", "sell", "refresh", "upgrade", "play")
SCENE = ("bias", "turn", "tier", "gold", "unknown_gold", "hand", "board", "full", "shop",
         "can_buy", "can_buy_spell", "can_sell", "can_roll", "can_upgrade", "life_low",
         "minions", "spells", "battlecry_space", "minion_space", "full_hand")
MEMORY = tuple("last_" + k for k in KINDS) + ("just_gained", "bought_in_last_four")
TARGET = ("minion", "tavern_spell", "tier", "base_stats", "battlecry", "deathrattle",
          "magnetic", "shared", "same_board", "core", "copies", "full_minion",
          "room_for_battlecry", "only_space_minion", "minion_while_poor")
RECENT = ("new", "just_bought", "recent_purchase", "new_minion", "new_spell")
TYPE = ("bias", "turn", "gold", "unknown_gold", "life_low", "full", "one_slot",
        "minions", "spells", "battlecry_space", "last_sell", "last_play",
        "new_minion", "new_spell", "bought_minion", "bought_spell")
SALE = ("bias", "one_slot_left", "hand", "minion", "spell", "one_slot_and_minion",
        "one_left", "two_left", "three_left", "four_plus", "can_buy",
        "can_buy_spell", "can_upgrade", "has_battlecry")


def catalog(path):
    raw = path.read_bytes()
    if hashlib.sha256(raw).hexdigest() != CATALOGS[BUILD]:
        raise ValueError("full card catalog does not match build")
    return {c["id"]: c for c in json.loads(raw)}


def confirmed(e):
    return (e.get("status") == "confirmed" and e["kind"] in KINDS
            and (e["kind"] == "play" or "row" in e))


def connected(a, b):
    """No intervening events, tag gaps, reconnects or silently rejected market links."""
    if not a or not b or not confirmed(a) or not confirmed(b):
        return False
    if any(a[k] != b[k] for k in ("group", "segment", "turn")):
        return False
    if b.get("gap") or not a.get("after") or a["after"] != b["before"]:
        return False
    if "row" in a and "row" in b and not b["linked"]:
        return False
    return True


def load(folder, cache):
    from phase_one import read
    from price_walkforward import development
    from recruit_catalog import verify
    batch, trace = read(folder, "batch.json"), read(folder, "trace.json")
    verify(batch, read(folder, "library.json"))
    if batch["build"] != BUILD:
        raise ValueError("no hand features for this build")
    cards = catalog(cache / (BUILD.split(".")[-1] + ".json"))
    rows, _, groups, reserved, _ = development(batch, trace)
    events = [e for e in trace["events"] if e["group"] in groups]
    if [e["group"] for e in events] != sorted(e["group"] for e in events):
        raise ValueError("unexpected trace order")
    for e in events:
        if "row" in e:
            e["linked"] = rows[e["row"]]["linked"]
    return events, groups, reserved, cards


@dataclass(frozen=True)
class Menu:
    scene: tuple
    choices: tuple
    features: tuple
    market: bool
    ambiguous: bool = False

    @property
    def decision(self):
        return self.market and bool(self.choices)

    @property
    def minions(self):
        return frozenset(c for c, t in zip(self.choices, self.features, strict=True) if t[0])

    @property
    def mixed(self):
        return 0 < len(self.minions) < len(self.choices)


@dataclass(frozen=True)
class Example:
    menu: Menu
    card: str | None  # None is a market action. Never passed into the feature builder.
    forecast: Menu | None
    multi_sale: bool
    index: int


def sale_features(menu):
    """Both real and hypothetical states use their own budget and button evidence."""
    s = dict(zip(SCENE + MEMORY, menu.scene, strict=True))
    gold = None if s["unknown_gold"] else round(s["gold"]*10)
    minion = s["minions"] > 0
    return (1., s["board"] == 6/7, s["hand"], minion, s["spells"] > 0,
            s["board"] == 6/7 and minion, gold == 1, gold == 2, gold == 3,
            gold is not None and gold >= 4, s["can_buy"], s["can_buy_spell"],
            s["can_upgrade"], s["battlecry_space"])


def type_features(menu):
    """Conditional choice between spells and minions, using visible candidates only."""
    s = dict(zip(SCENE + MEMORY, menu.scene, strict=True))
    candidates = [dict(zip(TARGET + RECENT, fields, strict=True)) for fields in menu.features]
    return (1., s["turn"], s["gold"], s["unknown_gold"], s["life_low"],
            s["full"], s["board"] == 6/7, s["minions"], s["spells"],
            s["battlecry_space"], s["last_sell"], s["last_play"],
            any(t["new_minion"] for t in candidates), any(t["new_spell"] for t in candidates),
            any(t["recent_purchase"] and t["minion"] for t in candidates),
            any(t["recent_purchase"] and not t["minion"] for t in candidates))


def identity(c):
    return c["token"], c["card"]


def visible(before, offered, context, turn, history, cards, *, sold=None):
    """No event label, selected ID, candidates, results or future quotes as inputs.

    If sold is supplied, evaluate that specific hypothetical sale, using the pre-sale
    hand and pre-sale quotes only. All hand cards are then *possible*, not verified.
    """
    hand = before["hand"]
    board = list(before["board"])
    gold = before.get("gold")
    if sold is not None:
        if type(sold) is not int or not 0 <= sold < len(board):
            raise ValueError("invalid proposed sale")
        board.pop(sold)
        if gold is not None:
            gold += 1
    names = [c["card"] for c in board]
    offered = Counter(offered)
    counts = Counter(c["card"] for c in hand)
    if (len({c["token"] for c in hand}) != len(hand) or len(hand) > 10 or len(board) > 7
            or any(k not in cards for k in counts)):
        raise ValueError("invalid hand or catalog coverage")
    # Preserve only identity by card type. Server token order is not screen order.
    keys = tuple(sorted(c for c in counts if sold is not None or offered[c]))
    if any(cards[c]["type"] not in ("MINION", "BATTLEGROUND_SPELL", "SPELL") for c in keys):
        raise ValueError("unsupported hand type")
    minions = {c for c in keys if cards[c]["type"] == "MINION"}
    tags = {c: set(cards[c].get("mechanics") or ()) for c in keys}
    space = len(names) < 7
    buttons = {p["kind"] for p in context["prices"]}
    if offered[SELL] and names:
        buttons.add("sell")
    market = bool(buttons) or sold is not None
    if not market and not keys:
        raise ValueError("no observed alternative")
    low = (context.get("health") is not None and context.get("armor") is not None
           and context["health"] + context["armor"] <= 15)
    scene = [1., min(turn, 20)/20, before["tier"]/7, min(gold or 0, 15)/10, gold is None,
             len(hand)/10, len(board)/7, not space, len(before["shop"])/7,
             *(k in buttons for k in KINDS[:-1]), low, len(minions)/10, (len(keys)-len(minions))/10,
             space and any("BATTLECRY" in tags[c] for c in minions), space and bool(minions), len(hand) == 10]
    last = "sell" if sold is not None else history[-1]["kind"] if history else None
    previous = history[-1]["before"]["hand"] if history else hand
    gained = {identity(c) for c in hand} - {identity(c) for c in previous}
    purchases = {identity(h["target"]) for h in history if h["kind"] in ("buy", "spell")}
    units = {k: {identity(c) for c in hand if c["card"] == k} for k in keys}
    scene += [*(last == k for k in KINDS),
              any(s & gained for s in units.values()), any(s & purchases for s in units.values())]
    fields = []
    for c in keys:
        spec = cards[c]
        m, cry = c in minions, "BATTLECRY" in tags[c]
        fresh = bool(units[c] & gained)
        bought = bool(units[c] & purchases)
        races = set(spec.get("races") or ())
        shared = 0
        for b in names:
            other = set(cards[b].get("races") or ())
            shared += bool(races and other and (races & other or "ALL" in races | other))
        x = (m, spec["type"] == "BATTLEGROUND_SPELL", spec.get("techLevel", 0)/7,
             min(40, spec.get("attack", 0)+spec.get("health", 0))/20, cry,
             "DEATHRATTLE" in tags[c], "MAGNETIC" in tags[c], shared/7, c in names, normal(c) in IDEAS,
             counts[c]/10, m and not space, cry and space, m and len(board) == 6,
             m and gold is not None and gold < 3,
             fresh, bought and last in ("buy", "spell") and fresh, bought, fresh and m, fresh and not m)
        fields.append(x)
    overlap = any(k in names or offered[k] < counts[k] for k in keys)
    return Menu(tuple(scene), keys, tuple(fields), market, overlap)


def examples(events, cards):
    """Construct a real menu at every step and a second question for contiguous sales."""
    chain = []
    for i, event in enumerate(events):
        if not confirmed(event):
            chain = []
            continue
        if not chain or not connected(chain[-1], event):
            chain = []
        menu = visible(event["before"], event["offered"], event["context"], event["turn"], chain, cards)
        card = event["source"]["card"] if event["kind"] == "play" else None
        if (card is None and not menu.market) or (card is not None and card not in menu.choices):
            raise ValueError("observed choice missing from menu")
        forecast, multi = None, False
        if chain and chain[-1]["kind"] == "sell":
            sale = chain[-1]
            slot = sale["before"]["board"].index(sale["target"])
            forecast = visible(sale["before"], sale["offered"], sale["context"], sale["turn"],
                               chain[:-1], cards, sold=slot)
            multi = len(set(sale["allowed"])) > 1
        yield Example(menu, card, forecast, multi, i)
        chain = (chain + [event])[-4:]
