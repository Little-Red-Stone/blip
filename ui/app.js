/* CrackWatcher 前端 */
"use strict";

const $ = (s, el = document) => el.querySelector(s);
const $$ = (s, el = document) => [...el.querySelectorAll(s)];
const esc = (s) => String(s ?? "").replace(/[&<>"']/g, c => ({
  "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;"
}[c]));

const state = {
  sites: [],            // [{id,name,color}]
  enabled: [],          // 启用的站点
  appsFilter: "",
  searchTimer: null,
};

/* ---------------- API ---------------- */
async function api(path, body = null) {
  const opt = body ? {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body),
  } : {};
  const r = await fetch(path, opt);
  const data = await r.json().catch(() => ({ error: "响应解析失败" }));
  if (!r.ok || data.error) throw new Error(data.error || `HTTP ${r.status}`);
  return data;
}

/* ---------------- Toast / Modal ---------------- */
function toast(msg, type = "") {
  const el = document.createElement("div");
  el.className = `toast ${type}`;
  el.textContent = msg;
  $("#toast-root").appendChild(el);
  setTimeout(() => { el.style.opacity = "0"; el.style.transition = "opacity .3s"; }, 3600);
  setTimeout(() => el.remove(), 4000);
}

function modal(title, bodyHTML, footHTML = "") {
  closeModal();
  const root = $("#modal-root");
  root.innerHTML = `
    <div class="modal-mask" id="mask">
      <div class="modal">
        <div class="modal-head"><h3>${esc(title)}</h3>
          <button class="modal-x" id="mx">✕</button></div>
        <div class="modal-body" id="mbody">${bodyHTML}</div>
        ${footHTML ? `<div class="modal-foot" id="mfoot">${footHTML}</div>` : ""}
      </div>
    </div>`;
  $("#mx").onclick = closeModal;
  $("#mask").addEventListener("mousedown", e => { if (e.target.id === "mask") closeModal(); });
  return $("#mbody");
}
function closeModal() { $("#modal-root").innerHTML = ""; }

/* ---------------- 小组件 ---------------- */
function avatar(item, name) {
  const letter = esc((name || "?")[0].toUpperCase());
  const img = item && item.icon ? `<img src="${esc(item.icon)}" onerror="this.remove()">` : "";
  return `<div class="avatar">${img}${img ? "" : letter}</div>`;
}

function siteTag(siteId, siteName, color) {
  const s = state.sites.find(x => x.id === siteId) || {};
  return `<span class="site-tag"><span class="cdot" style="background:${esc(color || s.color || "#888")}"></span>${esc(siteName || s.name || siteId)}</span>`;
}

function statusBadge(st) {
  const map = {
    update: ["update", "有更新"], ok: ["ok", "已最新"], error: ["error", "出错"],
    missing: ["missing", "应用缺失"], unbound: ["unbound", "未绑定"],
  };
  const m = map[st] || ["unbound", st || "未知"];
  return `<span class="badge ${m[0]}">${m[1]}</span>`;
}

async function refreshBadge() {
  try {
    const { items } = await api("/api/watchlist");
    const n = items.filter(i => i.status === "update").length;
    const el = $("#updates-badge");
    if (n > 0) { el.hidden = false; el.textContent = `${n} 个应用有更新`; }
    else el.hidden = true;
    return items;
  } catch { return []; }
}

/* ---------------- 页面: 已装应用 ---------------- */
async function pageApps() {
  const v = $("#view");
  v.innerHTML = `<div class="toolbar">
      <input id="app-filter" class="search-input" placeholder="过滤已装应用…">
    </div><div id="apps-list"><div class="empty"><div class="big">⏳</div>正在扫描 /Applications…</div></div>`;
  $("#app-filter").value = state.appsFilter;
  $("#app-filter").oninput = e => { state.appsFilter = e.target.value; renderAppsList(); };

  try {
    const { apps } = await api("/api/apps");
    state.apps = apps;
    renderAppsList();
  } catch (e) { v.innerHTML = `<div class="empty">扫描失败: ${esc(e.message)}</div>`; }
}

