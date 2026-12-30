"""Build-specific battle plans. Only current board, shop and pre-action vitals enter."""
from dataclasses import dataclass


BUILD = "37.2.258741"
SCENE = ("unknown_life", "effective_life", "pressure", "active_engine", "offered_engine", "supported_offer")
OBJECTS = ("core_purchase", "live_support", "different_engine", "lose_engine", "lose_support",
           "healthy_entry", "pressure_slow", "pressure_weaker")
GOLDENS = {"TB_BaconUps_085": "BGS_018", "TB_BaconUps_123": "BGS_071", "TB_BaconUps_135": "BGS_078",
           "TB_BaconUps_109": "BGS_041", "TB_BaconUps_045": "BG_LOE_077"}


@dataclass(frozen=True)
class Idea:
    name: str
    need: str
    order: str
    # Fast means a possible payoff by the next combat, with the right partners.
    fast: bool = False


IDEAS = {
    "BG25_354": Idea("亡语增幅", "有能受益的亡语", "关键亡语靠前，提图斯靠后并远离嘲讽。召唤亡语先检查空位。", True),
    "BG26_ICC_901": Idea("回合末成长", "有回合末触发", "先排回合末触发顺序，再兼顾战斗。达卡莱无需贴着目标。", True),
    "BG22_403": Idea("相邻战吼", "有可重复触发的战吼", "把想触发的战吼放在小瞎眼相邻格，检查随机目标和手牌空间。", True),
    "BG_LOE_077": Idea("战吼循环", "有小瞎眼能重复触发战吼，或手中另有可打出的战吼", "铜须无需贴邻。先检查循环空位，再买入并打出战吼。"),
    "BGS_018": Idea("亡语野兽", "有其他野兽", "戈德林先送，主力野兽后打。提图斯与嘲讽隔开。", True),
    "BG33_884": Idea("进击宝石", "有进击随从", "进击随从靠左，血吻督军留后。留意敌方顺劈。", True),
    "BG37_876": Idea("亡语亡灵", "亡语和亡灵同时在场", "先让亡语随从交换，影魔后置，亡灵主攻手吃到加攻再出手。", True),
    "BGS_071": Idea("机械补盾", "有战斗中召唤机械的来源", "偏折先出手消耗盾，机械召唤源随后送掉，给补盾留出时间。", True),
    "BG37_019": Idea("机械圣盾", "有自带圣盾的随从", "让带盾的随从先交换，硬锤英雄后出手。实际圣盾以当时状态为准。", True),
    "BG37_318": Idea("多族成长", "至少三种可独立受益的类型", "先核对类型和回合末结算，战斗时保护有持续效果的随从。", True),
    "BG32_822": Idea("酒馆法术龙", "有其他龙", "开战增益先结算。若有执念诗心龙，把要保留增益的龙放在它旁边。", True),
    "BGS_041": Idea("战吼龙", "有其他龙，另需持续触发战吼", "留出循环战吼的格子。若用小瞎眼，贴着它的是战吼随从。"),
    "BG33_825": Idea("悬赏海盗", "有悬赏令来源", "船难海贼的亡语可以补资源，满手时先清空间。私掠者无需贴邻。"),
    "BG28_707": Idea("商店元素", "有持续供给酒馆法术的随从", "先施法再找成长后的元素。留钱买下战力，艾泽里特无需站首位。"),
    "BG37_014": Idea("亡语元素", "有其他元素，需核对历史成长", "让裂地元素早于其他元素触发。若有鹦鹉，先检查最左亡语。", True),
    "BG37_883": Idea("回合末元素", "有其他元素", "按额外关键词评估成长。达卡莱无需贴邻，战斗优先让强交换位出手。", True),
    "BG26_523": Idea("自伤恶魔", "有伤害回溯和恶魔，另需自伤来源", "核对回溯与自伤来源再操作。招募成长不会因战斗站在左边加速。"),
    "BG36_097": Idea("弃牌畸变怪", "有可控弃牌来源", "先调整手牌以免误弃，再排战斗顺序。手牌相邻和场上相邻分开看。"),
}


def normal(key):
    return GOLDENS.get(key, key.removesuffix("_G"))


