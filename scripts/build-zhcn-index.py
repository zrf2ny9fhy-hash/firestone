"""Build the offline index from Firestone cards_zhCN.gz.json and HearthstoneJSON zhCN/cards.json."""
import gzip
import json
import sys
from pathlib import Path


def read(path):
    data = Path(path).read_bytes()
    return json.loads(gzip.decompress(data) if data.startswith(b'\x1f\x8b') else data)


primary = read(sys.argv[1])
fallback = {c["id"]: c for c in read(sys.argv[2])}
dbfs = {row["dbfId"] for row in primary}
assert len(dbfs) == len(primary) == len({row["id"] for row in primary})
assert len(dbfs) > 30000 and sum(bool(c.get("relatedCardDbfIds")) for c in primary) > 2000
rows = []
for row in primary:
    alt = fallback.get(row["id"], {})
    assert all(x in dbfs for x in row.get("relatedCardDbfIds", []))
    card = {"id": row["id"], "dbfId": row["dbfId"], "name": row["name"] or alt.get("name", "")}
    for key in ("cost", "text", "type", "rarity", "relatedCardDbfIds"):
        value = row.get(key, alt.get(key))
        if value is not None:
            card[key] = value.upper() if key in ("type", "rarity") else value
    if card.get("type") == "HERO":
        hp = row.get("health") or alt.get("health")
        if hp and hp > 0:
            card["health"] = hp
    rows.append(json.dumps(card, ensure_ascii=False, separators=(",", ":")))
target = Path(__file__).resolve().parents[1] / "Sources/FirestoneUIPrototype/Resources/OfficialAllCardsZhCN.json"
target.write_text("[\n" + ",\n".join(rows) + "\n]\n", encoding="utf-8")

# The full zhCN reference tags both versions as buddies. Only list the base card.
# HearthstoneJSON additionally exposes explicit trinket-to-tribe associations.
relations = {
    "buddies": sorted(row["id"] for row in primary
                      if "BACON_BUDDY" in row.get("mechanics", []) and row.get("battlegroundsPremiumDbfId") in dbfs),
    "tribes": {key: row["battlegroundsAssociatedRaces"] for key, row in fallback.items()
               if row.get("type") == "BATTLEGROUND_TRINKET" and row.get("battlegroundsAssociatedRaces")},
    "duos": sorted(key for key, row in fallback.items() if row.get("isBattlegroundsDuosExclusive")),
}
assert relations["buddies"] and relations["tribes"]
target.with_name("TavernRelations.json").write_text(json.dumps(relations, sort_keys=True, indent=2) + "\n", encoding="utf-8")
