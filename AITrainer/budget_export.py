"""Package the policy separately from private evaluation prompts for the Swift lab."""
import json
from operations import evaluate


def export(folder, report, rows, cards, costs, baseline, model, samples, infer, features, labels):
    plans = evaluate(baseline, rows, cards)[2]
    data = [p for p in samples(rows, cards, costs, plans) if p.task in ("plan", "recheck", "roll")]
    if not data:
        return
    def dense(state, prefix):
        return dict(weight=state[prefix+"weight"].tolist(), bias=state[prefix+"bias"].tolist())
    layers = [[dense(w, "")] if model["kind"] == "linear" else [dense(w, "0."), dense(w, "2.")]
              for w in model["weights"]]
    policy = dict(version=1, build=report["build"], mode=report["mode"], catalog=report["catalog"],
                  features=features, labels=labels, networks=layers)
    prompts = []
    for p, z in zip(data, infer(model, data), strict=True):
        r = rows[p.index]
        def names(side):
            return [cards[c].get("name") or c for c in r[side]]
        prompts.append(dict(turn=r["turn"], index=p.index, task=p.task, gold=r.get("gold"),
                            board=names("board"), shop=names("shop"),
                            sold=plans[p.index]["sell_slot"] if p.task == "plan" else None,
                            actualSold=r["soldSlot"] if p.task == "plan" else None,
                            x=list(map(float, p.x)), mask=p.mask, answer=p.target,
                            probabilities=z.softmax(0).tolist()))
    # The manifest consumed by the lab is written last.
    for name, value in (("budget-policy", policy), ("budget-replay", prompts)):
        with (folder/(name+".json")).open("x") as f:
            json.dump(value, f, allow_nan=False, ensure_ascii=False)
