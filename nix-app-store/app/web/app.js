/* Nix 应用商店前端（原生 JS，无外部依赖） */
"use strict";

const ICONS = {
  store: '<path d="M4 9l1.5-4h13L20 9M4 9h16v11H4zM9 13h6v4H9z"/>',
  film: '<rect x="3" y="4" width="18" height="16" rx="2"/><path d="M7 4v16M17 4v16M3 9h4M3 15h4M17 9h4M17 15h4"/>',
  play: '<circle cx="12" cy="12" r="9"/><path d="M10 8.5l5.5 3.5-5.5 3.5z"/>',
  download: '<path d="M12 3v12M7 10l5 5 5-5M4 20h16"/>',
  code: '<path d="M8 8l-4 4 4 4M16 8l4 4-4 4M13 5l-2 14"/>',
  terminal: '<rect x="3" y="4" width="18" height="16" rx="2"/><path d="M7 9l3 3-3 3M12 15h5"/>',
  search: '<circle cx="11" cy="11" r="6.5"/><path d="M16 16l4.5 4.5"/>',
  globe: '<circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3c2.8 3 2.8 15 0 18M12 3c-2.8 3-2.8 15 0 18"/>',
  cloud: '<path d="M7 18h10a4 4 0 0 0 .8-7.9A6 6 0 0 0 6 9.5 4.2 4.2 0 0 0 7 18z"/>',
  image: '<rect x="3" y="4" width="18" height="16" rx="2"/><circle cx="8.5" cy="9.5" r="1.5"/><path d="M21 16l-5-5-9 9"/>',
  chart: '<path d="M4 20V4M4 20h16M8 16v-4M12 16V8M16 16v-6"/>',
  gamepad: '<rect x="2.5" y="7" width="19" height="10" rx="5"/><path d="M7.5 10.5v3M6 12h3M15.5 11h.01M18 13h.01"/>',
  benchmark: '<path d="M4 16a8 8 0 1 1 16 0"/><path d="M12 12l4-4M12 16h.01"/>',
  doc: '<path d="M6 3h8l4 4v14H6z"/><path d="M14 3v4h4M9 12h6M9 16h6"/>',
  scan: '<path d="M4 8V5a1 1 0 0 1 1-1h3M16 4h3a1 1 0 0 1 1 1v3M20 16v3a1 1 0 0 1-1 1h-3M8 20H5a1 1 0 0 1-1-1v-3M8 12h8M8 9h5"/>',
  calc: '<rect x="4" y="3" width="16" height="18" rx="2"/><path d="M8 7h8M8 12h.01M12 12h.01M16 12h.01M8 16h.01M12 16h.01M16 16h.01"/>',
  pdf: '<path d="M6 3h8l4 4v14H6z"/><path d="M14 3v4h4M9 13h2v4H9zM14 13h2M14 17h2"/>',
  gauge: '<path d="M4 15a8 8 0 1 1 16 0"/><path d="M12 12l3 3M7 19h10"/>',
  chip: '<rect x="6" y="6" width="12" height="12" rx="2"/><path d="M9 2v4M15 2v4M9 18v4M15 18v4M2 9h4M2 15h4M18 9h4M18 15h4"/>',
  usb: '<path d="M12 3v14M12 17l-3-3M12 17l3-3M12 7l3 3M12 7L9 10M5 12h3"/>',
  temp: '<path d="M10 14V5a2 2 0 0 1 4 0v9a4 4 0 1 1-4 0z"/><path d="M12 9v6"/>',
  tree: '<path d="M6 4v5M6 9h12v4M6 9H3v4M12 13v3M12 16h6v4M12 16H9v4"/>',
  cow: '<path d="M4 5h16v10H9l-5 4z"/><path d="M8 9h.01M12 9h.01M16 9h.01M8 12h8"/>',
  train: '<rect x="5" y="3" width="14" height="13" rx="3"/><path d="M5 11h14M8 19l-2 2M16 19l2 2M9 16v3M15 16v3"/>',
  text: '<path d="M4 7V5h16v2M12 5v14M9 19h6"/>',
  matrix: '<path d="M5 5h.01M10 5h.01M15 5h.01M20 5h.01M5 10h.01M10 10h.01M15 10h.01M5 15h.01M10 15h.01M20 10h.01M20 15h.01M7.5 10h.01M7.5 15h.01"/>',
  rainbow: '<path d="M3 18a9 9 0 0 1 18 0M6.5 18a5.5 5.5 0 0 1 11 0M10 18a2 2 0 0 1 4 0"/>',
  rocket: '<path d="M12 3c3 2 4 5 4 9l2 3-3-1-3 4-3-4-3 1 2-3c0-4 1-7 4-9z"/><circle cx="12" cy="9" r="1.2"/>',
  sparkle: '<path d="M12 3l1.8 5.2L19 10l-5.2 1.8L12 17l-1.8-5.2L5 10l5.2-1.8zM19 16l.8 2.2L22 19l-2.2.8L19 22l-.8-2.2L16 19l2.2-.8z"/>',
  wrench: '<path d="M14.5 6.5a4 4 0 0 0-5.6 4.6L4 16l3 3 4.9-4.9a4 4 0 0 0 4.6-5.6l-2.6 2.6-2.4-2.4z"/>',
  check: '<path d="M5 12.5l4.5 4.5L19 7"/>',
  close: '<path d="M6 6l12 12M18 6L6 18"/>'
};