function renderAppsList() {
  const box = $("#apps-list");
  if (!box) return;
  const f = state.appsFilter.trim().toLowerCase();
  const apps = (state.apps || []).filter(a => !f || a.name.toLowerCase().includes(f));
  if (!apps.length) { box.innerHTML = `<div class="empty"><div class="big">📭</div>没有匹配的应用</div>`; return; }
  box.innerHTML = `<div class="card">` + apps.map(a => {
    const w = a.watch;
    const badge = w ? statusBadge(w.status) : `<span class="badge unbound">未跟踪</span>`;
    const ver = `<span class="mono">${esc(a.version || "?")}</span>`;
    const latest = w && w.last_version ? `<span>站点版本 <span class="ver">${esc(w.last_version)}</span></span>` : "";
    const actions = w
      ? `<button class="btn small" data-act="check-one" data-id="${w.id}" title="检查这一项的更新">检查</button>
         <button class="btn small primary" data-act="dl-watch" data-id="${w.id}" title="下载最新版 (直链推送 Rayburst, 网盘/短链转浏览器)">下载</button>`
      : `<button class="btn small primary" data-act="add-watch" data-path="${esc(a.path)}" title="绑定到资源站条目, 开始追踪更新">➕ 追踪</button>`;
    return `<div class="row">
      ${avatar(a, a.name)}
      <div class="grow">
        <div class="title">${esc(a.name)} ${badge}</div>
        <div class="sub"><span>本机 ${ver}</span>
          ${w && w.site_id ? siteTag(w.site_id) : ""}
          ${latest}
          ${w && w.cracker ? `<span>破解: ${esc(w.cracker)}</span>` : ""}
          ${w && w.group_match === "diff" ? `<span style="color:var(--orange)">⚠️ ${esc(w.group_note || "新版来自不同破解组")}</span>` : ""}
          ${w && w.last_checked ? `<span>检查于 ${esc(w.last_checked)}</span>` : ""}
        </div>
      </div>
      <div class="actions">
        ${actions}
        <button class="btn small" data-act="reveal" data-path="${esc(a.path)}" title="在 Finder 中显示">📁</button>
      </div>
    </div>`;
  }).join("") + `</div>`;

  bindAppActions(box);
}

function bindAppActions(box) {
  box.onclick = async (e) => {
    const b = e.target.closest("[data-act]");
    if (!b) return;
    const act = b.dataset.act;
    if (act === "reveal") {
      const path = b.dataset.path;
      fetch(`/api/reveal?url=${encodeURIComponent(path)}`).catch(() => {});
      return;
    }
    if (act === "add-watch") {
      const app = (state.apps || []).find(x => x.path === b.dataset.path);
      if (app) openAddWatch(app);
      return;
    }
    if (act === "check-one") {
      b.innerHTML = `<span class="spin">⏳</span>`;
      try {
        await api("/api/check", { ids: [parseInt(b.dataset.id)] });
        toast("检查完成", "ok");
      } catch (err) { toast(err.message, "err"); }
      await pageApps(); await refreshBadge();
      return;
    }
    if (act === "dl-watch") {
      await downloadWatch(parseInt(b.dataset.id), b);
    }
  };
}

async function downloadWatch(wid, btn) {
  if (btn) { btn.disabled = true; btn.textContent = "…"; }
  try {
    const w = (await api("/api/watchlist")).items.find(x => x.id === wid);
    if (!w) throw new Error("追踪项不存在");
    const r = await api("/api/download", {
      watch_id: wid, site_id: w.site_id, site_url: w.site_url,
      app_name: w.app_name,
      version: w.last_version || w.installed_version,  // 目标版本 = 站点最新
      cracker: w.cracker,
    });
    toast(r.message || (r.mode === "rayburst" ? "已推送 Rayburst" : "已在浏览器打开"), r.mode === "failed" ? "err" : "ok");
  } catch (e) { toast(e.message, "err"); }
  if (btn) { btn.disabled = false; btn.textContent = "下载"; }
}

/* ---------------- 追踪弹窗 ---------------- */
function openAddWatch(app) {
  const body = modal(`追踪 · ${esc(app.name)}`, `
    <div class="form-row">
      <label>在四个资源站搜索</label>
      <div style="display:flex; gap:8px">
        <input id="wq" class="form-input" value="${esc(cleanQuery(app.name))}">
        <button class="btn primary" id="wq-go">搜索</button>
      </div>
    </div>
    <div id="wres"><div class="hint">输入名称后点搜索，从结果中选一条绑定。绑定后会记录出处站点与破解人。</div></div>
  `);
  const go = async () => {
    const q = $("#wq", body).value.trim();
    if (!q) return;
    const box = $("#wres", body);
    box.innerHTML = `<div class="hint"><span class="spin">⏳</span> 正在并发搜索 ${state.enabled.length} 个站点…</div>`;
    try {
      const data = await api(`/api/search?q=${encodeURIComponent(q)}`);
      box.innerHTML = data.sites.map(g => groupHTML(g)).join("") || `<div class="hint">无结果</div>`;
      bindPick(box, app);
    } catch (e) { box.innerHTML = `<div class="hint">搜索失败: ${esc(e.message)}</div>`; }
  };
  $("#wq-go", body).onclick = go;
  $("#wq", body).focus();
  $("#wq", body).onkeydown = e => { if (e.key === "Enter") go(); };
}

