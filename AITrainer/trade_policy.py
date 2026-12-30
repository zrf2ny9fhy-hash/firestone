"""One-step simulator policy with a revalidated follow-up after a sale."""
from collections import Counter
from dataclasses import dataclass

from trade_corpus import BOARD, BOARD_ID, WIDTH

HAND = BOARD+7*WIDTH
SHOP = HAND+10*40
HAND_ID = BOARD_ID+7
SHOP_ID = HAND_ID+10


@dataclass(frozen=True)
class Plan:
    turn: int
    action: int
    card: int


def observe(game, seat):
    raw, keys = game.observe(seat)
    return memoryview(raw).cast("f"), memoryview(keys).cast("i")


def follow(plan, turn, x, ids, mask):
    # The simulator exposes card IDs, not persistent instance IDs. Never
    # search for a substitute after a slot changes or a new choice opens.
    a = plan.action
    if plan.turn != turn or not mask[a] or not mask[0] or round(x[33]*7) >= 7:
        return None
    if 8 <= a < 16:
        return a if ids[SHOP_ID+a-8] == plan.card else None
    if 46 <= a < 126:
        return a if ids[HAND_ID+(a-46)//8] == plan.card else None
    return None


def value(x, offset, key, terms, scale, early, races):
    # Score attack, survivability and combat keywords separately from the
    # fitted value. Discount outliers, but do not cap stacked units at base stats.
    attack, hp = x[offset+1]*10, x[offset+2]*10
    result = (attack+hp+12*x[offset+4]+5*x[offset+5]+2*x[offset+8]
              +x[offset+9]*(3+.48*attack)+x[offset+10]*2+4*x[offset+11]
              +x[offset+12]*10+x[offset+13]*15+x[offset+17]*(3+.55*attack))
    if not scale:
        return result
    base, opening, synergy = terms[key]
    if synergy:
        types = [i for i in range(11) if x[offset+20+i]]
        # Outside the board, discount one peer for a possible replacement.
        peers = sum(any(other[i] for i in types) for other in races) if types else 0
        shared = max(0, peers-int(offset < HAND or len(races) == 7))/6
    else:
        shared = 0.
    return result+scale*(base+opening*early+synergy*shared)


def propose(x, ids, mask, default, terms, scale, turn):
    n = round(x[33]*7)
    if n > 7 or n < 0:
        raise ValueError("unexpected board size")
    early = min(1., max(0., (13-turn)/9))
    races = [x[BOARD+i*WIDTH+20:BOARD+(i+1)*WIDTH] for i in range(n)] if scale else []
    owned = list(ids[BOARD_ID:HAND_ID+10])
    buys = []
    for i in range(8):
        k = ids[SHOP_ID+i]
        off = SHOP+40*i
        if not (mask[8+i] and k and x[off+1]):
            continue
        s = value(x, off+9, k, terms, scale, early, races)
        copies = owned.count(k)
        buys.append((s, 8+i, k, copies))
    # Spell timing, hero powers, upgrades and on-board choices use the
    # common scripted controller in every arm.
    if 8 <= default < 16 and not x[SHOP+(default-8)*40+1]:
        return default, None
    if n < 7:
        if buys and 8 <= default < 16:
            return max(buys, key=lambda b: (b[0]+(15 if b[3] else 0), b[1]))[1], None
        return default, None

    sellable = [(value(x, BOARD+i*WIDTH, ids[BOARD_ID+i], terms, scale, early, races), i)
                for i in range(7) if mask[16+i]]
    if not sellable:
        return default, None
    weakest, slot = min(sellable)
    for score, a, key, copies in buys:
        if copies >= 2:
            return a, None
    # Compare an already-owned replacement with a new purchase. After
    # opening one slot, Play at the right end of the six remaining units.
    replacements = [(s-2, a, k) for s, a, k, _ in buys]
    for i in range(10):
        off = HAND+40*i
        k = ids[HAND_ID+i]
        if k and x[off+1] and not x[off+3] and not x[off+6]:
            replacements.append((value(x, off+9, k, terms, scale, early, races), 46+8*i+6, k))
    if replacements:
        best, a, k = max(replacements)
        if best > weakest+3:
            return 16+slot, Plan(turn, a, k)
    if 16 <= default < 23:
        # Decline an unattractive trade. Spend only gold-backed rolls.
        return (1 if mask[1] and x[7]*10 >= 3 and x[12] > 0 else 0), None
    return default, None


class Trader:
    def __init__(self, terms, scale):
        self.terms = terms
        self.scale = scale
        self.pending = None
        self.counts = Counter()
        self.turn = None
        self.steps = 0

    def act(self, g, seat):
        turn = g.turn
        if turn != self.turn:
            self.turn, self.steps = turn, 0
        mask = g.legal_mask(seat)
        default = g.bot_action(seat)
        action = default
        pending, self.pending = self.pending, None
        if self.steps >= 40 and mask[0]:
            self.counts["forced"] += 1
            if pending:
                self.counts["unresolved"] += 1
            action = 0
        elif self.scale is not None:
            if pending:
                x, ids = observe(g, seat)
                choice = follow(pending, turn, x, ids, mask)
                if choice is not None:
                    action = choice
                    self.counts["follow_buy" if choice < 16 else "follow_play"] += 1
                else:
                    self.counts["changed"] += 1
            elif default in (0, 1) or 8 <= default < 23:
                x, ids = observe(g, seat)
                action, self.pending = propose(x, ids, mask, default, self.terms, self.scale, turn)
                if self.pending:
                    self.counts["planned"] += 1
        if action != default:
            self.counts["overrides"] += 1
        if not mask[action]:
            raise ValueError("illegal trade action")
        g.step(seat, action)
        self.steps += 1
        self.counts["steps"] += 1


def play(gym, seed, terms, scale, guard, rivals=()):
    """Run all arms on the same schedule, including the focal script control."""
    game = gym.Game(seed=seed)
    seat = seed % 8
    focal = Trader(terms, scale)
    others = {(seat+i+1) % 8: Trader(t, s) for i, (t, s) in enumerate(rivals)}
    if len(rivals) > 7:
        raise ValueError("too many opponents")
    for _ in range(10000):
        guard()
        if game.is_over():
            if sorted(game.placements()) != list(range(1, 9)):
                raise ValueError("invalid final ranking")
            focal.counts["truncated"] += game.truncated_combats
            focal.counts["limit"] += int(game.turn_limit_end)
            if focal.pending:
                focal.counts["unresolved"] += 1
            return game.placements()[seat], focal.counts
        for other in range(8):
            if other != seat and game.needs_action(other):
                if other in others:
                    others[other].act(game, other)
                else:
                    game.bot_play(other)
        if game.needs_action(seat):
            focal.act(game, seat)
    raise RuntimeError("simulation stalled")
