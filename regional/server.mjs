// Node 24, one process, local disk. Put an HTTPS reverse proxy in front.
import { createServer } from "node:http";
import { DatabaseSync } from "node:sqlite";
import { createHash } from "node:crypto";
import { mkdirSync, readFileSync, openSync, closeSync, writeSync, fstatSync, fsyncSync, rmSync } from "node:fs";
import { join,resolve } from "node:path";
import { pathToFileURL } from "node:url";
import accounts from "../cloudflare/accounts/worker.js";
import community from "../cloudflare/community/worker.js";

function database(root,name) {
  const sql = new DatabaseSync(join(root,name+".sqlite"));
  sql.exec("PRAGMA journal_mode=WAL; PRAGMA foreign_keys=ON;");
  sql.exec(readFileSync(new URL("../cloudflare/"+name+"/schema.sql",import.meta.url),"utf8"));
  function prepare(query) {
    const statement = sql.prepare(query);
    const bind = (...args)=>({
      first:()=>statement.get(...args),
      all:()=>({results:statement.all(...args)}),
      run:()=>({meta:statement.run(...args)})
    });
    return {bind,run:()=>bind().run()};
  }
  function batch(commands) {
    sql.exec("BEGIN IMMEDIATE");
    try {
      const results = commands.map(c=>c.run());
      sql.exec("COMMIT");
      return results;
    } catch(error) { sql.exec("ROLLBACK"); throw error; }
  }
  return {sql,prepare,batch};
}
function limiter(max) {
  const buckets=new Map();
  let tick=0;
  return { limit({key}) {
    const now=Math.floor(Date.now()/60000);
    if(now!==tick) { buckets.clear(); tick=now; }
    const count=(buckets.get(key)||0)+1;
    buckets.set(key,count);
    return {success:count<=max};
  }};
}
function ownerID(sql,req) {
  const token=/^Bearer ([A-Za-z0-9_-]{43})$/.exec(req.headers.get("authorization")||"")?.[1];
  if(!token) return null;
  return sql.prepare("SELECT owner FROM sessions WHERE digest=? AND expires>unixepoch()")
    .get(createHash("sha256").update(token).digest("hex"))?.owner;
}
const reply=(offset,status=200)=>Response.json({offset},{status,headers:{"Cache-Control":"no-store"}});
function movie(sql,root,req,url,data,owner) {
  if(!owner) return reply(0,401);
  const id=url.pathname.slice("/api/v1/videos/".length);
  if(id==="training" && req.method==="DELETE") {
    sql.prepare("UPDATE movies SET training=0 WHERE owner=?").run(owner);
    return reply(0);
  }
  const total=Number(url.searchParams.get("size"));
  if(!/^[0-9a-f]{64}$/.test(id)||!Number.isSafeInteger(total)||total<12||total>2000000000) return reply(0,400);
  const item=sql.prepare("SELECT * FROM movies WHERE owner=? AND id=?").get(owner,id);
  if(item && item.size!==total) return reply(0,409);
  const offset=item?.bytes||0;
  if(req.method==="GET") return reply(offset);
  if(req.method!=="PUT" || !data?.length || data.length>4194304 || offset+data.length>total ||
     url.searchParams.get("offset")!==String(offset)) return reply(offset,409);
  if(offset===0 && data.toString("ascii",4,8)!=="ftyp") return reply(0,400);
  if(!item) {
    const quota=sql.prepare("SELECT coalesce(sum(size),0) total FROM movies WHERE owner=?").get(owner);
    if(quota.total+total>5000000000) return reply(0,413);
    sql.prepare("INSERT INTO movies VALUES (?,?,?,0,?,unixepoch())").run(owner,id,total,url.searchParams.get("ai")==="1"?1:0);
  }
  const folder=join(root,"videos",owner);
  mkdirSync(folder,{recursive:true,mode:0o700});
  const handle=openSync(join(folder,id+".mp4"),offset ? "r+" : "w",0o600);
  try {
    if(fstatSync(handle).size<offset || writeSync(handle,data,0,data.length,offset)!==data.length) return reply(offset,503);
    fsyncSync(handle);
  } finally { closeSync(handle); }
  sql.prepare("UPDATE movies SET bytes=?, updated=unixepoch() WHERE owner=? AND id=?").run(offset+data.length,owner,id);
  return reply(offset+data.length);
}

export function regional(root) {
  mkdirSync(root,{recursive:true,mode:0o700});
  const acc={DB:database(root,"accounts"),ACCOUNT_LIMIT:limiter(10),SYNC_LIMIT:limiter(120)};
  const stats={DB:database(root,"community"),WRITE_LIMIT:limiter(10)};
  const sql=acc.DB.sql;
  sql.exec("CREATE TABLE IF NOT EXISTS movies(owner TEXT REFERENCES accounts(id) ON DELETE CASCADE,id TEXT,size INTEGER,bytes INTEGER,training INTEGER,updated INTEGER,PRIMARY KEY(owner,id))");
  const cleanup=setInterval(async()=>{
    try { await community.scheduled(null,stats); await accounts.scheduled(null,acc); }
    catch { console.error("Database cleanup failed"); }
  },3600000);
  cleanup.unref();
  const server=createServer(async(incoming,out)=>{
    try {
      const url=new URL(incoming.url,"http://localhost");
      const videos=url.pathname.startsWith("/api/v1/videos/");
      const length=Number(incoming.headers["content-length"]||0);
      if(length>4194304) { out.writeHead(413).end();return; }
      const parts=[];
      let size=0;
      for await(const part of incoming) {
        size+=part.length;
        if(size>4194304) { out.writeHead(413).end();return; }
        parts.push(part);
      }
      const data=parts.length ? Buffer.concat(parts):undefined;
      const headers=new Headers({"cf-connecting-ip":incoming.headers["x-real-ip"]||incoming.socket.remoteAddress,
        "content-length":String(size),"content-type":incoming.headers["content-type"]||"",
        authorization:incoming.headers.authorization||""});
      const req=new Request(url,{method:incoming.method,headers,body:data});
      let result;
      if(url.pathname.startsWith("/v1/")) result=await community.fetch(req,stats);
      else {
        const account=ownerID(sql,req);
        if(videos) result=movie(sql,root,req,url,data,account);
        else {
          result=await accounts.fetch(req,acc);
          if(account && url.pathname==="/api/v1/account/delete" && result.ok)
            rmSync(join(root,"videos",account),{recursive:true,force:true});
        }
      }
      out.writeHead(result.status,Object.fromEntries(result.headers));
      out.end(Buffer.from(await result.arrayBuffer()));
    } catch { out.writeHead(500).end(); }
  });
  server.on("close",()=>{ clearInterval(cleanup);sql.close();stats.DB.sql.close(); });
  return server;
}
if(process.argv[1] && import.meta.url===pathToFileURL(process.argv[1]).href) {
  if(!process.env.FIRESTONE_DATA) throw Error("Set FIRESTONE_DATA to a private directory outside the repository");
  process.umask(0o077);
  regional(resolve(process.env.FIRESTONE_DATA)).listen(8787,"127.0.0.1");
}
