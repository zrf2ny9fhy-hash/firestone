// Independent from private backups. A rotating installation secret authorizes replacement/deletion only.
const path = "/v1/stats";
const lifetime = 30 * 86400;
const card = /^[A-Za-z0-9_-]{1,72}$/;
const classes = new Set("mage priest druid demonhunter deathknight paladin shaman warlock warrior rogue hunter".split(" "));
function valid(key, values) {
  const parts = key.split("/");
  const [game, mode, hero, id, kind] = parts;
  if (parts.length !== 5 || !card.test(id) || !Array.isArray(values) ||
      !values.every(n => Number.isSafeInteger(n) && n >= 0 && n <= 100000)) return false;
  if (game === "bg") {
    if (!["solo","duo"].includes(mode) || hero !== "all") return false;
    if (kind === "place") return values.length === (mode === "solo" ? 8 : 4) && values.some(Boolean);
    if (kind !== "pick") return false;
  } else if (game === "arena") {
    if (!classes.has(hero) || !["Arena","Underground"].includes(mode)) return false;
    if (!["pick","hero","game","deck","draw","six"].includes(kind) || (kind === "six" && mode !== "Underground")) return false;
  } else if (game === "deck") {
    if (!classes.has(hero) || !["Standard","Wild","Twist"].includes(mode) ||
        !["keep","kept","swap","game"].includes(kind)) return false;
  } else return false;
  return values.length === 2 && values[1] > 0 && values[0] <= values[1];
}
const json = (body, status=200) => Response.json(body,{status,headers:{"Cache-Control":"no-store"}});
const totals = Array.from({length:8}, (_,i)=>"SUM(json_extract(e.value,'$["+i+"]')) AS v"+i).join(",");
async function read(db, now) {
  const {results} = await db.prepare(`
    SELECT e.key AS k, max(s.updated) AS stamp, ${totals}
    FROM snapshots s, json_each(s.counters) e WHERE s.updated > ?
    GROUP BY e.key HAVING count(*) >= 3 ORDER BY e.key LIMIT 30000
  `).bind(now-lifetime).all();
  const rows = {}, stamps = {};
  for (const r of results) {
    rows[r.k] = Array.from({length:8},(_,i)=>r["v"+i]).filter(n=>n!=null);
    stamps[r.k] = r.stamp;
  }
  return json({rows,stamps});
}
export default {
  async scheduled(_, env) {
    await env.DB.prepare("DELETE FROM snapshots WHERE updated <= ?").bind(Math.floor(Date.now()/1000)-lifetime).run();
  },
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname !== path || url.search) return json({},404);
    const now = Math.floor(Date.now()/1000);
    if (request.method === "GET") return read(env.DB,now);
    if (!["PUT","DELETE"].includes(request.method)) return json({},405);
    if (!(await env.WRITE_LIMIT.limit({key:request.headers.get("CF-Connecting-IP") || "unknown"})).success) return json({},429);
    const secret = request.headers.get("Authorization") || "";
    if (!/^Bearer [0-9a-f]{64}$/.test(secret)) return json({},401);
    const owner = Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(secret))))
      .map(x=>x.toString(16).padStart(2,"0")).join("");
    if (request.method === "DELETE") {
      await env.DB.prepare("DELETE FROM snapshots WHERE owner=?").bind(owner).run();
      return json({ok:true});
    }
    if (request.headers.get("Content-Type") !== "application/json") return json({},415);
    const length = Number(request.headers.get("Content-Length"));
    if (!length || length > 500000) return json({},413);
    let data;
    try { data = await request.json(); } catch { return json({},400); }
    if (!data || Array.isArray(data) || typeof data !== "object") return json({},400);
    const rows = Object.entries(data);
    if (!rows.length || rows.length > 8000 || !rows.every(([k,v])=>valid(k,v))) return json({},400);
    await env.DB.prepare("INSERT OR REPLACE INTO snapshots(owner,updated,counters) VALUES(?,?,?)")
      .bind(owner,now,JSON.stringify(data)).run();
    return json({ok:true});
  }
};