function cleanQuery(name) {
  return name.replace(/\s*v?\d+(\.\d+)*.*$/, "").replace(/\s*\d{4}\b.*$/, "").trim() || name;
}

function groupHTML(g) {
  const head = `<div class="card-head">
    ${siteTag(g.site, g.site_name, g.site_color)}
    <span>${g.ok ? `${g.results.length} 条结果` : `⚠ ${esc(g.error || "失败")}`}</span>
  </div>`;
  if (!g.ok || !g.results.length) return `<div class="card">${head}</div>`;
  const rows = g.results.slice(0, 8).map(r => `
    <div class="result-row">
      ${avatar(r, r.name)}
      <div class="result-main">
        <div class="result-title">${esc(r.name)} ${r.version ? `<span class="ver">v${esc(r.version)}</span>` : ""}</div>
        <div class="result-meta">
          ${r.date ? `<span>📅 ${esc(r.date)}</span>` : ""}
          ${r.cracker ? `<span>🧩 ${esc(r.cracker)}</span>` : ""}
          ${r.size ? `<span>💾 ${esc(r.size)}</span>` : ""}
          ${r.compat ? `<span> macOS ${esc(r.compat)}</span>` : ""}
          <span class="score">匹配 ${Math.round((r._score || 0) * 100)}%</span>
        </div>
      </div>
      <div class="actions">
        <button class="btn small" data-act="detail" data-site="${g.site}" data-url="${esc(r.url)}">详情</button>
        <button class="btn small primary" data-act="pick"
          data-site="${g.site}" data-url="${esc(r.url)}"
          data-name="${esc(r.name)}" data-version="${esc(r.version || "")}"
          data-cracker="${esc(r.cracker || "")}">绑定</button>
      </div>
    </div>`).join("");
  return `<div class="card">${head}${rows}</div>`;
}

function bindPick(box, app) {
  box.onclick = async (e) => {
    const b = e.target.closest("[data-act]");
    if (!b) return;
    if (b.dataset.act === "detail") {
      openDetail(b.dataset.site, b.dataset.url, b.dataset.name);
      return;
    }
    if (b.dataset.act === "pick") {
      b.disabled = true; b.textContent = "绑定中…";
      try {
        const r = await api("/api/watchlist/add", {
          name: app.name, path: app.path, bundle_id: app.bundle_id,
          version: app.version,
          site_id: b.dataset.site, site_name: b.dataset.name,
          site_url: b.dataset.url, cracker: b.dataset.cracker,
        });
        closeModal();
        toast(`已绑定「${b.dataset.name}」`, "ok");
        await pageApps(); await refreshBadge();
      } catch (err) { toast(err.message, "err"); b.disabled = false; b.textContent = "绑定"; }
    }
  };
}

/* ---------------- 详情弹窗 ---------------- */
async function openDetail(siteId, url, name) {
  const body = modal(`详情 · ${esc(name || url)}`, `<div class="hint"><span class="spin">⏳</span> 正在获取…</div>`);
  try {
    const { detail } = await api(`/api/detail?site=${encodeURIComponent(siteId)}&url=${encodeURIComponent(url)}`);
    const dls = (detail.downloads || []).map(d => {
      const direct = rayburstLike(d.url);
      return `<div class="row" style="padding:8px 0">
        <div class="grow">
          <div class="title" style="font-size:13px">${esc(d.host)}</div>
          <div class="sub mono" style="word-break:break-all">${esc(d.url.slice(0, 90))}</div>
        </div>
        <span class="badge ${direct ? "ok" : "unbound"}">${direct ? "可推送" : "需浏览器"}</span>
        <button class="btn small primary" data-url="${esc(d.url)}">${direct ? "推送" : "打开"}</button>
      </div>`;
    }).join("") || `<div class="hint">该页面未解析到直链（需登录/广告短链），点下方按钮在浏览器打开。</div>`;
    const extra = Object.entries(detail.extra || {}).map(([k, v]) => `<span class="sub-item">${esc(k)}: ${esc(v)}</span>`).join(" ");
    body.innerHTML = `
      <div class="result-meta" style="margin-bottom:12px">
        ${detail.version ? `<span>版本 <span class="ver">v${esc(detail.version)}</span></span>` : ""}
        ${detail.cracker ? `<span>🧩 破解: ${esc(detail.cracker)}</span>` : ""}
        ${detail.date ? `<span>📅 ${esc(detail.date)}</span>` : ""}
        ${extra}
      </div>
      <div class="card">${dls}</div>
      <div style="margin-top:14px; display:flex; gap:8px; justify-content:flex-end">
        <button class="btn" id="d-open-page">🌐 打开页面</button>
        <button class="btn primary" id="d-download">⬇️ 下载</button>
      </div>`;
    $("#d-open-page", body).onclick = async () => {
      const r = await api("/api/open_page", { site_id: siteId, site_url: url, app_name: name });
      toast(r.message, "ok");
    };
    $("#d-download", body).onclick = async () => {
      const r = await api("/api/download", { site_id: siteId, site_url: url, app_name: name });
      toast(r.message, r.mode === "failed" ? "err" : "ok");
    };
    body.onclick = async (e) => {
      const b = e.target.closest("button[data-url]");
      if (!b) return;
      const r = await api("/api/download", { site_id: siteId, site_url: url, link: b.dataset.url, app_name: name });
      toast(r.message, r.mode === "failed" ? "err" : "ok");
    };
  } catch (e) {
    body.innerHTML = `<div class="hint">获取失败: ${esc(e.message)}</div>`;
  }
}

