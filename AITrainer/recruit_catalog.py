"""Pin card facts to a game build; never substitute latest or third-party stats."""
import hashlib
import json
from pathlib import Path
import sys

# The exact zhCN snapshot used for the first reproducible trial. Update only
# after checking source, schema, coverage and a patch-specific replay.
CATALOGS = {
    "37.2.258741": "7106ef0f0de5de78e10b0e8e0358efe6b1db780c90614ef933a2461aa47a7029",
}


def verify(batch, library):
    build = batch.get("build")
    if (batch.get("mode") != "GT_BATTLEGROUNDS" or build not in CATALOGS
            or library.get("build") != build or library.get("sha256") != CATALOGS[build]):
        raise ValueError("模式、客户端构建或卡表摘要不匹配")
    return {c["id"]: c for c in library["minions"]}


def prepare(folder, cache):
    batch = json.loads((folder/"batch.json").read_text())
    build = batch["build"]
    if build not in CATALOGS:
        raise ValueError("此版本尚未核验卡表，拒绝使用其他版本")
    number = build.split(".")[-1]
    url = f"https://api.hearthstonejson.com/v1/{number}/zhCN/cards.json"
    path = cache/f"{number}.json"
    if not path.exists():
        raise FileNotFoundError(f"需要精确版本卡表 {url} → {path}")
    raw = path.read_bytes()
    digest = hashlib.sha256(raw).hexdigest()
    if digest != CATALOGS[build]:
        raise ValueError("卡表校验失败，检查版本、下载完整性或上游更新")
    examples = batch["rows"] + batch.get("actions", {}).get("rows", [])
    used = {c for row in examples for c in row["shop"] + row["board"]}
    spells = {c for row in examples for c in row.get("spellCards", [])}
    catalog = json.loads(raw)
    spell_costs = {c["id"]: c.get("cost") for c in catalog if c["id"] in spells}
    cards = [{k: c[k] for k in ("id", "name", "mechanics", "races") if k in c}
             for c in catalog if c["id"] in used]
    lib = dict(build=build, source=url, sha256=digest, minions=cards, spell_costs=spell_costs)
    if used != set(verify(batch, lib)):
        raise ValueError("部分商店或场上卡牌在指定构建中找不到")
    with (folder/"library.json").open("x") as f:
        json.dump(lib, f, ensure_ascii=False)
    print("Card build", build, "matched", len(used))


if __name__ == "__main__":
    prepare(Path(sys.argv[1]), Path(sys.argv[2]))
