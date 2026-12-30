"""Small CPU-only logistic heads for observed, consecutive combat starts."""
from math import exp, log, log1p, sqrt
from statistics import fmean

from directions import IDEAS, normal, support

BASE = ("turn", "tier", "life", "slots", "log_stats")
FIELDS = BASE + ("shields", "cores", "supported", "added_core", "history",
                 "last_loss", "last_growth")
TASKS = ("life_drop", "double_stats")
MODELS = {"mean":0, "base":len(BASE), "full":len(FIELDS)}


def vector(current, previous, catalog):
    """Deliberately accepts only the friendly board now and one turn ago."""
    if previous is not None and previous.turn != current.turn-1:
        raise ValueError("nonconsecutive board history")
    cores = [(i, normal(k)) for i,k in enumerate(current.cards) if normal(k) in IDEAS]
    enabled = sum(support(core, current.cards[:i]+current.cards[i+1:], catalog) > 0
                  for i,core in cores)
    old = {normal(k) for k in previous.cards} if previous else set()
    return (current.turn, current.tier, current.life, len(current.cards), log1p(current.strength),
            current.shields, len(cores), enabled, len({k for _,k in cores}-old) if previous else 0,
            int(previous is not None), max(0, previous.life-current.life) if previous else 0,
            log1p(current.strength)-log1p(previous.strength) if previous else 0)


def window(game, turn, distance):
    if distance not in (1, 2):
        raise ValueError("unknown forecast horizon")
    seq = [game.turns.get(t) for t in range(turn, turn+distance+1)]
    if any(v is None or v.turn != turn+i for i,v in enumerate(seq)):
        return None
    return seq


def answer(game, turn, distance):
    seq = window(game, turn, distance)
    if not seq or not seq[0].strength:
        return None
    return (int(seq[-1].life < seq[0].life), int(seq[-1].strength >= 2*seq[0].strength))


def examples(game, distance, cards):
    samples = []
    for t, current in sorted(game.turns.items()):
        target = answer(game, t, distance)
        if target is not None:
            samples.append((vector(current, game.turns.get(t-1), cards), target))
    return samples


def sigmoid(value):
    return 1/(1+exp(-max(-40.,min(40.,value))))


def scale(x, mu, sd):
    return [max(-3.,min(3.,(v-m)/s)) for v,m,s in zip(x,mu,sd,strict=True)]


def fit(groups):
    """Equal total weight per game. Two intercept-only pseudo-observations."""
    if len(groups) < 2 or not all(groups):
        raise ValueError("need two earlier games with usable windows")
    n = sum(map(len,groups))
    samples = [(x,y, n/(len(groups)*len(g))) for g in groups for x,y in g]
    mu = [sum(x[j]*w for x,_,w in samples)/n for j in range(len(FIELDS))]
    sd = [sqrt(sum((x[j]-m)**2*w for x,_,w in samples)/n) or 1. for j,m in enumerate(mu)]
    data = [(scale(x,mu,sd),y,w) for x,y,w in samples]
    models = {}
    for name, width in MODELS.items():
        heads = []
        for task in range(len(TASKS)):
            rate = (1+sum(y[task]*w for _,y,w in data))/(n+2)
            bias, beta = log(rate/(1-rate)), [0.]*width
            for _ in range(80 if width else 0):
                db, dw = 2*sigmoid(bias)-1, [0.]*width
                for x,y,w in data:
                    error = w*(sigmoid(bias+sum(v*b for v,b in zip(x,beta)))-y[task])
                    db += error
                    for j in range(width):
                        dw[j] += error*x[j]
                bias -= .2*db/(n+2)
                beta = [b-.2*(g/(n+2)+.1*b) for b,g in zip(beta,dw)]
            heads.append(dict(bias=bias, beta=beta))
        models[name] = heads
    return dict(fields=list(FIELDS), tasks=list(TASKS), n=n, games=len(groups),
                mean=mu, sd=sd, models=models)


def forecast(model, current, previous, cards):
    if model["fields"] != list(FIELDS) or model["tasks"] != list(TASKS):
        raise ValueError("incompatible features")
    x = scale(vector(current,previous,cards), model["mean"], model["sd"])
    out = {}
    for name,width in MODELS.items():
        heads = model["models"][name]
        if len(heads) != len(TASKS):
            raise ValueError("incompatible heads")
        out[name] = [sigmoid(h["bias"]+sum(a*b for a,b in zip(x[:width],h["beta"],strict=True)))
                     for h in heads]
    return out


def score(rows):
    selected = [(p,y) for p,y in rows if y is not None]
    result = dict(eligible=len(selected), missing=len(rows)-len(selected))
    if selected:
        for j, task in enumerate(TASKS):
            result[task] = dict(positives=sum(y[j] for _,y in selected),
                                brier={k:fmean((p[k][j]-y[j])**2 for p,y in selected) for k in MODELS})
    return result


def evaluate(games, groups, cards, guard):
    """Fit each fold first, freeze every prediction, then read the future."""
    tests = [g for g in games if g.group in groups]
    if not tests or {g.group for g in tests} != set(groups):
        raise ValueError("missing or reconnected development game")
    reports, cases, last = [], [], {}
    pooled = {1:[], 2:[]}
    for fold,game in enumerate(tests,1):
        guard()
        past = [g for g in games if g.group < game.group and g.end is not None
                and g.start < g.end < game.start]
        if any(a.end >= b.start for a,b in zip(past,past[1:])):
            raise ValueError("overlapping training games")
        trained = {}
        for h in pooled:
            guard()
            samples = [examples(g,h,cards) for g in past]
            trained[h] = fit([s for s in samples if s])
        predictions = {}
        for t, current in sorted(game.turns.items()):
            if current.strength > 0:
                predictions[t] = {h:forecast(trained[h],current,game.turns.get(t-1),cards) for h in pooled}
        scores = {}
        for h in pooled:
            results = [(p[h],answer(game,t,h)) for t,p in predictions.items()]
            pooled[h].extend(results)
            scores[h] = dict(training=trained[h]["n"], games=trained[h]["games"], **score(results))
        reports.append(dict(fold=fold, horizons=scores))
        cases.extend((fold,game,t,p) for t,p in predictions.items())
        last = trained
    pressure = [(game,t,p) for _,game,t,p in cases if game.turns[t].life <= 15]
    low = {h:score([(p[h],answer(game,t,h)) for game,t,p in pressure]) for h in pooled}
    return dict(folds=reports, pooled={h:score(pooled[h]) for h in pooled}, lowLife=low), cases, last
