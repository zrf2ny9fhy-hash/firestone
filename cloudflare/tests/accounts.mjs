import {strict as assert} from "node:assert";
import {DatabaseSync} from "node:sqlite";
import {readFileSync} from "node:fs";
import worker from "../accounts/worker.js";
import {digest} from "../src/records.js";
const sql = new DatabaseSync(":memory:");
sql.exec(readFileSync(new URL("../accounts/schema.sql",import.meta.url),"utf8"));
const limit = {limit:async()=>({success:true})};
const env = {SYNC_LIMIT:limit,ACCOUNT_LIMIT:limit,DB:{
  prepare(q) {
    const stmt = sql.prepare(q);
    return {bind(...args) {return {
      first:()=>stmt.get(...args),all:()=>({results:stmt.all(...args)}),run:()=>({meta:stmt.run(...args)})
    }},run:()=>stmt.run()};
  },
  batch(statements) {
    sql.exec("BEGIN");
    try {const result = statements.map(s=>s.run()); sql.exec("COMMIT");return result;}
    catch(e){sql.exec("ROLLBACK");throw e;}
  }
}};
async function api(route, token, value, status=200) {
  const body = JSON.stringify(value);
  const req = new Request("https://example.org/api/v1/"+route,{
    method:body?"POST":"GET",headers:{"authorization":"Bearer "+token,"content-length":String(body?Buffer.byteLength(body):0)},body
  });
  const res = await worker.fetch(req,env);
  assert.equal(res.status,status,route);
  assert.equal(res.headers.get("cache-control"),"private, no-store");
  return res.json();
}
const row = async name=>{
  const payload=JSON.stringify({id:"same",name});
  return {payload,digest:await digest(payload),id:await digest("bg:same"),kind:"bg",label:name,played:1234,detail:"test"};
};
const a = await api("account/register","",{nickname:"相同昵称"});
const b = await api("account/register","",{nickname:"相同昵称"});
assert.notEqual(a.id,b.id);
await api("account/register","",{nickname:"  "},400);
await api("account/login","",{code:b.token},401);
await api("records",a.code,undefined,401);
const one = await row("A"),two=await row("B");
assert.equal((await api("records",a.token,[{...one,owner:b.id}])).changed,1);
assert.equal((await api("records?owner="+a.id,b.token)).items.length,0);
await api("records/"+one.id,b.token,undefined,404);
assert.equal((await api("records",b.token,[two])).changed,1);
assert.equal((await api("records",a.token,[two])).changed,0);
assert.equal((await api("records/"+one.id,a.token)).payload,one.payload);
assert.equal((await api("records/"+one.id,b.token)).payload,two.payload);
const a2=await api("account/login","",{code:a.code});
assert.equal((await api("records",a2.token)).items.length,1);
await api("account/delete",a.token,{code:b.code},401);
const replacement = "FS1-"+"Y".repeat(43);
await api("account/rotate",a.token,{code:b.code,replacement},401);
const rotated=await api("account/rotate",a.token,{code:a.code,replacement});
assert.equal((await api("account/rotate",a.token,{code:a.code,replacement})).code,replacement);
await api("account/login","",{code:a.code},401);
await api("records",a2.token,undefined,401);
const a3=await api("account/login","",{code:rotated.code});
await api("account/logout",a3.token,{});
await api("records",a3.token,undefined,401);
await api("account/delete",a.token,{code:rotated.code});
await api("records",a.token,undefined,401);
assert.equal(sql.prepare("SELECT count(*) n FROM sync_records").get().n,1);
assert.equal((await api("records",b.token)).items[0].label,"B");
sql.exec("UPDATE sessions SET expires=0");
await api("records",b.token,undefined,401);
await worker.scheduled(null,env);
assert.equal(sql.prepare("SELECT count(*) n FROM sessions").get().n,0);
console.log("PASS two accounts, identical record IDs, cross-device access, rotation, expiry, sign-out, deletion and isolation");
