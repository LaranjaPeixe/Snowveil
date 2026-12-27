'use strict';
const $ = id => document.getElementById(id);
const preview = typeof window.previewCommand === 'function';
$('preview').hidden = !preview;

let state, working = false, editor, serial = 0, toastTimer;
const switches = ['power','privacy','push','auto'];
const actions = [...switches,'flakeStats','allow','deny','lookup','update','interval','submit','retry'];
const checks = {privacy:['privacy','full'], push:['push','full']};
const names = {allow:'白名单',deny:'自定义拦截',lookup:'域名查询'};

function notice(text) {
  clearTimeout(toastTimer);
  $('toast').textContent = text;
  $('toast').hidden = false;
  toastTimer = setTimeout(() => $('toast').hidden = true, 2600);
}

function command(action, arg = '') {
  if (preview) return window.previewCommand(action, arg);
  if (!window.ksu || typeof window.ksu.exec !== 'function') throw Error('请从 KernelSU 打开');
  const value = String(arg);
  if (!/^(status|enable|profile|auto|interval|lookup|allow|deny|update)$/.test(action) ||
      /[^A-Za-z0-9.+=/-]/.test(value)) throw Error('参数无效');
  return new Promise((resolve,reject) => {
    const callback = 'snowveil_' + Date.now() + '_' + serial++;
    const clear = () => { clearTimeout(timer); delete window[callback]; };
    const timer = setTimeout(() => { clear(); reject(Error('操作超时，请重试')); }, 42000);
    window[callback] = (code, out, err) => {
      clear();
      const message = String(err || '').trim().split('\n').pop();
      if (Number(code) !== 0) { reject(Error(message || '操作失败')); return; }
      try { resolve(action === 'lookup' ? out.trim() : JSON.parse(out)); }
      catch { reject(Error('模块返回异常')); }
    };
    try {
      const cmd = '/system/bin/sh /data/adb/modules/snowveil/ctl.sh ' + action + ' ' + value;
      window.ksu.exec(cmd, '{}', callback);
    } catch (err) { clear(); reject(err); }
  });
}

function paint() {
  const {profile,active,enabled,conflict,auto,running,count,version,date} = state;
  document.body.dataset.filter = active ? 'on' : 'off';
  $('rulesCard').dataset.profile = profile;
  $('auto').parentElement.classList.toggle('selected', !!auto);
  const checked = [active, checks.privacy.includes(profile), checks.push.includes(profile), auto];
  switches.forEach((id,i) => $(id).setAttribute('aria-checked', String(!!checked[i])));
  $('status').textContent = active ? '已开启 · ' + count + ' 个域名' :
    conflict ? '其他模块正使用 hosts' : enabled ? '未挂载 · 点击重试' : '已暂停';
  const counted = active && Number.isSafeInteger(state.hits) && state.hits >= 0;
  const hits = counted ? state.hits.toLocaleString('zh-CN') : '';
  $('flakeStats').hidden = !counted;
  $('flakeStats').setAttribute('aria-label', '本轮拦截发包 ' + hits + ' 次，点击刷新');
  $('hits').textContent = hits;
  $('interval').value = String(state.days);
  if (active && auto && !running) notice('计时器未启动，请重新打开页面');
  $('version').textContent = 'v' + version.replace(/-release$/, '') + ' · ' + date.replaceAll('-', '.');
  $('allowCount').textContent = state.allow.length;
  $('denyCount').textContent = state.deny.length;
  $('retry').hidden = true;
}
function message(text,bad = false) {
  $('result').textContent = text;
  $('result').classList.toggle('bad',bad);
}
async function execute(action, arg) {
  if (working) return;
  working = true;
  actions.forEach(id => $(id).disabled = true);
  $('update').classList.toggle('working', action === 'update');
  $('cancel').disabled = true;
  try {
    const data = await command(action,arg);
    if (action === 'lookup') {
      const answer = {allow:'白名单放行', custom:'自定义拦截', rule:'秋风规则拦截', none:'未命中规则'};
      message((!state.active ? '过滤已暂停 · ' : '') + (answer[data] || '查询失败'));
    } else {
      state = data;
      paint();
      if ($('panel').open) $('panel').close();
      if (action === 'update') notice(preview ? '预览模式不联网' : '订阅已更新');
    }
  } catch (e) {
    if (state) $('interval').value = String(state.days);
    if (!state) { $('status').textContent = '读取失败'; $('retry').hidden = false; }
    if ($('panel').open) message(e.message,true);
    else notice(e.message);
  } finally {
    working = false;
    actions.forEach(id => $(id).disabled = !state && id !== 'retry');
    $('cancel').disabled = false;
    $('update').classList.remove('working');
  }
}
$('power').onclick = () => execute('enable',state.active ? 0 : 1);
$('auto').onclick = () => execute('auto',state.auto ? 0 : 1);
$('autoLabel').onclick = () => $('auto').click();
$('interval').onchange = e => execute('interval',e.target.value);
$('flakeStats').onclick = $('retry').onclick = () => execute('status');
$('update').onclick = () => execute('update');
for (const id of ['privacy','push']) {
  $(id).onclick = () => {
    const flags = ['privacy','push'].map(name => checks[name].includes(state.profile) !== (name===id));
    execute('profile', ['ads','privacy','push','full'][Number(flags[0])+2*Number(flags[1])]);
  };
}
const panel = $('panel');
for (const id of Object.keys(names)) {
  $(id).onclick = () => {
    const lookup = id === 'lookup';
    editor = id;
    $('heading').textContent = names[id];
    $('submit').textContent = lookup ? '查询' : '保存';
    $('domains').hidden = lookup;
    $('query').hidden = !lookup;
    $('domains').value = lookup ? '' : state[id].join('\n');
    $('query').value = '';
    message(lookup ? '' : '每行一个完整域名，白名单优先');
    panel.showModal();
  };
}
$('cancel').onclick = () => panel.close();
panel.addEventListener('click', e => {
  if (e.target === panel && !working && e.clientY < panel.getBoundingClientRect().top) panel.close();
});
$('query').oninput = () => message('');
$('editor').onsubmit = event => {
  event.preventDefault();
  const lookup = editor === 'lookup';
  const lines = (lookup ? $('query') : $('domains')).value.split('\n');
  const domains = new Set();
  for (const [i,line] of lines.entries()) {
    if (!line.trim() && !lookup) continue;
    const d = line.trim().toLowerCase().replace(/\.$/,'');
    if (d.length>253 || !d.includes('.') || /(\.localhost|\.\d+)$/.test(d) ||
        !d.split('.').every(s => /^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$/.test(s))) {
      message(lookup ? '请输入完整域名' : '第 ' + (i+1) + ' 行不是有效域名',true);
      return;
    }
    domains.add(d);
  }
  if (domains.size > 200) { message('最多 200 个域名',true); return; }
  const raw = [...domains].join('\n');
  execute(editor,lookup ? raw : btoa(raw) || '-');
};

document.addEventListener('visibilitychange',() => {
  if (!document.hidden && !panel.open && !working && !preview) execute('status');
});
execute('status');
