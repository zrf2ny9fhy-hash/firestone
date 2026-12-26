import { digest, serveRecords } from "../src/records.js";

const json = (value, status=200) => Response.json(value, {
  status, headers:{"Cache-Control":"private, no-store","X-Content-Type-Options":"nosniff"}
});
const denied = () => json({error:"unauthorized"},401);
const random = () => btoa(String.fromCharCode(...crypto.getRandomValues(new Uint8Array(32))))
  .replaceAll("+","-").replaceAll("/","_").replaceAll("=","");
const accountBase = "/api/v1/account/";
const recordsBase = "/api/v1/records";
const sessionTTL = 90*86400;
const loginPattern = /^FS1-[A-Za-z0-9_-]{43}$/;

async function handle(req, env) {
  const path = new URL(req.url).pathname;
  const records = path === recordsBase || path.startsWith(recordsBase+"/");
  if (!records && !path.startsWith(accountBase)) return json({error:"not_found"},404);
  const action = path.slice(accountBase.length);
  const auth = !records && ["register","login"].includes(action);
  const ip = req.headers.get("CF-Connecting-IP") || "local";
  const limiter = auth ? env.ACCOUNT_LIMIT : env.SYNC_LIMIT;
  if (!(await limiter.limit({key:ip})).success) return json({error:"slow_down"},429);
  let body = {};
  if (req.method === "POST") {
    const size = Number(req.headers.get("Content-Length"));
    if (!size || size > (records ? 4000000 : 1024)) return json({error:"size"},413);
    if (!records) {
      try { body = await req.json(); } catch { return json({error:"invalid"},400); }
      if (!body || typeof body !== "object") return json({error:"invalid"},400);
    }
  } else if (req.method !== "GET" || (!records && action !== "profile")) {
    return json({error:"method"},405);
  }
  const db = env.DB;
  if (auth) {
    const registering = action === "register";
    let account, code;
    const statements = [];
    if (registering) {
      const nickname = typeof body.nickname === "string" ? body.nickname.trim().normalize("NFC") : "";
      if (!nickname || [...nickname].length>24 || /[\p{Cc}\p{Cf}]/u.test(nickname)) return json({error:"nickname"},400);
      account = {id:crypto.randomUUID(),nickname};
      code = "FS1-"+random();
      statements.push(db.prepare("INSERT INTO accounts(id,nickname,login_hash) VALUES(?,?,?)")
        .bind(account.id,nickname,await digest(code)));
    } else {
      if (typeof body.code !== "string" || !loginPattern.test(body.code)) return denied();
      account = await db.prepare("SELECT id,nickname FROM accounts WHERE login_hash=?")
        .bind(await digest(body.code)).first();
      if (!account) return denied();
    }
    const token = random();
    const expires = Math.floor(Date.now()/1000)+sessionTTL;
    statements.push(db.prepare("INSERT INTO sessions(digest,owner,expires) SELECT ?,id,? FROM accounts WHERE id=? AND login_hash=?")
      .bind(await digest(token),expires,account.id,await digest(registering ? code : body.code)));
    const created = await db.batch(statements);
    if (!created.at(-1).meta.changes) return denied();
    return json({...account,token,expires,code});
  }
  const token = /^Bearer ([A-Za-z0-9_-]{43})$/.exec(req.headers.get("authorization") || "")?.[1];
  if (!token) return denied();
  const key = await digest(token);
  const account = await db.prepare("SELECT a.id,a.nickname FROM sessions s JOIN accounts a ON a.id=s.owner WHERE s.digest=? AND s.expires>unixepoch()").bind(key).first();
  if (!account) return denied();
  if (records) return serveRecords(req,env,account.id);
  if (action === "profile") return json(account);
  if (action === "logout") {
    await db.prepare("DELETE FROM sessions WHERE digest=?").bind(key).run();
    return json({ok:true});
  }
  if (action === "delete" || action === "rotate") {
    if (typeof body.code !== "string" || !loginPattern.test(body.code)) return denied();
    const old = await digest(body.code);
    if (action === "delete") {
      const r = await db.prepare("DELETE FROM accounts WHERE id=? AND login_hash=?").bind(account.id,old).run();
      return r.meta.changes ? json({ok:true}) : denied();
    }
    // A retry after a dropped response must reuse the same proposed credential.
    const code = body.replacement;
    if (typeof code !== "string" || !loginPattern.test(code) || code === body.code) return denied();
    const updated = await digest(code);
    const result = await db.batch([
      db.prepare("UPDATE accounts SET login_hash=? WHERE id=? AND login_hash IN (?,?)").bind(updated,account.id,old,updated),
      db.prepare("DELETE FROM sessions WHERE owner=? AND digest<>? AND EXISTS(SELECT 1 FROM accounts WHERE id=? AND login_hash=?)").bind(account.id,key,account.id,updated)
    ]);
    return result[0].meta.changes ? json({code}) : denied();
  }
  return json({error:"not_found"},404);
}

export default {
  async fetch(req,env) {
    try { return await handle(req,env); }
    catch { return json({error:"unavailable"},503); }
  },
  async scheduled(_event,env) {
    await env.DB.prepare("DELETE FROM sessions WHERE expires<=unixepoch()").run();
  }
};
