const headers = { "Content-Type":"application/json; charset=utf-8", "Cache-Control":"private, no-store" };
const send = (data, status=200) => new Response(JSON.stringify(data), {status,headers});
export const digest = async text => Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",
  new TextEncoder().encode(text))), n=>n.toString(16).padStart(2,"0")).join("");
const fields = "id,kind,played,label,detail,digest,updated";
const validID = /^[0-9a-f]{64}$/;
const kinds = ["bg","constructed","arena"];

export async function records(req, env) {
  if (!env.SYNC_TOKEN || req.headers.get("authorization") !== "Bearer "+env.SYNC_TOKEN)
    return send({error:"unauthorized"},401);
  return serveRecords(req, env, null);
}

// owner is supplied only by the authenticated Worker, never by request data.
// The legacy single-user Worker retains its original schema on its own DB.
export async function serveRecords(req, env, owner) {
  if (owner !== null && !owner) return send({error:"unauthorized"},401);
  const where = owner ? "owner=? AND " : "";
  const scope = owner ? [owner] : [];
  const url = new URL(req.url);
  const id = url.pathname.slice("/api/v1/records".length);
  if (id) {
    if (req.method !== "GET" || !/^\/[0-9a-f]{64}$/.test(id)) return send({error:"not_found"},404);
    const row = await env.DB.prepare("SELECT "+fields+",payload FROM sync_records WHERE "+where+"id=?")
      .bind(...scope,id.slice(1)).first();
    return row ? send(row) : send({error:"not_found"},404);
  }
  if (req.method === "GET") {
    const cursor = url.searchParams.get("after") || "";
    if (cursor && !validID.test(cursor)) return send({error:"invalid_cursor"},400);
    const rows = (await env.DB.prepare("SELECT "+fields+" FROM sync_records WHERE "+where+"id>? ORDER BY id LIMIT 201")
      .bind(...scope,cursor).all()).results;
    return send({items:rows.slice(0,200),next:rows.length>200 ? rows[199].id : null});
  }
  if (req.method !== "POST") return send({error:"method_not_allowed"},405);
  if (Number(req.headers.get("Content-Length")) > 4_000_000) return send({error:"size"},413);
  let items;
  try { items = await req.json(); } catch { return send({error:"json"},400); }
  if (!Array.isArray(items) || !items.length || items.length>20) return send({error:"batch"},400);
  const statements = [];
  const keys = new Set();
  for (const item of items) {
    if (!item || typeof item.id!=="string" || !validID.test(item.id) || !kinds.includes(item.kind)
      || !Number.isSafeInteger(item.played) || item.played<0 || item.played>4102444800
      || typeof item.label!=="string" || item.label.length>512 || typeof item.detail!=="string" || item.detail.length>512
      || typeof item.payload!=="string" || new TextEncoder().encode(item.payload).length>1_800_000)
      return send({error:"invalid_record"},400);
    if (keys.has(item.id)) return send({error:"duplicate"},400);
    keys.add(item.id);
    let data;
    try { data = JSON.parse(item.payload); } catch { return send({error:"invalid_payload"},400); }
    if (!data || typeof data.id!=="string" || !data.id ||
      await digest(item.kind+":"+data.id)!==item.id || await digest(item.payload)!==item.digest)
      return send({error:"mismatch"},400);
    const base = item.base || "";
    if (base && !validID.test(base)) return send({error:"invalid_base"},400);
    const partition = owner ? "owner," : "";
    statements.push(env.DB.prepare(
      "INSERT INTO sync_records("+partition+"id,kind,played,label,detail,digest,updated,payload) VALUES("+(owner ? "?," : "")+"?,?,?,?,?,?,unixepoch(),?) "+
      "ON CONFLICT("+partition+"id) DO UPDATE SET played=excluded.played,label=excluded.label,detail=excluded.detail,"+
      "digest=excluded.digest,updated=excluded.updated,payload=excluded.payload "+
      "WHERE sync_records.digest=? AND sync_records.digest<>excluded.digest"
    ).bind(...scope,item.id,item.kind,item.played,item.label,item.detail,item.digest,item.payload,base));
  }
  const changes = await env.DB.batch(statements);
  return send({changed:changes.filter(r=>r.meta.changes>0).length});
}
