import {strict as assert} from "node:assert";
import {mkdtempSync,rmSync} from "node:fs";
import {tmpdir} from "node:os";
import {join} from "node:path";
import {once} from "node:events";
import {regional} from "./server.mjs";
const root=mkdtempSync(join(tmpdir(),"regional-"));
const server=regional(root);
server.listen(0,"127.0.0.1");
await once(server,"listening");
const base="http://127.0.0.1:"+server.address().port;
async function call(path,method,body,token,status=200) {
  const response=await fetch(base+path,{method,body:Buffer.isBuffer(body)?body:JSON.stringify(body),
    headers:{"Content-Type":"application/json",authorization:"Bearer "+token}});
  assert.equal(response.status,status,path);
  return response.json();
}
try {
  const route="/api/v1/account/";
  const a=await call(route+"register","POST",{nickname:"test"});
  const b=await call(route+"register","POST",{nickname:"test"});
  const path="/api/v1/videos/"+"a".repeat(64)+"?size=16&ai=1";
  await call(path,"GET",undefined,"",401);
  const part=Buffer.from("0000ftyp");
  assert.equal((await call(path+"&offset=0","PUT",part,a.token)).offset,8);
  assert.equal((await call(path,"GET",undefined,b.token)).offset,0);
  assert.equal((await call(path,"GET",undefined,a.token)).offset,8);
  await call(path+"&offset=0","PUT",part,a.token,409);
  assert.equal((await call(path+"&offset=8","PUT",part,a.token)).offset,16);
  await call("/api/v1/videos/training","DELETE",undefined,a.token);
  await call("/v1/stats","PUT",{"deck/Standard/mage/all/game":[1,2]},"c".repeat(64));
  assert.deepEqual((await call("/v1/stats","GET")).rows,{});
  await call(route+"delete","POST",{code:a.code},a.token);
  await call(path,"GET",undefined,a.token,401);
  console.log("PASS local Node service, account isolation, video chunks, resume, scoped deletion, threshold");
} finally { server.close(); await once(server,"close");rmSync(root,{recursive:true,force:true}); }
