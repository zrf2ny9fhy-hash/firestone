import { records } from "./records.js";
const JSON_HEADERS = { "cache-control": "private, no-store", "content-type": "application/json; charset=utf-8" };

function cors() {
  return {
    "access-control-allow-origin": "*",
    "access-control-allow-methods": "GET,POST,PUT,DELETE,OPTIONS",
    "access-control-allow-headers": "authorization,content-type",
    "access-control-max-age": "86400"
  };
}
function json(value, status = 200) {
  return new Response(JSON.stringify(value, null, 2), { status, headers: { ...JSON_HEADERS, ...cors() } });
}
function authed(req, env) {
  const h = req.headers.get("authorization") || "";
  return !!env.API_TOKEN && h === "Bearer " + env.API_TOKEN;
}
function unauthorized() { return json({ error: "unauthorized" }, 401); }
function now() { return Math.floor(Date.now() / 1000); }

async function listEntries(url, env) {
  const limit = Math.min(Math.max(parseInt(url.searchParams.get("limit") || "50", 10) || 50, 1), 500);
  const offset = Math.max(parseInt(url.searchParams.get("offset") || "0", 10) || 0, 0);
  const r = await env.DB.prepare(
    "SELECT id,title,tags,created_at,updated_at FROM entries ORDER BY updated_at DESC LIMIT ?1 OFFSET ?2"
  ).bind(limit, offset).all();
  return json({ items: r.results || [], limit, offset });
}

async function getEntry(id, env) {
  const r = await env.DB.prepare("SELECT * FROM entries WHERE id = ?1").bind(id).first();
  if (!r) return json({ error: "not_found" }, 404);
  let data = r.data;
  try { data = JSON.parse(r.data); } catch {}
  return json({ ...r, data });
}

async function saveEntry(req, env) {
  let v;
  try { v = await req.json(); } catch { return json({ error: "invalid_json" }, 400); }
  if (!v || typeof v !== "object") return json({ error: "invalid_body" }, 400);
  const id = (typeof v.id === "string" && v.id) ? v.id : crypto.randomUUID();
  const title = typeof v.title === "string" ? v.title : "";
  const tags = Array.isArray(v.tags) ? v.tags.join(",") : (typeof v.tags === "string" ? v.tags : "");
  const data = typeof v.data === "string" ? v.data : JSON.stringify(v.data ?? null);
  if (data.length > 1024 * 1024) return json({ error: "entry_too_large", max_bytes: 1048576 }, 413);
  const ts = now();
  const old = await env.DB.prepare("SELECT created_at FROM entries WHERE id = ?1").bind(id).first();
  const created = old?.created_at ?? ts;
  await env.DB.prepare(
    "INSERT INTO entries (id,title,tags,data,created_at,updated_at) VALUES (?1,?2,?3,?4,?5,?6) " +
    "ON CONFLICT(id) DO UPDATE SET title=excluded.title,tags=excluded.tags,data=excluded.data,updated_at=excluded.updated_at"
  ).bind(id, title, tags, data, created, ts).run();
  return json({ ok: true, id, updated_at: ts }, old ? 200 : 201);
}

async function fileKey(url) {
  const prefix = "/api/files/";
  if (!url.pathname.startsWith(prefix)) return "";
  try { return decodeURIComponent(url.pathname.slice(prefix.length)); } catch { return ""; }
}

async function getFile(key, env) {
  if (!key) return json({ error: "missing_key" }, 400);
  if (env.FILES) {
    const o = await env.FILES.get(key);
    if (!o) return json({ error: "not_found" }, 404);
    return new Response(o.body, { headers: { "content-type": o.httpMetadata?.contentType || "application/octet-stream", "cache-control": "private, no-store", ...cors() } });
  }
  const r = await env.DB.prepare("SELECT content_type,body FROM files WHERE key = ?1").bind(key).first();
  if (!r) return json({ error: "not_found" }, 404);
  const body = r.body;
  const bytes = body instanceof ArrayBuffer ? new Uint8Array(body)
    : Array.isArray(body) ? new Uint8Array(body)
    : (body?.buffer ?? body);
  return new Response(bytes, { headers: { "content-type": r.content_type || "application/octet-stream", "cache-control": "private, no-store", ...cors() } });
}

async function putFile(req, key, env) {
  if (!key) return json({ error: "missing_key" }, 400);
  const buf = await req.arrayBuffer();
  if (buf.byteLength > (env.FILES ? 100 * 1024 * 1024 : 900 * 1024)) {
    return json({ error: "file_too_large", limit: env.FILES ? "100MB" : "900KB", note: "R2 未启用时为 D1 900KB 限制" }, 413);
  }
  const ct = req.headers.get("content-type") || "application/octet-stream";
  if (env.FILES) {
    await env.FILES.put(key, buf, { httpMetadata: { contentType: ct } });
  } else {
    const ts = now();
    await env.DB.prepare(
      "INSERT INTO files (key,content_type,body,size,created_at,updated_at) VALUES (?1,?2,?3,?4,?5,?6) " +
      "ON CONFLICT(key) DO UPDATE SET content_type=excluded.content_type,body=excluded.body,size=excluded.size,updated_at=excluded.updated_at"
    ).bind(key, ct, buf, buf.byteLength, ts, ts).run();
  }
  return json({ ok: true, key, size: buf.byteLength });
}

async function listFiles(env) {
  if (env.FILES) {
    const r = await env.FILES.list({ limit: 200 });
    return json({ items: (r.objects || []).map(o => ({ key: o.key, size: o.size, uploaded: o.uploaded })) });
  }
  const r = await env.DB.prepare("SELECT key,content_type,size,updated_at FROM files ORDER BY updated_at DESC LIMIT 200").all();
  return json({ items: r.results || [] });
}

export default {
  async fetch(req, env) {
    if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: cors() });
    const url = new URL(req.url);
    const p = url.pathname;
    try {
      if (p === "/" || p === "/health") return json({ ok: true, service: "firestone-data", endpoints: ["/api/entries", "/api/files/{key}"] });
      if (p === "/api/v1/records" || p.startsWith("/api/v1/records/")) return await records(req,env);
      if (!authed(req, env)) return unauthorized();
      if (p === "/api/entries" && req.method === "GET") return await listEntries(url, env);
      if (p === "/api/entries" && req.method === "POST") return authed(req, env) ? await saveEntry(req, env) : unauthorized();
      if (p.startsWith("/api/entries/")) {
        const id = decodeURIComponent(p.slice("/api/entries/".length));
        if (req.method === "GET") return await getEntry(id, env);
        if (req.method === "DELETE") {
          if (!authed(req, env)) return unauthorized();
          await env.DB.prepare("DELETE FROM entries WHERE id = ?1").bind(id).run();
          return json({ ok: true });
        }
      }
      if (p === "/api/files" && req.method === "GET") return await listFiles(env);
      if (p.startsWith("/api/files/")) {
        const key = await fileKey(url);
        if (req.method === "GET" || req.method === "HEAD") return await getFile(key, env);
        if (req.method === "PUT") return authed(req, env) ? await putFile(req, key, env) : unauthorized();
        if (req.method === "DELETE") {
          if (!authed(req, env)) return unauthorized();
          if (env.FILES) await env.FILES.delete(key);
          else await env.DB.prepare("DELETE FROM files WHERE key = ?1").bind(key).run();
          return json({ ok: true });
        }
      }
      return json({ error: "not_found" }, 404);
    } catch (e) {
      return json({ error: "internal_error" }, 500);
    }
  }
};