def positioning(board, cards):
    """Inspect relative order, without inventing taunts, opponents or attack targets."""
    keys = list(map(normal, board))
    checks = []
    for i, core in enumerate(keys):
        if core not in IDEAS:
            continue
        tip = IDEAS[core].order
        trigger = {"BG33_884": "BACON_RALLY", "BG37_876": "DEATHRATTLE", "BG25_354": "DEATHRATTLE",
                   "BG22_403": "BATTLECRY"}.get(core)
        if trigger:
            partners = [j for j, k in enumerate(board) if j != i and trigger in cards[k].get("mechanics", ())]
            if core == "BG22_403":
                nearby = [j for j in partners if abs(j-i) == 1]
                if len(nearby) < min(len(partners), 2):
                    move = next(j for j in partners if j not in nearby)
                    tip += f" 比较把第 {move+1} 位移到小瞎眼旁边。"
                if nearby:
                    tip += " 现有相邻战吼在第 " + "、".join(str(j+1) for j in nearby) + " 位。"
            else:
                late = [j for j in partners if j > i]
                if late:
                    tip += f" 可试把第 {late[0]+1} 位移到第 {i+1} 位之前。"
                elif partners:
                    tip += " 第 " + "、".join(str(j+1) for j in partners) + " 位已排在核心前。"
        if core == "BGS_071":
            early = [j for j in range(i) if keys[j] in ("BG29_611", "BG32_172")]
            if early:
                tip += f" 可试移到第 {early[0]+1} 位之前。"
        if core in ("BGS_018", "BG37_014") and "BGS_078" in keys:
            parrot = keys.index("BGS_078")
            first = next((j for j, k in enumerate(board)
                          if j != parrot and "DEATHRATTLE" in cards[k].get("mechanics", ())), None)
            if first is not None and first != i:
                tip += f" 鹦鹉按基础卡面会先触发第 {first+1} 位，可试把核心移到该亡语前。"
        checks.append(f"第 {i+1} 位 · {IDEAS[core].name}　{tip}")
    return tuple(checks)


def support(core, board, cards):
    def tagged(mechanic):
        return sum(mechanic in cards[k].get("mechanics", ()) for k in board)

    def tribe(race):
        return sum(bool({race, "ALL"}.intersection(cards[k].get("races", ()))) for k in board)

    def specific(*keys):
        return sum(normal(k) in keys for k in board)

    if core == "BG37_876":
        return min(tagged("DEATHRATTLE"), tribe("UNDEAD"))
    if core == "BG_LOE_077":
        return min(specific("BG22_403"), tagged("BATTLECRY"))
    if core in ("BG37_014", "BG37_883"):
        return tribe("ELEMENTAL")
    if core == "BG37_318":
        # A dual-type minion can only fill one role. Do not multiply an ALL unit.
        matches = {frozenset()}
        for key in board:
            kinds = set(cards[key].get("races", ())) - {"ALL"}
            matches |= {seen | {kind} for seen in matches for kind in kinds if kind not in seen}
        return max(0, max(map(len, matches))-2)
    if core == "BGS_018":
        return tribe("BEAST")
    if core in ("BG32_822", "BGS_041"):
        return tribe("DRAGON")
    if core == "BG26_523":
        # A possible sale must preserve both the damage source and its rewind.
        return min(specific("BG26_174", "BG32_873"), specific("BG32_892"))
    if core == "BGS_071":
        return specific("BG29_611", "BG32_172")
    if core == "BG33_825":
        return specific("BG33_821", "BG33_823", "BG33_822")
    if core == "BG28_707":
        return specific("BG28_595", "BG37_022")
    if core == "BG36_097":
        return specific("BG37_052", "BG28_582", "BG36_311")
    return tagged({"BG25_354": "DEATHRATTLE", "BG26_ICC_901": "END_OF_TURN_TRIGGER",
                   "BG22_403": "BATTLECRY", "BG33_884": "BACON_RALLY",
                   "BG37_019": "DIVINE_SHIELD"}[core])


