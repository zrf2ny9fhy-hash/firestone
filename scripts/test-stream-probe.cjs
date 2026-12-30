// Node 内置测试，不访问直播间或使用任何真实账号。
const {test} = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const source = require('node:fs').readFileSync(require('node:path').join(__dirname,
  '../Sources/FirestoneUIPrototype/Resources/StreamProbe.js'), 'utf8');

function setup(hostname = 'www.douyu.com') {
  const v = {clientWidth:900, clientHeight:600, readyState:4, currentTime:1,
    videoWidth:1920, videoHeight:1080, muted:false};
  const ctx = {performance:{now:()=>0},location:{hostname,protocol:'https:'}, document:{
    addEventListener(){}, querySelector:()=>null, querySelectorAll:s=>s==='video'?[v]:[],
    getElementById:id=>id==='player-wrap'?{clientWidth:950,contains:video=>video===v}:null,
    createElement:()=>({getContext:()=>({drawImage(){}}),toDataURL:()=>{
      if (v.blocked) throw Error('SecurityError');
      return 'data:image/jpeg;base64,YQ==';
    }})
  }};
  vm.runInNewContext(source,ctx);
  return {v,probe:ctx.firestoneProbe,ctx};
}

test('非官方域名不注入',()=>assert.equal(setup('douyu.com.example.org').probe,undefined));
test('仅在缺少虎牙主画面时显示可见的上次开播时间，恢复后以视频为准',()=>{
  const {ctx,v,probe}=setup('www.huya.com');
  const last={innerText:'上次开播\u00a05天前 17:58',getClientRects:()=>[{}]};
  ctx.document.querySelector=s=>s==='#J_roomHeader .host-prevStartTime'?last:null;
  v.readyState=0;
  assert.match(probe(false,720).status,/上次开播 5天前 17:58/);
  last.getClientRects=()=>[];
  assert.doesNotMatch(probe(false,720).status,/上次开播/);
  last.getClientRects=()=>[{}];
  v.readyState=4;
  probe(false,720);
  v.currentTime++;
  assert.match(probe(false,720).status,/播放中/);
});
test('虎牙忽略侧栏和小窗视频，主播放器恢复后重新确认播放进度',()=>{
  const {v,probe,ctx}=setup('www.huya.com');
  const preview={...v,clientWidth:1100,clientHeight:800};
  ctx.document.querySelectorAll=()=>[v,preview];
  probe(true,720);
  v.clientWidth=340;
  v.currentTime++; preview.currentTime++;
  const waiting=probe(true,720);
  assert.match(waiting.status,/用浏览器打开/);
  assert.equal(waiting.jpeg,undefined);
  assert.equal(preview.muted,true);
  v.clientWidth=900;
  v.currentTime++;
  assert.equal(probe(true,720).jpeg,undefined);
  v.currentTime++;
  assert.equal(probe(true,720).jpeg,'YQ==');
  ctx.document.getElementById=()=>null;
  v.currentTime++;
  assert.equal(probe(true,720).jpeg,undefined);
});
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

test('隐藏不写入，页内换房停止当前批次',()=>{
  const {v,probe,ctx}=setup();
  probe(false,720);
  ctx.document.hidden=true;
  v.currentTime++;
  assert.equal(probe(true,720).jpeg,undefined);
  ctx.document.hidden=false;
  ctx.location.href='https://www.douyu.com/42';
  v.currentTime++;
  assert.match(probe(true,720).error,/已停止/);
});
test('仅观看时不读取视频像素，超过 4K 停止采样',()=>{
  const {v,probe,ctx}=setup();
  let draws=0;
  ctx.document.createElement=()=>{draws++;throw Error('unexpected draw')};
  probe(false,1080);
  v.currentTime++;
  probe(false,1080);
  v.currentTime++;
  v.videoWidth=4096;
  assert.match(probe(true,1080).error,/4K/);
  assert.equal(draws,0);
});

test('视频跳时、页面停顿和分辨率变化均需拆分三帧窗口',()=>{
  const {v,probe,ctx}=setup();
  const tick=(time,wall)=>{
    v.currentTime=time;
    ctx.performance.now=()=>wall;
    return probe(true,720).cut;
  };
  assert.equal(tick(0,0),undefined);
  assert.equal(tick(2,2000),true);
  assert.equal(tick(4,4000),false);
  assert.equal(tick(15,6000),true);
  assert.equal(tick(17,11000),true);
  assert.equal(tick(19,13000),false);
  v.videoHeight=720;
  assert.equal(tick(21,15000),true);
  assert.equal(tick(23,17000),false);
});
