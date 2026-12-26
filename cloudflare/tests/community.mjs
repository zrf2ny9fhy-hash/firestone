import assert from "node:assert/strict";
import {DatabaseSync} from "node:sqlite";
import {readFileSync} from "node:fs";
import worker from "../community/worker.js";
const db = new DatabaseSync(":memory:");
db.exec(readFileSync(new URL("../community/schema.sql",import.meta.url),"utf8"));
const env = {DB:{prepare(sql) {
  const statement = db.prepare(sql);
  return {bind(...args){return {run:()=>statement.run(...args),all:()=>({results:statement.all(...args)})}}};
}},WRITE_LIMIT:{limit:()=>({success:true})}};
const request = (method="GET",secret="a",value,route="stats") => {
  const body = JSON.stringify(value);
  return worker.fetch(new Request("https://example.org/v1/"+route,{method,body,headers:{
    authorization:"Bearer "+secret.repeat(64),"content-type":"application/json","content-length":String(body?.length || 0)
  }}),env);
};
const pick = "arena/Underground/mage/EX1_123/pick", place = "bg/solo/all/BG_HERO_1/place";
const data = {[pick]:[1,2],[place]:[1,0,0,0,0,0,0,0],"deck/Standard/mage/ABC/keep":[0,1]};
const read = async()=> (await request()).json();
for (const value of [{name:"private"},{[pick]:[4,1]},{[place]:[1]},[],{[pick]:[-1,3]}])
  assert.equal((await request("PUT","a",value)).status,400);
assert.equal((await request("PUT","",data)).status,401);
for (const id of ["a","a","b"]) assert.equal((await request("PUT",id,data)).status,200);
assert.deepEqual(await read(),{rows:{},stamps:{}});
await request("PUT","c",data);
assert.deepEqual((await read()).rows[pick],[3,6]);
assert.equal((await read()).rows[place][0],3);
await request("PUT","c",{[pick]:[0,1]});
assert.deepEqual((await read()).rows,{[pick]:[2,5]});
await request("DELETE","a");
assert.deepEqual((await read()).rows,{});
db.exec("UPDATE snapshots SET updated=0");
await worker.scheduled(null,env);
assert.equal(db.prepare("SELECT count(*) AS n FROM snapshots").get().n,0);
const report = () => db.prepare(readFileSync(new URL("../community/analytics.sql",import.meta.url),"utf8")).all();
const key = "Standard/34.0/diamond/mage/versus/warrior";
const extended = {[key]:[2,3],"duo/unknown/mmr6/all/tavern/4_3":[1,2],"Arena/unknown/unknown/rogue/pick/ABC":[1,2]};
assert.equal((await request("GET","a",undefined,"analytics")).status,405);
for(const v of [{displayName:[1,1]},{[key]:[4,2]},{"Wild/unknown/unknown/mage/id/user":[1,1]}])
  assert.equal((await request("PUT","a",v,"analytics")).status,400);
for(const id of ["a","a","b"]) assert.equal((await request("PUT",id,extended,"analytics")).status,200);
assert.equal(report().length,0);
await request("PUT","c",extended,"analytics");
assert.equal(report().find(r=>r.dimension===key).hits,6);
assert.deepEqual((await read()).rows,{});
await request("DELETE","c",undefined,"analytics");
assert.equal(report().length,0);
db.exec("UPDATE analytics SET updated=0");
await worker.scheduled(null,env);
assert.equal(db.prepare("SELECT count(*) n FROM analytics").get().n,0);
console.log("PASS extended analytics: separate writes, validation, threshold, report, deletion and expiry");
const matchID="a".repeat(64);
const example={schema:1,mode:"Standard",build:"unknown",rank:"gold",hero:"mage",outcome:"win",events:[{kind:"keep",turn:0,cards:["ABC"]}]};
const submit = v=>request("PUT","d",{[matchID]:v},"training");
for(const extra of [{nickname:"private"},{rawLog:"private"},{events:[{kind:"play",cards:["C"],name:"private"}]},{outcome:"unverified"}])
  assert.equal((await submit({...example,...extra})).status,400);
assert.equal((await request("GET","d",undefined,"training")).status,405);
for(let i=0;i<2;i++) assert.equal((await submit(example)).status,200);
const exportRows=()=>db.prepare(readFileSync(new URL("../community/training.sql",import.meta.url),"utf8").replace("CURSOR","")).all();
assert.equal(exportRows().length,1);
assert.equal(JSON.parse(exportRows()[0].payload).events[0].kind,"keep");
await request("DELETE","e",undefined,"training");
assert.equal(exportRows().length,1);
await request("DELETE","d",undefined,"training");
assert.equal(exportRows().length,0);
console.log("PASS private training samples, field allowlist, idempotent replacement and scoped withdrawal");
env.WRITE_LIMIT.limit=()=>({success:false});
assert.equal((await request("PUT","c",data)).status,429);
console.log("PASS independent community API, per-counter thresholds, replacement, validation, deletion and expiration");