const GRADS = {
  media:    ['#ff6b9d', '#b23a6f'],
  dev:      ['#7aa2f7', '#4a63c9'],
  net:      ['#5ad1e6', '#2a8fa8'],
  graphics: ['#f7a76c', '#c46d3a'],
  games:    ['#b48ef2', '#7a52c4'],
  office:   ['#6bd38b', '#389a5c'],
  system:   ['#8fa3bf', '#53627e'],
  fun:      ['#f2cf63', '#b08a2e']
};

function icon(name, cls) {
  const p = ICONS[name] || ICONS.sparkle;
  return `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" class="${cls || ''}">${p}</svg>`;
}
function esc(s) {
  return String(s == null ? '' : s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}
function $(sel, root) { return (root || document).querySelector(sel); }
function $$(sel, root) { return Array.from((root || document).querySelectorAll(sel)); }

const state = {
  catalog: null,
  itemByAttr: {},
  installed: { attrs: [], elements: [], others: [], count: 0 },
  tab: 'home',
  catFilter: 'all',
  query: '',
  job: null,
  pollTimer: null
};

async function api(url, opts) {
  const r = await fetch(url, Object.assign({ headers: { 'Content-Type': 'application/json' } }, opts || {}));
  const data = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(data.error || ('HTTP ' + r.status));
  return data;
}

function isInstalled(attr) { return state.installed.attrs.includes(attr); }
function catOf(id) { return (state.catalog.categories || []).find(c => c.id === id) || { name: '', color: '#7aa2f7' }; }
function gradOf(id) { return GRADS[id] || ['#7aa2f7', '#4a63c9']; }
function itemById(id) { return (state.catalog.items || []).find(i => i.id === id); }
function groupById(id) { return (state.catalog.groups || []).find(g => g.id === id); }

function toast(msg, kind) {
  const t = $('#toast');
  t.textContent = msg;
  t.className = 'toast ' + (kind || '');
  t.hidden = false;
  clearTimeout(toast._t);
  toast._t = setTimeout(() => { t.hidden = true; }, 3200);
}

/* ---------------- rendering ---------------- */
function cardFor(item) {
  const g = gradOf(item.cat);
  const inst = isInstalled(item.attr);
  const cat = catOf(item.cat);
  return `<article class="card" data-open-item="${esc(item.attr)}">
    <div class="card-cover" style="--c1:${g[0]};--c2:${g[1]}">
      <div class="big-ic">${icon(item.icon)}</div>
      ${inst ? '<span class="card-badge installed">已安装</span>' : ''}
    </div>
    <div class="card-body">
      <div class="card-title">${esc(item.name)}</div>
      <div class="card-summary">${esc(item.summary)}</div>
      <div class="card-foot">
        <span class="card-ver">${esc(item.version || 'nixpkgs')}</span>
        <button class="btn btn-sm ${inst ? 'btn-green' : 'btn-primary'}" data-install="${esc(item.attr)}">${inst ? '已安装 ✓' : '安装'}</button>
      </div>
    </div>
  </article>`;
}

function groupCard(group) {
  const g = gradOf(group.cat);
  const members = group.items.map(itemById).filter(Boolean);
  const instN = members.filter(m => isInstalled(m.attr)).length;
  const all = members.length > 0 && instN === members.length;
  const chips = members.map(m => `<span class="member-chip ${isInstalled(m.attr) ? 'ok' : ''}">${esc(m.name)}</span>`).join('');
  return `<article class="group-card" style="--c1:${g[0]};--c2:${g[1]}">
    <div class="group-head">
      <div class="group-ic">${icon(group.icon)}</div>
      <div>
        <div class="group-name">${esc(group.name)}</div>
        <div class="group-summary">${esc(group.summary)}</div>
      </div>
    </div>
    <div class="group-desc">${esc(group.desc)}</div>
    <div class="group-members">${chips}</div>
    <div class="group-foot">
      <span class="group-state ${all ? 'ok' : ''}">${all ? '套装已全部安装' : `已装 ${instN}/${members.length} · 共 ${members.length} 个软件`}</span>
      <button class="btn btn-sm btn-outline" data-open-group="${esc(group.id)}">详情</button>
      ${all ? '' : `<button class="btn btn-sm btn-primary" data-install-group="${esc(group.id)}">一键安装</button>`}
    </div>
  </article>`;
}

function chipsHtml(showAll) {
  const cats = state.catalog.categories || [];
  let html = `<button class="chip ${state.catFilter === 'all' ? 'active' : ''}" data-cat="all">全部</button>`;
  for (const c of cats) {
    const n = state.catalog.items.filter(i => i.cat === c.id).length;
    html += `<button class="chip ${state.catFilter === c.id ? 'active' : ''}" data-cat="${esc(c.id)}"><span class="dot" style="color:${c.color}"></span>${esc(c.name)} <span style="opacity:.6">${n}</span></button>`;
  }
  return `<div class="chips">${html}</div>`;
}

function itemsGridHtml() {
  let items = state.catalog.items.filter(i => state.catFilter === 'all' || i.cat === state.catFilter);
  return items.length ? `<div class="grid">${items.map(cardFor).join('')}</div>`
    : `<div class="empty"><div class="big">${icon('search')}</div><p>没有找到软件</p></div>`;
}

function renderHome() {
  const total = state.catalog.items.length;
  const groups = state.catalog.groups || [];
  const installedN = state.installed.attrs.length;
  return `
  <section class="hero">
    <div class="hero-main">
      <span class="hero-eyebrow">OMARCHY SOFTWARE CENTER · NIX</span>
      <h1>给你的 omarchy 装上<em>想要的软件</em></h1>
      <p>不用记命令，不用改配置。点一下「安装」就好——全部来自本机 nixpkgs 快照与清华镜像，离线可用、装完即出现在应用网格。</p>
      <div class="hero-cta">
        <button class="btn btn-primary" data-goto="groups">${icon('rocket')} 探索软件套装</button>
        <button class="btn btn-ghost" data-goto="installed">${icon('check')} 查看已安装</button>
      </div>
      <div class="hero-stats">
        <div class="hero-stat"><div class="n">${total}</div><div class="l">精选软件</div></div>
        <div class="hero-stat"><div class="n">${groups.length}</div><div class="l">软件套装</div></div>
        <div class="hero-stat"><div class="n">${installedN}</div><div class="l">店内已装</div></div>
      </div>
    </div>
    <div class="hero-art">${icon('store')}</div>
  </section>
  <div class="section-head"><h2>软件套装</h2><span class="hint">一次点击，装齐一套</span>
    <button class="more" data-goto="groups">查看全部 ${groups.length} 套 →</button></div>
  <div class="group-grid">${groups.slice(0, 4).map(groupCard).join('')}</div>
  <div class="section-head"><h2>全部软件</h2><span class="hint">按分类浏览，点卡片看详情</span></div>
  ${chipsHtml()}
  ${itemsGridHtml()}`;
}

function renderCategories() {
  const cats = state.catalog.categories || [];
  return `<div class="section-head"><h2>分类</h2><span class="hint">共 ${cats.length} 个分类</span></div>
  <div class="cat-grid">${cats.map(c => {
    const n = state.catalog.items.filter(i => i.cat === c.id).length;
    const g = gradOf(c.id);
    return `<button class="cat-card" data-cat-open="${esc(c.id)}">
      <span class="cat-icon" style="background:linear-gradient(135deg,${g[0]},${g[1]})">${icon(c.icon)}</span>
      <span><div class="cat-name">${esc(c.name)}</div><div class="cat-desc">${esc(c.desc || '')}</div></span>
      <span class="cat-count">${n} 款</span>
    </button>`;
  }).join('')}</div>`;
}

function renderGroups() {
  const groups = state.catalog.groups || [];
  return `<div class="section-head"><h2>软件套装</h2><span class="hint">一组相关软件打成的套件，一键装齐</span></div>
  <div class="group-grid">${groups.map(groupCard).join('')}</div>`;
}

function renderInstalled() {
  const installedItems = state.catalog.items.filter(i => isInstalled(i.attr));
  const others = state.installed.others || [];
  return `<div class="inst-head">
      <h2>已安装</h2>
      <span class="inst-note">来自 Nix 用户级 profile · 共 ${state.installed.count} 个组件（店内收录 ${installedItems.length} 个）</span>
    </div>
    ${installedItems.length ? `<div class="grid">${installedItems.map(cardFor).join('')}</div>` :
      `<div class="empty"><div class="big">${icon('store')}</div><p>还没有通过商店安装软件，去首页挑一个吧</p></div>`}
    ${others.length ? `<details class="others"><summary>其他已装组件（${others.length} 个，系统预装或命令行安装）</summary>
      <div class="others-list">${others.map(o => `<span class="member-chip">${esc(o.attr || o.name)}</span>`).join('')}</div></details>` : ''}`;
}

function renderSearch() {
  const q = state.query.trim().toLowerCase();
  const items = state.catalog.items.filter(i =>
    [i.name, i.summary, i.desc, i.attr, (i.features || []).join(' ')].join(' ').toLowerCase().includes(q));
  const groups = (state.catalog.groups || []).filter(g =>
    [g.name, g.summary, g.desc, (g.items || []).map(a => (itemById(a) || {}).name || a).join(' ')].join(' ').toLowerCase().includes(q));
  let html = `<div class="section-head"><h2>搜索「${esc(state.query)}」</h2><span class="hint">${items.length} 个软件 · ${groups.length} 个套装</span></div>`;
  if (groups.length) html += `<div class="group-grid" style="margin-bottom:18px">${groups.map(groupCard).join('')}</div>`;
  html += items.length ? `<div class="grid">${items.map(cardFor).join('')}</div>` :
    `<div class="empty"><div class="big">${icon('search')}</div><p>没有找到相关软件，换个关键词试试</p></div>`;
  return html;
}

function render() {
  const view = $('#view');
  if (state.query.trim()) view.innerHTML = renderSearch();
  else if (state.tab === 'home') view.innerHTML = renderHome();
  else if (state.tab === 'categories') view.innerHTML = renderCategories();
  else if (state.tab === 'groups') view.innerHTML = renderGroups();
  else view.innerHTML = renderInstalled();
  $('#installedCount').textContent = String(state.installed.attrs.length);
  bindViewEvents();
}

function bindViewEvents() {
  const view = $('#view');
  $$('[data-goto]', view).forEach(el => el.onclick = () => { setTab(el.dataset.goto); });
  $$('[data-cat]', view).forEach(el => el.onclick = () => { state.catFilter = el.dataset.cat; state.tab = 'home'; state.query = ''; syncQueryUI(); setActiveTab(); render(); });
  $$('[data-cat-open]', view).forEach(el => el.onclick = () => { state.catFilter = el.dataset.catOpen; state.tab = 'home'; state.query = ''; syncQueryUI(); setActiveTab(); render(); });
  $$('[data-open-item]', view).forEach(el => el.onclick = (e) => {
    if (e.target.closest('button')) return;
    openItemDetail(el.dataset.openItem);
  });
  $$('[data-open-group]', view).forEach(el => el.onclick = () => openGroupDetail(el.dataset.openGroup));
  $$('[data-install]', view).forEach(el => el.onclick = (e) => {
    e.stopPropagation();
    const attr = el.dataset.install;
    if (isInstalled(attr)) openItemDetail(attr); else startInstall([attr], '安装 ' + ((state.itemByAttr[attr] || {}).name || attr));
  });
  $$('[data-install-group]', view).forEach(el => el.onclick = (e) => {
    e.stopPropagation();
    installGroupById(el.dataset.installGroup);
  });
}

/* ---------------- detail dialog ---------------- */
function openItemDetail(attr) {
  const item = state.itemByAttr[attr];
  if (!item) return;
  const g = gradOf(item.cat);
  const inst = isInstalled(attr);
  const cat = catOf(item.cat);
  const related = (state.catalog.groups || []).filter(gr => gr.items.includes(attr));
  const dlg = $('#detail');
  $('#detailBody').innerHTML = `
    <div class="detail-scroll">
      <div class="d-cover" style="--c1:${g[0]};--c2:${g[1]}">
        <button class="d-close" id="dClose">×</button>
        <div class="d-icon">${icon(item.icon)}</div>
        <div class="d-head">
          <h2>${esc(item.name)}</h2>
          <div class="sub">${esc(cat.name)} · ${esc(item.summary)}</div>
        </div>
      </div>
      <div class="d-body">
        <p class="d-desc">${esc(item.desc)}</p>
        ${(item.features || []).length ? `<div><div class="d-section-title">主要特性</div>
          <ul class="d-features">${item.features.map(f => `<li>${esc(f)}</li>`).join('')}</ul></div>` : ''}
        <div class="d-meta">
          <div class="d-meta-item"><div class="k">版本</div><div class="v">${esc(item.version || 'nixpkgs 快照')}</div></div>
          <div class="d-meta-item"><div class="k">Nix 属性</div><div class="v">${esc(item.attr)}</div></div>
          <div class="d-meta-item"><div class="k">软件来源</div><div class="v">path:/opt/nixpkgs-src</div></div>
          <div class="d-meta-item"><div class="k">当前状态</div><div class="v" style="color:${inst ? 'var(--green)' : 'var(--muted)'}">${inst ? '已安装' : '未安装'}</div></div>
        </div>
        ${related.length ? `<div><div class="d-section-title">所属套装</div><div class="group-members">${related.map(r => `<span class="member-chip ok">${esc(r.name)}</span>`).join('')}</div></div>` : ''}
        <div class="d-actions">
          ${inst
            ? `<button class="btn btn-danger" id="dRemove">${icon('close')} 卸载</button>
               <button class="btn btn-outline" id="dClose2">关闭</button>`
            : `<button class="btn btn-primary" id="dInstall">${icon('download')} 立即安装</button>
               <button class="btn btn-outline" id="dClose2">稍后再说</button>`}
          <span class="note">安装到当前用户 profile，无需 root</span>
        </div>
      </div>
    </div>`;
  dlg.showModal();
  $('#dClose').onclick = () => dlg.close();
  $('#dClose2').onclick = () => dlg.close();
  if (inst) $('#dRemove').onclick = () => { dlg.close(); startRemove([attr], '卸载 ' + item.name); };
  else $('#dInstall').onclick = () => { dlg.close(); startInstall([attr], '安装 ' + item.name); };
}

function openGroupDetail(gid) {
  const group = groupById(gid);
  if (!group) return;
  const g = gradOf(group.cat);
  const members = group.items.map(itemById).filter(Boolean);
  const remaining = members.filter(m => !isInstalled(m.attr));
  const installedAll = members.length > 0 && remaining.length === 0;
  const dlg = $('#detail');
  $('#detailBody').innerHTML = `
    <div class="detail-scroll">
      <div class="d-cover" style="--c1:${g[0]};--c2:${g[1]}">
        <button class="d-close" id="dClose">×</button>
        <div class="d-icon">${icon(group.icon)}</div>
        <div class="d-head">
          <h2>${esc(group.name)}</h2>
          <div class="sub">软件套装 · ${esc(group.summary)}</div>
        </div>
      </div>
      <div class="d-body">
        <p class="d-desc">${esc(group.desc)}</p>
        <div><div class="d-section-title">包含 ${members.length} 个软件</div>
          <div class="d-members">${members.map(m => `
            <div class="d-member">
              <span class="m-name">${esc(m.name)}</span>
              <span class="m-ver">${esc(m.version || '')}</span>
              <span class="m-state ${isInstalled(m.attr) ? 'ok' : ''}">${isInstalled(m.attr) ? '已安装' : '未安装'}</span>
            </div>`).join('')}</div></div>
        <div class="d-actions">
          ${installedAll
            ? `<button class="btn btn-danger" id="dGroupRemove">${icon('close')} 卸载套装全部</button>`
            : `<button class="btn btn-primary" id="dGroupInstall">${icon('download')} ${remaining.length === members.length ? '一键安装套装' : '安装剩余 ' + remaining.length + ' 个'}</button>`}
          <button class="btn btn-outline" id="dClose2">关闭</button>
          <span class="note">${installedAll ? '套装成员已全部安装' : `已装 ${members.length - remaining.length}/${members.length}`}</span>
        </div>
      </div>
    </div>`;
  dlg.showModal();
  $('#dClose').onclick = () => dlg.close();
  $('#dClose2').onclick = () => dlg.close();
  if (installedAll) {
    $('#dGroupRemove').onclick = () => { dlg.close(); startRemove(members.map(m => m.attr), '卸载 ' + group.name); };
  } else {
    $('#dGroupInstall').onclick = () => { dlg.close(); installGroupById(group.id); };
  }
}

/* ---------------- actions & jobs ---------------- */
function installGroupById(gid) {
  const group = groupById(gid);
  if (!group) return;
  const attrs = group.items.map(itemById).filter(Boolean).filter(m => !isInstalled(m.attr)).map(m => m.attr);
  if (!attrs.length) { toast('套装已全部安装'); return; }
  startInstall(attrs, '安装套装：' + group.name);
}

async function startInstall(attrs, label) {
  try {
    const r = await api('/api/install', { method: 'POST', body: JSON.stringify({ attrs }) });
    trackJob(r.job, label || '安装');
  } catch (e) { toast('无法开始安装：' + e.message, 'err'); }
}
async function startRemove(attrs, label) {
  try {
    const r = await api('/api/remove', { method: 'POST', body: JSON.stringify({ attrs }) });
    trackJob(r.job, label || '卸载');
  } catch (e) { toast('无法开始卸载：' + e.message, 'err'); }
}

function trackJob(jobId, label) {
  state.jobId = jobId;
  state.jobLabel = label;
  const panel = $('#jobPanel');
  panel.hidden = false;
  $('#jobLog').textContent = '';
  $('#jobSteps').innerHTML = '';
  $('#jobTitle').textContent = label + '…';
  $('#jobSpinner').className = 'job-spinner';
  $('#jobBar').style.width = '0%';
  clearInterval(state.pollTimer);
  pollJob();
  state.pollTimer = setInterval(pollJob, 600);
}

async function pollJob() {
  if (!state.jobId) return;
  let j;
  try { j = await api('/api/job/' + state.jobId); }
  catch (e) { clearInterval(state.pollTimer); return; }
  state.job = j;
  const total = j.steps.length || 1;
  const doneN = j.steps.filter(s => s.state === 'done' || s.state === 'skipped').length;
  const runningIdx = j.steps.findIndex(s => s.state === 'running');
  const frac = (doneN + (runningIdx >= 0 && j.status === 'running' ? 0.5 : 0)) / total;
  $('#jobBar').style.width = Math.min(100, Math.round(frac * 100)) + '%';
  const final = ['done', 'partial', 'failed'].includes(j.status);
  $('#jobTitle').textContent = final
    ? (j.status === 'done' ? '全部完成：' : j.status === 'partial' ? '部分完成：' : '失败：') + (state.jobLabel || '')
    : (state.jobLabel || '处理中') + '…';
  const stIcon = { pending: '', running: '…', done: '✓', failed: '✕', skipped: '–' };
  $('#jobSteps').innerHTML = j.steps.map(s => `<li class="${s.state}"><span class="st">${stIcon[s.state] || ''}</span><span>${esc(s.name)}</span></li>`).join('');
  const cur = j.steps.find(s => s.state === 'running') || j.steps[Math.max(0, doneN - 1)] || j.steps[0];
  if (cur && cur.log) {
    const logEl = $('#jobLog');
    const atBottom = logEl.scrollTop + logEl.clientHeight >= logEl.scrollHeight - 20;
    logEl.textContent = cur.log;
    if (atBottom) logEl.scrollTop = logEl.scrollHeight;
  }
  if (final) {
    clearInterval(state.pollTimer);
    $('#jobSpinner').className = 'job-spinner ' + (j.status === 'done' ? 'done' : j.status === 'failed' ? 'fail' : '');
    await refreshInstalled();
    if (j.status === 'done') toast('操作完成', 'ok');
    else if (j.status === 'partial') toast('部分步骤失败，请查看日志', 'err');
    else toast('操作失败，请查看日志', 'err');
    render();
  }
}

/* ---------------- data loading ---------------- */
async function refreshInstalled() {
  try {
    state.installed = await api('/api/installed');
    $('#installedCount').textContent = String(state.installed.attrs.length);
  } catch (e) { /* ignore */ }
}

async function init() {
  $('#brandIcon').innerHTML = icon('store');
  $('#searchIcon').innerHTML = icon('search');
  try {
    const cat = await api('/api/catalog');
    state.catalog = cat;
    state.itemByAttr = {};
    (cat.items || []).forEach(i => { state.itemByAttr[i.attr] = i; });
    await refreshInstalled();
  } catch (e) {
    $('#view').innerHTML = `<div class="empty"><p>无法连接本地服务：${esc(e.message)}</p></div>`;
    return;
  }
  // tabs
  $$('#tabs .tab').forEach(t => t.onclick = () => {
    state.tab = t.dataset.tab;
    state.query = '';
    syncQueryUI();
    setActiveTab();
    state.catFilter = 'all';
    render();
  });
  // search
  const si = $('#searchInput');
  si.addEventListener('input', () => {
    state.query = si.value;
    $('#searchClear').hidden = !state.query;
    render();
  });
  $('#searchClear').onclick = () => { state.query = ''; si.value = ''; $('#searchClear').hidden = true; render(); };
  $('#jobClose').onclick = () => { $('#jobPanel').hidden = true; clearInterval(state.pollTimer); state.jobId = null; };
  $('#detail').addEventListener('click', (e) => { if (e.target.id === 'detail') e.currentTarget.close(); });
  applyHash();
  window.addEventListener('hashchange', applyHash);
  render();
}

function applyHash() {
  const h = decodeURIComponent(location.hash || '').replace(/^#/, '');
  if (!h) return;
  if (h.startsWith('tab=')) {
    state.tab = h.slice(4) || 'home';
    state.query = '';
    syncQueryUI();
    setActiveTab();
    render();
  } else if (h.startsWith('cat=')) {
    state.tab = 'home';
    state.catFilter = h.slice(4) || 'all';
    setActiveTab();
    render();
  } else if (h.startsWith('item=')) {
    openItemDetail(h.slice(5));
  } else if (h.startsWith('group=')) {
    openGroupDetail(h.slice(6));
  }
}

function setActiveTab() { $$('#tabs .tab').forEach(t => t.classList.toggle('active', t.dataset.tab === state.tab)); }
function setTab(tab) { state.tab = tab; state.query = ''; syncQueryUI(); setActiveTab(); render(); }
function syncQueryUI() { $('#searchInput').value = state.query; $('#searchClear').hidden = !state.query; }

document.addEventListener('DOMContentLoaded', init);