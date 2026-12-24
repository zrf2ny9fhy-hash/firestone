// Node 内置测试，不访问直播间或使用任何真实账号。
const {test} = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const source = require('node:fs').readFileSync(require('node:path').join(__dirname,
  '../Sources/FirestoneUIPrototype/Resources/StreamProbe.js'), 'utf8');

function setup(hostname = 'www.douyu.com') {
  const v = {clientWidth:900, clientHeight:600, readyState:4, currentTime:1,
    videoWidth:1920, videoHeight:1080, muted:false};
  const ctx = {location:{hostname,protocol:'https:'}, document:{
    addEventListener(){}, querySelectorAll:s=>s==='video'?[v]:[],
    createElement:()=>({getContext:()=>({drawImage(){}}),toDataURL:()=>{
      if (v.blocked) throw Error('SecurityError');
      return 'data:image/jpeg;base64,YQ==';
    }})
  }};
  vm.runInNewContext(source,ctx);
  return {v,probe:ctx.firestoneProbe};
}

test('非官方域名不注入',()=>assert.equal(setup('douyu.com.example.org').probe,undefined));
test('静音，停帧和低画质不采样，恢复后才输出',()=>{
  const {v,probe}=setup();
  assert.equal(probe(true,1080).jpeg,undefined);
  assert.equal(v.muted,true);
  assert.equal(probe(true,1080).jpeg,undefined);
  v.currentTime++; v.videoHeight=720;
  assert.equal(probe(true,1080).jpeg,undefined);
  v.currentTime++; v.videoHeight=1080;
  assert.equal(probe(true,1080).jpeg,'YQ==');
  v.currentTime++;
  assert.equal(probe(false,1080).jpeg,undefined);
});
test('虎牙跨域错误需要停止，手选画质有提示',()=>{
  const {v,probe}=setup('www.huya.com');
  assert.match(probe(false,720,true).note,/手动/);
  v.blocked=true; v.currentTime++;
  assert.match(probe(true,720).error,/停止/);
});
