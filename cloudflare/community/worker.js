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
function validAnalytics(key, values) {
  const parts = key.split("/");
  if (parts.length !== 6 || !Array.isArray(values) || values.length !== 2 ||
      !values.every(n => Number.isSafeInteger(n) && n>=0 && n<=100000) ||
      !values[1] || values[0]>values[1]) return false;
  const [mode,build,rank,hero,metric,id] = parts;
  if (!/^(unknown|[0-9][0-9.]{0,23})$/.test(build) || !card.test(id)) return false;
  if (metric==="game" && id!=="all") return false;
  if (["solo","duo"].includes(mode)) {
    if (hero!=="all" || !/^(unknown|mmr([0-9]|1[0-9]|20))$/.test(rank)) return false;
    if (metric==="tavern") return /^[0-9]{1,2}_[1-7]$/.test(id);
    if (metric==="round") return /^[0-9]{1,2}$/.test(id);
    return ["game","hero","heroPick","firstPlace","seen","final"].includes(metric);
  }
  const arena = ["Arena","Underground"].includes(mode);
  if (!arena && !["Standard","Wild","Twist","Brawl"].includes(mode)) return false;
  if (hero!=="unknown" && !classes.has(hero)) return false;
  if (rank!=="unknown" && (arena || !["bronze","silver","gold","platinum","diamond","legend","unranked"].includes(rank))) return false;
  if (metric==="versus") return classes.has(id) || id==="unknown";
  if (metric==="order") return ["first","second"].includes(id);
  if (metric==="minutes" || (metric==="turns" && !arena)) return /^[0-9]{1,3}$/.test(id);
  if (metric==="list") return /^[0-9a-f]{64}$/.test(id);
  return ["game","included","drawn"].includes(metric) || (arena ? metric==="pick" :
    ["keep","kept","swapped","played"].includes(metric));
}
const hashID = /^[a-f0-9]{64}$/;
const range = (n,max,min=0) => Number.isSafeInteger(n) && n>=min && n<=max;
const isCard = id => typeof id==="string" && card.test(id);
const keysOnly = (obj,fields) => obj && typeof obj==="object" && !Array.isArray(obj) &&
  Object.keys(obj).every(k=>fields.includes(k));
function validSample(id,row) {
  if (!hashID.test(id) || !keysOnly(row,["schema","mode","build","rank","hero","outcome","opponent","first","turns","seconds","placement","deck","run","events"]) ||
      row.schema!==1 || ![row.mode,row.build,row.rank,row.hero].every(v=>typeof v==="string" && !v.includes("/"))) return false;
  const bg = ["solo","duo"].includes(row.mode);
  const arena = ["Arena","Underground"].includes(row.mode);
  if (!validAnalytics([row.mode,row.build,row.rank,bg?"all":row.hero,"game","all"].join("/"),[0,1])) return false;
  if (bg) {
    if (!isCard(row.hero) || row.outcome!=="placed" || !range(row.placement,row.mode==="solo"?8:4,1)) return false;
  } else if (!["win","loss"].includes(row.outcome) || row.placement!==undefined) return false;
  if (row.opponent!==undefined && row.opponent!=="unknown" && !classes.has(row.opponent)) return false;
  if (row.first!==undefined && typeof row.first!=="boolean") return false;
  if (row.run!==undefined && (!arena || typeof row.run!=="string" || !hashID.test(row.run))) return false;
  if (row.turns!==undefined && !range(row.turns,1000)) return false;
  if (row.seconds!==undefined && !range(row.seconds,86400)) return false;
  if (row.deck!==undefined && (!Array.isArray(row.deck) || ![30,40].includes(row.deck.length) || !row.deck.every(isCard))) return false;
  const kinds = bg?["selectHero","board"]:arena?["draft","draw"]:["opening","keep","swap","play","draw"];
  return Array.isArray(row.events) && row.events.length<=1000 && row.events.every(e=>{
    if (!keysOnly(e,["turn","kind","cards","choice","tier","stats"]) || !kinds.includes(e.kind) ||
        !Array.isArray(e.cards) || e.cards.length>40 || !e.cards.every(isCard) ||
        (e.turn!==undefined && !range(e.turn,1000))) return false;
    if (e.kind==="selectHero" || e.kind==="draft") {
      if (!e.cards.includes(e.choice) || (e.kind==="draft" && e.cards.length!==3)) return false;
    } else if (e.choice!==undefined) return false;
    if (e.kind!=="board") return e.stats===undefined && e.tier===undefined;
    return (e.tier===undefined || range(e.tier,10)) && Array.isArray(e.stats) && e.stats.length===e.cards.length &&
      e.stats.every(v=>Array.isArray(v) && v.length===3 && range(v[0],2147483647,-2147483648) &&
        range(v[1],2147483647,-2147483648) && range(v[2],1));
  });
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
    await env.DB.prepare("DELETE FROM training WHERE updated <= ?").bind(Math.floor(Date.now()/1000)-lifetime).run();
    await env.DB.prepare("DELETE FROM analytics WHERE updated <= ?").bind(Math.floor(Date.now()/1000)-lifetime).run();
    await env.DB.prepare("DELETE FROM snapshots WHERE updated <= ?").bind(Math.floor(Date.now()/1000)-lifetime).run();
  },
  async fetch(request, env) {
    const url = new URL(request.url);
    const training = url.pathname==="/v1/training";
    const advanced = training || url.pathname==="/v1/analytics";
    const table = training ? "training" : advanced ? "analytics" : "snapshots";
    if ((!advanced && url.pathname !== path) || url.search) return json({},404);
    const now = Math.floor(Date.now()/1000);
    if (!advanced && request.method === "GET") return read(env.DB,now);
    if (!["PUT","DELETE"].includes(request.method)) return json({},405);
    if (!(await env.WRITE_LIMIT.limit({key:request.headers.get("CF-Connecting-IP") || "unknown"})).success) return json({},429);
    const secret = request.headers.get("Authorization") || "";
    if (!/^Bearer [0-9a-f]{64}$/.test(secret)) return json({},401);
    const owner = Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(secret))))
      .map(x=>x.toString(16).padStart(2,"0")).join("");
    if (request.method === "DELETE") {
      await env.DB.prepare("DELETE FROM "+table+" WHERE owner=?").bind(owner).run();
      return json({ok:true});
    }
    if (request.headers.get("Content-Type") !== "application/json") return json({},415);
    const length = Number(request.headers.get("Content-Length"));
    if (!length || length > (advanced ? 1500000 : 500000)) return json({},413);
    let data;
    try { data = await request.json(); } catch { return json({},400); }
    if (!data || Array.isArray(data) || typeof data !== "object") return json({},400);
    const rows = Object.entries(data);
    if (!rows.length || rows.length > (training ? 400 : advanced ? 20000 : 8000) || !rows.every(([k,v])=>training ? validSample(k,v) : advanced ? validAnalytics(k,v) : valid(k,v))) return json({},400);
    await env.DB.prepare("INSERT OR REPLACE INTO "+table+"(owner,updated,counters) VALUES(?,?,?)")
      .bind(owner,now,JSON.stringify(data)).run();
    return json({ok:true});
  }
};
