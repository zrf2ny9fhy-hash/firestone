// 在 WebKit 隔离环境中运行。只读取播放器，不读取登录表单、Cookie 或聊天内容。
(() => {
  const allowed = /^(www\.)?(douyu\.com|huya\.com)$/;
  if (!allowed.test(location.hostname) || location.protocol !== 'https:') return;
  const huya = /^(www\.)?huya\.com$/.test(location.hostname);
  const mute = event => {
    if (event.target instanceof HTMLMediaElement && !event.target.muted) event.target.muted = true;
  };
  document.addEventListener('play', mute, true);
  document.addEventListener('volumechange', mute, true);

  // 只在用户主动要求时点击有明确画质文字的菜单项，找不到就留给用户手选。
  function quality() {
    const items = Array.from(document.querySelectorAll(
      '[class*="rate"] li,[class*="quality"] li,[class*="bitrate"] li,[class*="Rate"] li'
    )).filter(el => el.getClientRects().length && !el.closest('[aria-disabled="true"],[disabled]'));
    for (const label of ['原画', '蓝光', '超清', '高清']) {
      const item = items.find(el => el.textContent.trim() === label);
      if (item) { item.click(); return '已请求' + label + '，请核对实际分辨率'; }
    }
    return '请展开播放器画质菜单，手动选择可用的最高画质';
  }

  // Consecutive filenames alone cannot prove consecutive video frames.
  let saved;
  let previous, time, page = location.href;
  globalThis.firestoneProbe = (capture, minimum, select) => {
    if (page !== location.href) {
      page = location.href;
      previous = undefined;
      if (capture) return {status:'页面已切换', error:'已停止采样，请重新确认直播间'};
    }
    const videos = Array.from(document.querySelectorAll('video'));
    videos.forEach(v => { if (!v.muted) v.muted = true; });
    // Ignore Huya's sidebar previews and small opening clips. Their encoded
    // resolution alone is not evidence that the room player has started.
    const room = huya && document.getElementById('player-wrap');
    const area = v => v.clientWidth * v.clientHeight;
    const v = videos.filter(v => area(v) && v.readyState >= 2 && v.videoWidth)
      .filter(v => !huya || (room && room.contains(v) && v.clientWidth >= room.clientWidth * 0.7))
      .sort((a,b) => area(b) - area(a))[0];
    if (!v) {
      previous = undefined;
      // Quote only the visible time field. A stale header must not override
      // observed video or turn a slow connection into a definite offline label.
      const last = huya && document.querySelector('#J_roomHeader .host-prevStartTime');
      if (last && last.getClientRects().length) {
        const label = last.innerText.replace(/\s+/g,' ').trim().slice(0,32);
        if (/^上次开播\s*\d/.test(label)) return {status:'虎牙显示' + label + ' · 尚未检测到主画面'};
      }
      return {status:huya ? '等待虎牙主画面，请检查开播状态或点「用浏览器打开」'
        : '等待直播画面，请检查登录、开播状态和播放按钮'};
    }
    const w = v.videoWidth, h = v.videoHeight;
    const moving = previous === v && v.currentTime > time && !v.paused;
    previous = v;
    time = v.currentTime;
    const status = w + '×' + h + ' · ' + (document.hidden ? '后台' : '前台') +
      ' · ' + (moving ? '播放中' : '等待画面更新') + (h < minimum ? ' · 未达采样画质' : '');
    if (select) return {status, note:quality()};
    if (capture && document.hidden) return {status, note:'页面不可见，暂停保存画面'};
    if (!capture || !moving || h < minimum || !v.muted) return {status};
    // 只导出视频像素，保留原分辨率。跨域保护生效时停止，不尝试绕过。
    if (w > 3840 || h > 2160) return {status, error:'画面超过 4K，请降低画质'};
    try {
      const canvas = document.createElement('canvas');
      canvas.width = w;
      canvas.height = h;
      canvas.getContext('2d').drawImage(v, 0, 0);
      const url = canvas.toDataURL('image/jpeg', 0.9);
      if (!url.startsWith('data:image/jpeg;base64,')) throw new Error();
      const now = performance.now();
      const cut = !saved || saved.video !== v || saved.w !== w || saved.h !== h ||
        time <= saved.time || time - saved.time > 3.5 || now - saved.at > 3500;
      saved = {video:v, time, at:now, w, h};
      return {status, cut, jpeg:url.split(',')[1]};
    } catch {
      return {status, error:'播放器限制取帧或编码失败，已停止采样'};
    }
  };
})();
