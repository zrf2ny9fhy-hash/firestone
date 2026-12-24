import assert from "node:assert/strict";
import { DatabaseSync } from "node:sqlite";
import { readFileSync } from "node:fs";
import { createHash } from "node:crypto";
import worker from "../src/index.js";
const sqlite = new DatabaseSync(":memory:");
sqlite.exec(readFileSync(new URL("../migrations/0002_records.sql",import.meta.url),"utf8"));
const db = {
  prepare(sql) {
    const stmt = sqlite.prepare(sql);
    return {bind(...args) {return {
      first:()=>stmt.get(...args), all:()=>({results:stmt.all(...args)}),
      run:()=>({meta:stmt.run(...args)})
    }}};
  },
  batch(stmts){return stmts.map(s=>s.run())}
};
const env = {DB:db,SYNC_TOKEN:"local-sync",API_TOKEN:"local-admin"};
const base = "/api/v1/records";
const api = (path=base,items=null,token=env.SYNC_TOKEN) => worker.fetch(new Request("https://example.org"+path,{
  headers:{authorization:"Bearer "+token}, method:items ? "POST":"GET",body:items ? JSON.stringify(items):undefined
}),env);
const hash = s=>createHash("sha256").update(s).digest("hex");
const row = (id,score=1) => {
  const payload=JSON.stringify({id:String(id),score});
  return {id:hash("bg:"+id),played:1700000000,label:"Test",detail:"Test",kind:"bg",payload,digest:hash(payload)};
};
for(const path of ["/api/entries","/api/files","/api/files/backups/test",base]) {
  assert.equal((await api(path,null,"")).status,401);
}
assert.equal((await api("/api/files")).status,401);
assert.equal((await api(base,null,env.API_TOKEN)).status,401);
assert.equal((await api(base,[row(1),{...row(2),digest:"bad"}])).status,400);
assert.equal((await (await api()).json()).items.length,0);
const send = async items => (await (await api(base,items)).json()).changed;
const a = row(1);
assert.equal(await send([a]),1);
assert.equal(await send([a]),0);
assert.equal(await send([row(1,2)]),0);
assert.equal(await send([{...row(1,2),base:a.digest}]),1);
assert.equal(await send([{...row(1,3),base:a.digest}]),0);
const detail = await api(base+"/"+a.id);
assert.equal(detail.headers.get("cache-control"),"private, no-store");
assert.equal((await detail.json()).digest,row(1,2).digest);
for(let i=0;i<10;i++)assert.equal(await send(Array.from({length:20},(_,j)=>row(i*20+j+2))),20);
const page = await (await api()).json();
assert.equal(page.items.length,200);
assert.equal(page.items[0].payload,undefined);
const rest = await (await api(base+"?after="+page.next)).json();
assert.equal(rest.items.length,1);
assert.equal(rest.next,null);
console.log("PASS auth isolation, invalid batches, dedup, conflicts, record readback, 201-record pagination");