@dataclass(frozen=True)
class Situation:
    health: int | None
    armor: int | None
    active: tuple
    offered: tuple
    # support[None] refers to the current board. Other keys omit a possible sale.
    support: dict
    positions: tuple
    reinforces: tuple
    subset: str = "both"

    @property
    def life(self):
        if self.health is not None and self.armor is not None:
            return self.health + self.armor
        return None

    def features(self, r, routes):
        life = self.life
        pressured = life is not None and life <= 15
        healthy = life is not None and life >= 26
        scene = [life is None, min(50, life or 0)/50, pressured, any(self.active),
                 any(self.offered), any(self.support[None])]
        objects = []
        for q in routes:
            i, j = q.sold, q.target
            key = self.offered[j] if j is not None else None
            count = self.support[i][j] if key else 0
            entry = bool(count and key not in self.active)
            objects.append([bool(key), min(count, 3)/3, entry, i is not None and bool(self.active[i]),
                            bool(key and count < self.support[None][j]), healthy and entry,
                            pressured and bool(key and not IDEAS[key].fast),
                            pressured and i is not None and j is not None and r["boardStrength"][i] > r["strength"][j]])
        # Drop interaction terms in both single-source controls.
        if self.subset == "life":
            return scene[:3], [[f[-1]] for f in objects]
        if self.subset == "core":
            return scene[3:], [f[:5] for f in objects]
        if self.subset != "both":
            raise ValueError("unknown feature set")
        return scene, objects

    def review(self, r, prices, buy_allowed):
        """Auditable hypotheses, independent of the learned probabilities and actual play."""
        ideas = []
        for j, core in enumerate(self.offered):
            if not core:
                continue
            idea = IDEAS[core]
            n, cost = self.support[None][j], prices.buy[j]
            payable = (buy_allowed and r["hand"] < 10 and r["gold"] is not None
                       and cost is not None and r["gold"] >= cost)
            # A full board requires a replacement. Never assume it is safe to sell.
            full = len(r["board"]) == 7
            eligible = [i for i in range(len(r["board"])) if not self.active[i]
                        and not r["golden"][i] and not r["protectedUnit"][i]
                        and self.support[i][j] >= n and r["boardStrength"][i] <= r["strength"][j]]
            replace = min(eligible, key=r["boardStrength"].__getitem__) if full and eligible else None
            ready = payable and n > 0 and (not full or replace is not None)

            def decide(life):
                if not payable:
                    return "待核费用或购买条件"
                if not n:
                    return "缺配合，先保留原阵"
                if full and replace is None:
                    return "满场，先核对换位损失"
                if life is None:
                    return "血甲未知，先不拆阵"
                if life <= 15:
                    return "只比较本轮即战力" if idea.fast else "暂缓慢成长"
                if core in self.active:
                    return "已有同核心，比较补强"
                if life < 26 and n < 2:
                    return "再找一份配合"
                return "沿原体系补强" if self.reinforces[j] else "买入试转"

            decision = decide(self.life)
            ideas.append(dict(name=idea.name, target=j, need=idea.need, supported=bool(n),
                              replace=replace if ready else None, order=idea.order, cost=cost,
                              decision=decision, trial=decision in ("买入试转", "沿原体系补强"),
                              high=decide(30), low=decide(10)))
        return dict(health=self.health, armor=self.armor, life=self.life, ideas=ideas, positions=self.positions)


def assess(build, context, r, cards):
    if build != BUILD:
        raise ValueError("no strategy map for this build")
    hp, armor = context.get("health"), context.get("armor")
    if any(v is not None and (type(v) is not int or v < 0) for v in (hp, armor)):
        raise ValueError("invalid hero vitals")

    def keys(zone):
        return tuple(normal(k) if normal(k) in IDEAS else None for k in zone)
    board = r["board"]
    active, offered = keys(board), keys(r["shop"])
    counts = {}
    for i in [None, *range(len(board))]:
        remaining = board if i is None else board[:i]+board[i+1:]
        counts[i] = tuple(support(core, remaining, cards) if core else 0 for core in offered)
    # A multiplier for an existing engine can be a reinforcement, not a change of build.
    engines = [k for k, key in zip(board, active) if key]
    reinforces = tuple(bool(core and (core in active or support(core, engines, cards)))
                       for core in offered)
    return Situation(hp, armor, active, offered, counts, positioning(board, cards), reinforces)