function rayburstLike(url) {
  const l = url.toLowerCase();
  if (l.startsWith("magnet:")) return true;
  if (/\.(dmg|zip|pkg|rar|7z|torrent|iso)([?#]|$)/.test(l) && !l.includes("mediafire.com")) return true;
  if (l.includes("psv4.userapi.com")) return true;
  return false;
}

/* ---------------- 页面: 追踪列表 ---------------- */
async function pageWatch() {
  const v = $("#view");
  const items = await refreshBadge();
  const rows = items.map(w => `
    <div class="row">
      ${avatar(w, w.app_name)}
      <div class="grow">
        <div class="title">${esc(w.app_name)} ${statusBadge(w.status)}</div>
        <div class="sub">
          <span>本机 <span class="mono">${esc(w.installed_version || "?")}</span></span>
          ${w.last_version ? `<span>站点 <span class="ver">v${esc(w.last_version)}</span></span>` : ""}
          ${w.site_id ? siteTag(w.site_id) : ""}
          ${w.cracker ? `<span>破解: ${esc(w.cracker)}</span>` : ""}
          ${w.group_match === "same" ? `<span style="color:var(--green)">✓ 同破解组</span>` : ""}
          ${w.group_match === "diff" ? `<span style="color:var(--orange)">⚠️ ${esc(w.group_note || "新版来自不同破解组")}</span>` : ""}
          ${w.last_checked ? `<span>检查于 ${esc(w.last_checked)}</span>` : ""}
          ${w.error ? `<span style="color:var(--red)">${esc(w.error)}</span>` : ""}
        </div>
      </div>
      <div class="actions">
        <button class="btn small" data-act="check" data-id="${w.id}" title="检查这一项的更新">检查</button>
        ${w.site_id ? `<button class="btn small primary" data-act="dl" data-id="${w.id}" title="下载最新版 (直链推送 Rayburst, 网盘/短链转浏览器)">⬇️ 下载</button>
        <button class="btn small" data-act="open" data-id="${w.id}" title="在浏览器打开出处页面 (不会触发下载)">🌐</button>` : `<button class="btn small primary" data-act="bind" data-id="${w.id}">绑定站点</button>`}
        <button class="btn small" data-act="vh" data-id="${w.id}" title="查看版本历史">🕘</button>
        <button class="btn small danger" data-act="rm" data-id="${w.id}" title="取消追踪 (不影响应用本身)">✕</button>
      </div>
    </div>`).join("");
  v.innerHTML = items.length
    ? `<div class="card">${rows}</div>`
    : `<div class="empty"><div class="big">🎯</div>还没有追踪任何应用<br>
       <span class="hint">到「已装应用」页点 ➕ 追踪，或到「搜索下载」页绑定</span></div>`;

  v.onclick = async (e) => {
    const b = e.target.closest("[data-act]");
    if (!b) return;
    const id = parseInt(b.dataset.id);
    const act = b.dataset.act;
    if (act === "check") {
      b.innerHTML = `<span class="spin">⏳</span>`;
      try { await api("/api/check", { ids: [id] }); } catch (err) { toast(err.message, "err"); }
      pageWatch(); return;
    }
    if (act === "dl") { downloadWatch(id, b); return; }
    if (act === "open") {
      try {
        const w = items.find(x => x.id === id);
        const r = await api("/api/open_page", {
          watch_id: id, site_id: w?.site_id, site_url: w?.site_url,
          app_name: w?.app_name, version: w?.last_version,
        });
        toast(r.message, "ok");
      } catch (err) { toast(err.message, "err"); }
      return;
    }
    if (act === "vh") {
      const { version_history } = await api(`/api/vhistory?id=${id}`).catch(() => ({ version_history: [] }));
      showVHistory(id, version_history || []);
      return;
    }
    if (act === "rm") {
      const name = b.closest(".row").querySelector(".title").textContent.trim();
      const yes = await confirmOnce(`取消追踪「${name}」?`);
      if (!yes) return;
      await api("/api/watchlist/remove", { id });
      pageWatch(); return;
    }
    if (act === "bind") {
      const w = items.find(x => x.id === id);
      if (w) openAddWatch({ name: w.app_name, path: w.app_path, bundle_id: w.bundle_id, version: w.installed_version });
    }
  };
}

let confirmLast = 0;
function confirmOnce(msg) {
  return new Promise(resolve => {
    const body = modal("确认", `<div style="padding:4px 0">${esc(msg)}</div>`,
      `<button class="btn" id="c-no">取消</button><button class="btn danger" id="c-yes">确定</button>`);
    $("#c-no", body.parentElement).onclick = () => { closeModal(); resolve(false); };
    $("#c-yes", body.parentElement).onclick = () => { closeModal(); resolve(true); };
  });
}

async function showVHistory(wid, list) {
  if (!list.length) {
    try {
      const d = await api(`/api/vhistory?id=${wid}`);
      list = d.version_history || [];
    } catch {}
  }
  modal(`版本历史 #${wid}`, list.length
    ? `<div class="card">` + list.map(h => `
        <div class="row"><div class="grow">
          <div class="title"><span class="ver">v${esc(h.version)}</span></div>
          <div class="sub">${h.cracker ? `<span>🧩 ${esc(h.cracker)}</span>` : ""}<span>${esc(h.seen_at)}</span></div>
        </div></div>`).join("") + `</div>`
    : `<div class="hint">暂无记录</div>`);
}

/* ---------------- 页面: 搜索下载 ---------------- */
async function pageSearch() {
  const v = $("#view");
  v.innerHTML = `
    <div class="toolbar">
      <input id="sq" class="search-input" placeholder="同时搜索 ${state.sites.length} 个资源站, 回车确认…">
      <button class="btn primary" id="sq-go">🔍 搜索</button>
      <span id="site-chips" style="display:flex; gap:6px"></span>
    </div>
    <div id="sres"><div class="empty"><div class="big">🔍</div>输入应用名称开始搜索<br>
      <span class="hint">结果支持直接推送 Rayburst 或跳转浏览器下载</span></div></div>`;
  renderChips();
  const go = async () => {
    const q = $("#sq").value.trim();
    if (!q) return;
    const box = $("#sres");
    box.innerHTML = `<div class="empty"><span class="spin" style="font-size:22px">⏳</span> 正在并发搜索…</div>`;
    try {
      const data = await api(`/api/search?q=${encodeURIComponent(q)}`);
      state.lastSearch = data.sites;
      box.innerHTML = data.sites.map(g => searchGroupHTML(g)).join("") || `<div class="hint">无结果</div>`;
      bindSearchActions(box, q);
    } catch (e) { box.innerHTML = `<div class="empty">搜索失败: ${esc(e.message)}</div>`; }
  };
  $("#sq-go").onclick = go;
  $("#sq").onkeydown = e => { if (e.key === "Enter") go(); };
  $("#sq").focus();
}

function renderChips() {
  const box = $("#site-chips");
  if (!box) return;
  box.innerHTML = state.sites.map(s => `
    <span class="chip ${state.enabled.includes(s.id) ? "on" : ""}" data-site="${s.id}">
      <span class="cdot" style="background:${s.color}"></span>${s.name}</span>`).join("");
  $$(".chip", box).forEach(c => c.onclick = () => {
    const id = c.dataset.site;
    const i = state.enabled.indexOf(id);
    if (i >= 0) state.enabled.splice(i, 1); else state.enabled.push(id);
    c.classList.toggle("on");
    api("/api/settings", { enabled_sites: JSON.stringify(state.enabled) }).catch(() => {});
  });
}

function searchGroupHTML(g) {
  const head = `<div class="card-head">
    ${siteTag(g.site, g.site_name, g.site_color)}
    <span>${g.ok ? `${g.results.length} 条结果` : `⚠ ${esc(g.error || "失败")}`}</span>
  </div>`;
  if (!g.ok || !g.results.length) return `<div class="card">${head}</div>`;
  const rows = g.results.slice(0, 8).map((r, i) => `
    <div class="result-row">
      ${avatar(r, r.name)}
      <div class="result-main">
        <div class="result-title">${esc(r.name)} ${r.version ? `<span class="ver">v${esc(r.version)}</span>` : ""}
          ${!r.mac && r.mac === false ? `<span class="badge unbound">非Mac</span>` : ""}</div>
        <div class="result-meta">
          ${r.date ? `<span>📅 ${esc(r.date)}</span>` : ""}
          ${r.cracker ? `<span>🧩 ${esc(r.cracker)}</span>` : ""}
          ${r.size ? `<span>💾 ${esc(r.size)}</span>` : ""}
          ${r.compat ? `<span> macOS ${esc(r.compat)}</span>` : ""}
        </div>
      </div>
      <div class="actions">
        <button class="btn small" data-act="detail" data-site="${g.site}" data-url="${esc(r.url)}" data-name="${esc(r.name)}">详情</button>
        <button class="btn small primary" data-act="dl" data-site="${g.site}" data-url="${esc(r.url)}" data-name="${esc(r.name)}"
          data-version="${esc(r.version || "")}" data-cracker="${esc(r.cracker || "")}">⬇️ 下载</button>
        <button class="btn small" data-act="watch" data-site="${g.site}" data-url="${esc(r.url)}"
          data-name="${esc(r.name)}" data-version="${esc(r.version || "")}" data-cracker="${esc(r.cracker || "")}">🎯 追踪</button>
      </div>
    </div>`).join("");
  return `<div class="card">${head}${rows}</div>`;
}

function bindSearchActions(box, q) {
  box.onclick = async (e) => {
    const b = e.target.closest("[data-act]");
    if (!b) return;
    const act = b.dataset.act;
    if (act === "detail") { openDetail(b.dataset.site, b.dataset.url, b.dataset.name); return; }
    if (act === "dl") {
      b.disabled = true; b.textContent = "…";
      try {
        const r = await api("/api/download", {
          site_id: b.dataset.site, site_url: b.dataset.url,
          app_name: b.dataset.name, version: b.dataset.version, cracker: b.dataset.cracker,
        });
        toast(r.message, r.mode === "failed" ? "err" : "ok");
      } catch (err) { toast(err.message, "err"); }
      b.disabled = false; b.textContent = "⬇️ 下载";
      return;
    }
    if (act === "watch") {
      openBindToApp({
        site_id: b.dataset.site, site_url: b.dataset.url, site_name: b.dataset.name,
        version: b.dataset.version, cracker: b.dataset.cracker,
      });
    }
  };
}

/* 从搜索结果直接追踪: 先选要绑定的本机应用 */
async function openBindToApp(siteInfo) {
  if (!state.apps) { try { state.apps = (await api("/api/apps")).apps; } catch {} }
  const apps = state.apps || [];
  const scored = apps.map(a => ({ a, s: quickScore(a.name, siteInfo.site_name) })).sort((x, y) => y.s - x.s);
  const body = modal(`绑定到本机应用 · ${esc(siteInfo.site_name)}`, `
    <div class="hint" style="margin-bottom:10px">选择要绑定的已装应用（智能排序）。</div>
    <div class="card" id="applist">` + scored.slice(0, 12).map(({ a, s }) => `
      <div class="row" data-path="${esc(a.path)}" style="cursor:pointer">
        ${avatar(null, a.name)}
        <div class="grow">
          <div class="title">${esc(a.name)} <span class="mono">${esc(a.version || "")}</span></div>
        </div>
        <span class="score">匹配 ${Math.round(s * 100)}%</span>
      </div>`).join("") + `</div>`);
  $("#applist", body).onclick = async (e) => {
    const row = e.target.closest("[data-path]");
    if (!row) return;
    const app = apps.find(x => x.path === row.dataset.path);
    try {
      await api("/api/watchlist/add", {
        name: app.name, path: app.path, bundle_id: app.bundle_id, version: app.version,
        site_id: siteInfo.site_id, site_name: siteInfo.site_name,
        site_url: siteInfo.site_url, cracker: siteInfo.cracker,
      });
      closeModal();
      toast(`已追踪 ${app.name} ← ${siteInfo.site_name}`, "ok");
      await refreshBadge();
    } catch (err) { toast(err.message, "err"); }
  };
}

function quickScore(appName, siteName) {
  const norm = s => s.toLowerCase().replace(/\d+/g, " ").split(/\s+/).filter(Boolean);
  const A = new Set(norm(appName)), B = new Set(norm(siteName));
  const inter = [...A].filter(x => B.has(x)).length;
  return inter / Math.max(1, Math.min(A.size, B.size));
}

/* ---------------- 页面: 下载记录 ---------------- */
async function pageHistory() {
  const v = $("#view");
  try {
    const { items } = await api("/api/history");
    v.innerHTML = items.length ? `
      <div class="toolbar"><button class="btn" id="exp">📤 导出 JSON</button>
        <span class="hint">导出到 ~/Library/Application Support/CrackWatcher/export.json</span></div>
      <div class="card">` + items.map(d => `
        <div class="row">
          <div class="grow">
            <div class="title">${esc(d.app_name || "(未知)")} ${d.version ? `<span class="ver">v${esc(d.version)}</span>` : ""}
              <span class="badge ${d.status === "pushed" ? "ok" : d.status === "failed" ? "error" : "unbound"}">${d.status === "pushed" ? "Rayburst" : d.status === "opened" ? "浏览器" : esc(d.status)}</span></div>
            <div class="sub">
              ${d.site_id ? siteTag(d.site_id) : ""}
              ${d.cracker ? `<span>破解: ${esc(d.cracker)}</span>` : ""}
              ${d.site_url ? `<span class="mono">${esc(d.site_url.slice(0, 60))}</span>` : ""}
              <span>${esc(d.created_at)}</span>
            </div>
          </div>
        </div>`).join("") + `</div>`
      : `<div class="empty"><div class="big">🗂️</div>还没有下载记录</div>`;
    $("#exp") && ($("#exp").onclick = async () => {
      const r = await api("/api/export");
      toast(`已导出: ${r.path}`, "ok");
    });
  } catch (e) { v.innerHTML = `<div class="empty">加载失败: ${esc(e.message)}</div>`; }
}

/* ---------------- 页面: 设置 ---------------- */
async function pageSettings() {
  const v = $("#view");
  v.innerHTML = `<div class="hint"><span class="spin">⏳</span> 加载中…</div>`;
  let settings, ld, rb, mb;
  try {
    [settings, ld, rb, mb] = await Promise.all([
      api("/api/settings"), api("/api/launchd/status"), api("/api/rayburst"),
      api("/api/launchd/menubar/status"),
    ]);
  } catch (e) { v.innerHTML = `<div class="empty">加载失败: ${esc(e.message)}</div>`; return; }
  const s = settings.settings;
  const hours = Array.from({ length: 24 }, (_, i) => i);
  v.innerHTML = `
  <div class="settings-grid">
    <div class="set-card">
      <h3>⏰ 定时检测</h3>
      <div class="set-line">
        <span class="lab">每日定时检查 (launchd)</span>
        <label class="toggle"><input type="checkbox" id="ld-on" ${ld.installed ? "checked" : ""}><span class="tk"></span></label>
      </div>
      <div class="set-line">
        <span class="lab">菜单栏常驻 · 开机自启 (不占 Dock)</span>
        <label class="toggle"><input type="checkbox" id="mb-on" ${mb.installed ? "checked" : ""}><span class="tk"></span></label>
      </div>
      <div class="set-line">
        <span class="lab">检查时间</span>
        <select id="ld-hour" class="form-input">${hours.map(h =>
          `<option value="${h}" ${h === parseInt(s.check_hour) ? "selected" : ""}>${String(h).padStart(2, "0")}:00</option>`).join("")}</select>
      </div>
      <div class="set-line">
        <span class="lab">发现更新弹系统通知</span>
        <label class="toggle"><input type="checkbox" id="ntf" ${s.notify === "1" ? "checked" : ""}><span class="tk"></span></label>
      </div>
      <div class="hint">菜单栏进程: dev.xzh.crackwatcher.menubar (RunAtLoad + KeepAlive)<br>
      每日检查任务: dev.xzh.crackwatcher，运行 <span class="kbd">main.py --check --notify</span></div>
    </div>

    <div class="set-card">
      <h3>🌐 资源站</h3>
      ${state.sites.map(x => `
        <div class="set-line">
          <span class="site-tag"><span class="cdot" style="background:${x.color}"></span>${x.name}</span>
          <label class="toggle"><input type="checkbox" data-en="${x.id}" ${state.enabled.includes(x.id) ? "checked" : ""}><span class="tk"></span></label>
        </div>`).join("")}
    </div>

    <div class="set-card">
      <h3>🚀 Rayburst</h3>
      <div class="set-line"><span class="lab">状态</span>
        <span class="badge ${rb.running ? "ok" : "error"}">${rb.running ? "运行中" : "未运行"}</span></div>
      ${rb.conf ? `
      <div class="set-line"><span class="lab">RPC 端口</span><span class="mono">${rb.conf.port}</span></div>
      <div class="set-line"><span class="lab">下载目录</span><span class="mono" style="word-break:break-all">${esc(rb.conf.dir)}</span></div>`
      : `<div class="hint">未找到 Rayburst 配置 (~/Library/Application Support/dev.aninsomniacy.rayburst/engine/aria2.conf)</div>`}
      <div class="hint">直链(magnet/.dmg/.zip 等)推送到 Rayburst；广告短链、网盘页自动转浏览器打开。</div>
    </div>
  </div>`;

  // 绑定事件
  $("#ld-on").onchange = async (e) => {
    if (e.target.checked) {
      const hour = parseInt($("#ld-hour").value);
      const r = await api("/api/launchd/install", { hour });
      toast(r.ok ? `已安装定时任务, 每天 ${String(hour).padStart(2, "0")}:00 检查` : "安装失败", r.ok ? "ok" : "err");
    } else {
      await api("/api/launchd/remove", {});
      toast("已移除定时任务", "ok");
    }
  };
  $("#ld-hour").onchange = async (e) => {
    if ($("#ld-on").checked) {
      const r = await api("/api/launchd/install", { hour: parseInt(e.target.value) });
      toast(r.ok ? `已更新为每天 ${String(e.target.value).padStart(2, "0")}:00` : "更新失败", r.ok ? "ok" : "err");
    } else {
      api("/api/settings", { check_hour: e.target.value }).catch(() => {});
    }
  };
  $("#ntf").onchange = e => api("/api/settings", { notify: e.target.checked ? "1" : "0" });
  $("#mb-on").onchange = async (e) => {
    const r = e.target.checked
      ? await api("/api/launchd/menubar/install", {})
      : await api("/api/launchd/menubar/remove", {});
    toast(r.ok
      ? (e.target.checked ? "菜单栏已常驻, 重启后自动运行" : "已移除菜单栏常驻")
      : "操作失败", r.ok ? "ok" : "err");
  };
  $$("input[data-en]", v).forEach(cb => cb.onchange = () => {
    const set = new Set(state.enabled);
    cb.checked ? set.add(cb.dataset.en) : set.delete(cb.dataset.en);
    state.enabled = [...set];
    api("/api/settings", { enabled_sites: JSON.stringify(state.enabled) }).catch(() => {});
  });
}

/* ---------------- 检查全部 ---------------- */
async function checkAll(btn) {
  const old = btn.innerHTML;
  btn.innerHTML = `<span class="spin">⏳</span> 检查中…`;
  btn.disabled = true;
  try {
    const r = await api("/api/check", {});
    const n = (r.updates || []).length;
    toast(n ? `检查完成: ${n} 个应用有更新` : "检查完成: 全部最新", n ? "" : "ok");
    route(); // 刷新当前页
  } catch (e) { toast(e.message, "err"); }
  btn.innerHTML = old; btn.disabled = false;
}

/* ---------------- 路由 ---------------- */
const PAGES = {
  apps: ["已装应用", pageApps],
  watch: ["追踪列表", pageWatch],
  search: ["搜索下载", pageSearch],
  history: ["下载记录", pageHistory],
  settings: ["设置", pageSettings],
};

function route() {
  const page = (location.hash || "#apps").replace("#", "") || "apps";
  const def = PAGES[page] || PAGES.apps;
  $("#page-title").textContent = def[0];
  $$("#nav a").forEach(a => a.classList.toggle("active", a.dataset.page === page));
  def[1]().catch(e => toast(e.message, "err"));
  refreshBadge();
}

async function init() {
  try {
    const { sites } = await api("/api/sites");
    state.sites = sites;
    const { settings } = await api("/api/settings");
    let en = [];
    try { en = JSON.parse(settings.enabled_sites); } catch {}
    state.enabled = en.filter(x => sites.some(s => s.id === x));
    if (!state.enabled.length) state.enabled = sites.map(s => s.id);
  } catch (e) { toast("初始化失败: " + e.message, "err"); }

  window.addEventListener("hashchange", route);
  $("#nav").addEventListener("click", () => {});
  $("#btn-check-all").onclick = (e) => checkAll(e.currentTarget);

  // Rayburst 状态
  api("/api/rayburst").then(({ running }) => {
    $("#rayburst-dot").classList.toggle("on", !!running);
    $("#rb-text").textContent = running ? "Rayburst 已连接" : "Rayburst 未运行";
  }).catch(() => {});

  route();
}

init();
