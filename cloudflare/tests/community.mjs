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
const request = (method="GET",secret="a",value) => {
  const body = JSON.stringify(value);
  return worker.fetch(new Request("https://example.org/v1/stats",{method,body,headers:{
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
env.WRITE_LIMIT.limit=()=>({success:false});
assert.equal((await request("PUT","c",data)).status,429);
console.log("PASS independent community API, per-counter thresholds, replacement, validation, deletion and expiration");
