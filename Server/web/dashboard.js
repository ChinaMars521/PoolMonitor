"use strict";
const $ = id => document.getElementById(id);
const titles = {home: "运行总览", accounts: "账号状态", usage: "使用统计", requests: "请求明细", status: "服务状态"};
let key = "", summary = null, page = "home", session = 0, loading = false;
const fmt = n => Number(n || 0).toLocaleString("zh-CN");
const short = n => n >= 1e6 ? (n / 1e6).toFixed(2) + "M" : n >= 1000 ? (n / 1000).toFixed(1) + "K" : fmt(n);
const when = t => t ? new Date(t * 1000).toLocaleString("zh-CN", {hour12:false}) : "暂无记录";
const percentage = v => v == null ? "—" : v.remainingPercent + "%";
const state = a => a.disabled ? "off" : a.healthy ? "ok" : "issue";
const health = a => a.disabled ? "已停用" : a.healthy ? "健康" : a.requiresSignIn ? "待授权" : a.quotaBlocked ? "额度受限" : "需处理";
const onOff = v => v ? "已开启" : "已关闭";
const cost = v => v == null ? "未计价" : v > 0 && v < .0001 ? "< $0.0001" : "$" + v.toFixed(v && v < .01 ? 4 : 2);
function el(tag, text, cls) {
  const node = document.createElement(tag);
  if (text != null) node.textContent = text;
  if (cls) node.className = cls;
  return node;
}
function sections(box, pairs) {
  box.replaceChildren(...pairs.map(([k,v]) => {
    const row = el("div");
    row.append(el("dt", k), el("dd", v == null || v === "" ? "—" : v));
    return row;
  }));
}
function list(box, rows, empty) {
  box.replaceChildren(...(rows.length ? rows : [el("p", empty, "empty")]));
}
function button(title, run, cls) {
  const b = el("button", title, cls);
  b.type = "button";
  b.onclick = run;
  return b;
}
async function api(path, body) {
  if (!key) throw Error("请重新连接。");
  const revision = session;
  const options = {method: body ? "POST" : "GET", cache:"no-store", credentials:"omit", redirect:"error",
                   headers:{Authorization:"Bearer " + key}, signal:AbortSignal.timeout(22000)};
  if (body) {
    options.headers["Content-Type"] = "application/json";
    options.body = JSON.stringify(body);
  }
  let response;
  try { response = await fetch("./app/" + path, options); }
  catch { throw Error("连接中断或请求超时，请检查服务和反向代理。"); }
  const result = await response.json().catch(() => null);
  if (revision !== session) throw Error("会话已结束");
  if (!response.ok || !result) {
    if (response.status === 401) {
      logout();
      $("loginError").textContent = "访问密钥无效，请核对应用密钥。";
    }
    const errors = {upstream_auth:"上游管理认证失败，请在服务器核对 CLIProxyAPI 密钥。",
      upstream_unavailable:"无法连接本机 CLIProxyAPI，请检查端口与服务状态。",
      read_only:"当前服务为只读模式。", refresh_unavailable:"此账号当前不能续期，请核对授权状态。",
      upstream_rejected:"CLIProxyAPI 拒绝了请求，请检查版本和状态。"};
    throw Error(errors[result?.error] || "操作未完成，HTTP " + response.status);
  }
  return result;
}
function logout() {
  session++;
  key = "";
  summary = null;
  loading = false;
  page = "home";
  $("dialog").close();
  $("workspace").hidden = true;
  $("login").hidden = false;
  $("refresh").disabled = $("submit").disabled = false;
  for (const id of ["key", "query", "accountQuery", "accountFilter"]) $(id).value = "";
  $("failed").checked = false;
  $("period").value = "today";
  for (const id of ["accountRows","active","records","quotas","totals","trend","provider","features","mode",
                    "usageStats","composition","usageModels","usageAccounts","costNote","requestCount",
                    "stamp","version","notice","events","detailTitle","detail","operations","detailError","loginError","error"]) {
    $(id).replaceChildren();
  }
  $("key").focus();
}
function quotaCard(name, win) {
  const card = el("div", null, "quota"), copy = el("div");
  copy.append(el("h2",name), el("strong",percentage(win)),
    el("small",win ? win.available + " / " + win.total + " 个账号有余量" : "暂无有效观测"));
  if (win?.nextResetAt) {
    const reset = el("div");
    reset.append(el("small", "下次回补 " + new Date(win.nextResetAt * 1000).toLocaleString("zh-CN",
      {month:"numeric",day:"numeric",hour:"2-digit",minute:"2-digit",hour12:false})));
    copy.append(reset);
  }
  const svg = document.createElementNS("http://www.w3.org/2000/svg","svg");
  svg.setAttribute("viewBox","0 0 100 100");
  svg.setAttribute("aria-hidden","true");
  for (const value of [100, win?.remainingPercent || 0]) {
    const c = document.createElementNS(svg.namespaceURI,"circle");
    for (const [k,v] of Object.entries({cx:50,cy:50,r:43,pathLength:100,"stroke-dasharray":value + " 100"})) c.setAttribute(k,v);
    if (value === 0) c.setAttribute("visibility","hidden");
    svg.append(c);
  }
  card.append(copy,svg);
  return card;
}
function activity() {
  const latest = new Map(), now = Date.now();
  const owners = new Map();
  for (const a of summary.accounts) {
    for (const alias of [a.id, a.name, a.email].filter(Boolean)) {
      const k = a.provider + "|" + alias;
      owners.set(k, owners.has(k) && owners.get(k) !== a.id ? null : a.id);
    }
  }
  for (const r of summary.tokens.recentRequests || []) {
    const id = owners.get(r.provider + "|" + r.account);
    if (!r.failed && id && r.tsMs > now - 600000 && r.tsMs <= now) latest.set(id, Math.max(r.tsMs,latest.get(id) || 0));
  }
  const bucket = Math.floor(summary.updatedAt / 600) * 600000;
  for (const a of summary.accounts) {
    if (bucket > now - 600000 && bucket <= now && a.recentRequests?.at(-1)?.success > 0 && !latest.has(a.id)) {
      latest.set(a.id,bucket);
    }
  }
  return summary.accounts.filter(a => state(a) === "ok" && latest.has(a.id)).sort((a,b) => latest.get(b.id)-latest.get(a.id));
}
function accountRow(a) {
  const row = button(null, () => openAccount(a), "row");
  const title = el("span");
  title.append(el("b",a.name),el("small",[a.provider,a.plan].filter(Boolean).join(" · ")));
  const info = el("span",null,"right");
  info.append(el("span",health(a),"chip " + (a.disabled ? "off" : a.healthy ? "" : "bad")),
    el("small","5h " + percentage(a.session) + "　7d " + percentage(a.weekly)));
  row.append(title,info);
  return row;
}
function renderHome() {
  const accounts = summary.accounts, today = summary.tokens.today, active = activity();
  const select = $("provider"), prev = select.value;
  const pools = summary.providerPools || [];
  select.replaceChildren();
  for (const p of pools) select.add(new Option(p.displayName,p.provider));
  select.hidden = !pools.length;
  if (pools.some(p => p.provider === prev)) select.value = prev;
  const wins = pools.find(p => p.provider === select.value)?.groups.flatMap(g => g.windows);
  const find = (id,key) => wins ? wins.find(w => w.id === id) : summary.pool[key];
  $("quotas").replaceChildren(quotaCard("5 小时",find("5h","session")),quotaCard("每周",find("7d","weekly")));
  const tracking = summary.monitor.usage !== "off";
  const tiles = [["健康账号",accounts.filter(a => state(a) === "ok").length + " / " + accounts.length],
    ["近 10 分钟活跃",fmt(active.length)],["今日请求",tracking ? fmt(today.requests) : "—"],
    ["今日 Token",tracking ? short(today.total) : "—"]];
  showTiles("totals",tiles);
  $("activityNote").textContent = "按最近成功记录排序，最多显示 5 个。";
  list($("active"),active.slice(0,5).map(accountRow),"近 10 分钟未观察到成功请求");
  $("usageNote").textContent = tracking ? "输入 " + short(today.input) + " · 输出 " + short(today.output) + " · " + cost(today.estimatedCostUsd) : "用量采集未开启";
  const hours = new Map();
  for (const b of summary.tokens.timeline || []) hours.set(b.bucket,(hours.get(b.bucket) || 0) + b.total);
  levels("trend",[...hours].slice(-8),tracking ? "今日尚无记录" : "可在「服务」中核对采集状态");
}
function showTiles(id, values) {
  $(id).replaceChildren(...values.map(([label,value]) => {
    const tile = el("div"); tile.append(el("small",label),el("strong",value)); return tile;
  }));
}
function levels(id, items, empty) {
  const max = Math.max(1,...items.map(item => item[1]));
  list($(id),items.map(([label,total]) => {
    const row = el("div",null,"level"), progress = el("progress");
    progress.max = max; progress.value = total; progress.setAttribute("aria-label",label + " Token");
    row.append(el("span",label),progress,el("small",short(total)));return row;
  }),empty);
}
function ranking(entry) {
  const name = entry.model || entry.account;
  const row = button(null, () => {
    showDetail(name,[["累计请求",fmt(entry.requests)],["输入",fmt(entry.input)],["缓存读取",fmt(entry.cached)],
      ["输出",fmt(entry.output)],["Token 总量",fmt(entry.total)],["估算费用",cost(entry.estimatedCostUsd)]]);
  },"row");
  const title = el("span"), info = el("span",null,"right");
  title.append(el("b",name),el("small",fmt(entry.requests) + " 次请求"));
  info.append(el("b",short(entry.total) + " Token"),el("small",cost(entry.estimatedCostUsd)));
  row.append(title,info);
  return row;
}
function renderUsage() {
  const stats = summary.tokens, data = stats[$("period").value], enabled = summary.monitor.usage !== "off";
  const ratio = (n, d) => d > 0 ? (Math.min(n/d,1)*100).toFixed(1) + "%" : "—";
  $("period").disabled = !enabled;
  showTiles("usageStats",enabled ? [["请求总数",fmt(data.requests)],["成功率",ratio(data.successRequests,data.requests)],
    ["Token 总量",short(data.total)],["估算费用",cost(data.estimatedCostUsd)]] : []);
  $("costNote").textContent = enabled ? "缓存命中率 " + ratio(data.cached,data.input) + " · 缓存节省 " + cost(data.savedCostUsd) +
    "。缓存已含在输入中。周期只影响上方指标和构成，排行使用累计数据。" +
    (summary.monitor.mode === "demo" ? "" : "最多保留 90 天，未计价记录不计入费用。") : "采集关闭期间无法计算用量和费用。";
  levels("composition",enabled ? [["输入",data.input],["缓存",data.cached],["输出",data.output],["推理",data.reasoning]] : [],"未采集");
  const ranked = entries => [...entries].sort((a,b) => b.total-a.total).map(ranking);
  list($("usageModels"),ranked(stats.byModel),"暂无模型用量");
  list($("usageAccounts"),ranked(stats.byAccount),"暂无账号用量");
}
function renderAccounts() {
  const q = $("accountQuery").value.trim().toLowerCase(), filter = $("accountFilter").value;
  const rows = summary.accounts.filter(a => (!filter || state(a) === filter)
    && [a.name,a.email,a.provider].join(" ").toLowerCase().includes(q));
  list($("accountRows"),rows.map(accountRow),"没有符合条件的账号");
}
function showDetail(title, details) {
  $("detailTitle").textContent = title;
  $("detailError").textContent = "";
  $("operations").replaceChildren();
  sections($("detail"),details);
  $("dialog").showModal();
}
async function openAccount(a) {
  const revision = session;
  const pairs = [["账号",a.name],["平台",a.provider],["状态",health(a)],["5 小时余量",percentage(a.session)],
    ["每周余量",percentage(a.weekly)],["上次刷新",a.lastRefresh ? new Date(a.lastRefresh).toLocaleString("zh-CN") : "暂无记录"]];
  showDetail("账号详情",pairs);
  $("dialog").dataset.account = a.id;
  if (summary.monitor.accountActions) {
    const toggle = a.disabled ? "启用账号" : "停用账号";
    $("operations").append(button(toggle, () => change(a,"toggle",toggle)));
    if (!a.disabled && !a.requiresSignIn && !a.quotaBlocked && a.canRefresh) {
      $("operations").append(button("刷新授权",() => change(a,"refresh","刷新授权")));
    }
  }
  try {
    const data = await api("accounts/detail?id=" + encodeURIComponent(a.id));
    if (revision === session && $("dialog").dataset.account === a.id) {
      sections($("detail"),[...pairs,["可用模型",data.models.join("、") || "暂无记录"]]);
    }
  } catch (e) {
    if (revision === session && $("dialog").dataset.account === a.id) $("detailError").textContent = e.message;
  }
}
async function change(a, action, title) {
  if (!confirm(title + " · " + a.name + "？这会修改服务器状态。")) return;
  const revision = session;
  const buttons = Array.from($("operations").children);
  buttons.forEach(b => b.disabled = true);
  try {
    const payload = {id:a.id};
    if (action === "toggle") payload.disabled = !a.disabled;
    const result = await api("accounts/" + action,payload);
    if (revision !== session) return;
    summary = result.summary;
    if ($("dialog").dataset.account === a.id) $("dialog").close();
    render();
  } catch (e) {
    if (revision === session) $("detailError").textContent = e.message;
  } finally { buttons.forEach(b => b.disabled = false); }
}
function renderRequests() {
  const q = $("query").value.trim().toLowerCase(), failures = $("failed").checked;
  const rows = (summary.tokens.recentRequests || []).filter(r =>
    (!failures || r.failed) && [r.account,r.id,r.model].join(" ").toLowerCase().includes(q)).sort((a,b) => b.tsMs-a.tsMs);
  $("requestCount").textContent = "最近请求 · " + rows.length;
  list($("records"), rows.map(r => {
    const row = button(null,() => {
      showDetail("请求详情",[["状态",r.failed ? "失败" : "成功"],["请求 ID",r.id],["请求时间",when(r.tsMs/1000)],
        ["模型",r.model],["账号",r.account],["输入 / 输出",fmt(r.input) + " / " + fmt(r.output)],["缓存读取",fmt(r.cached)],
        ["Token 总数",fmt(r.total)],["估算费用",cost(r.estimatedCostUsd)]]);
      $("dialog").dataset.account = "";
    },"row");
    const title = el("span"), info = el("span",null,"right");
    title.append(el("b",r.model), el("small",r.account + " · " + when(r.tsMs/1000)));
    info.append(el("span",r.failed ? "失败" : "成功","chip" + (r.failed ? " bad" : "")),el("small",short(r.total) + " Token"));
    row.append(title,info);
    return row;
  }),summary.monitor.usage === "off" ? "当前服务未采集用量" : "没有符合条件的请求");
}
function renderStatus() {
  const m = summary.monitor, renewal = m.renewal || {};
  $("mode").textContent = m.mode === "demo" ? "演示" : "CLIProxyAPI v8";
  sections($("features"),[["账号启停与刷新",m.accountActions ? "允许操作" : "只读"],
    ["官方 OAuth",onOff(m.oauth)],["服务端续期",onOff(m.recovery)],["上次巡检",when(renewal.lastCheck)],
    ["续期尝试 / 确认恢复",m.recovery ? fmt(renewal.attempts) + " / " + fmt(renewal.recovered) : "—"],
    ["用量来源",({off:"未采集",demo:"合成数据",queue:"独占队列"})[m.usage]],
    ["上次采集",when(m.lastCollection)],["跳过的记录",fmt(m.skippedRecords)],["跳过的账号",fmt(summary.skippedAccounts)],
    ["费用估算",m.mode === "demo" ? "示例金额" : m.pricesConfigured ? "按配置的单价" : "未配置单价"],
    ["显示邮箱",onOff(m.emailVisible)],["管理代理地址",new URL(".",location.href).href]]);
}
async function events() {
  const revision = session;
  try {
    const data = await api("logs?limit=250");
    if (revision !== session) return;
    list($("events"),data.lines.slice().reverse().map(line => el("p",line)),"暂无事件");
  } catch (e) { if (revision === session) $("events").textContent = e.message; }
}
function render() {
  if (!summary) return;
  $("stamp").textContent = "更新于 " + when(summary.updatedAt);
  $("version").textContent = summary.monitor.mode === "demo" ? "示例数据" : "CLIProxyAPI · " + summary.server.version;
  $("notice").hidden = false;
  if (summary.monitor.mode === "demo") $("notice").textContent = "只读演示 · 页面使用虚构账号和请求，未连接真实服务器。";
  else if (summary.monitor.usage === "off") $("notice").textContent = "用量采集未开启。账号健康和已有的额度观测仍可查看。";
  else if (!summary.monitor.lastCollection || Date.now()/1000 - summary.monitor.lastCollection > 60)
    $("notice").textContent = "采集尚未就绪或已延迟，请查看服务事件。";
  else $("notice").hidden = true;
  ({home:renderHome,accounts:renderAccounts,usage:renderUsage,requests:renderRequests,status:renderStatus})[page]();
}
function go(next) {
  page = next;
  $("title").textContent = titles[next];
  for (const item of document.querySelectorAll("nav button")) {
    if (item.dataset.page === next) item.setAttribute("aria-current","page");
    else item.removeAttribute("aria-current");
  }
  for (const section of document.querySelectorAll(".page")) section.hidden = section.id !== next;
  render();
  if (next === "status") events();
  window.scrollTo(0,0);
}
async function refresh(fresh=true) {
  if (loading || !key) return;
  const revision = session;
  loading = true;
  $("refresh").disabled = $("submit").disabled = true;
  try {
    const data = await api("summary" + (fresh ? "?fresh=1" : ""));
    if (revision !== session) return;
    const entering = !summary;
    summary = data;
    $("error").textContent = $("loginError").textContent = $("key").value = "";
    $("login").hidden = true;
    $("workspace").hidden = false;
    if (entering) go("home");
    else { render(); if (page === "status") events(); }
  } catch (e) {
    if (revision === session) {
      if (!summary) key = "";
      $(summary ? "error" : "loginError").textContent = e.message;
    }
  } finally {
    if (revision === session) {
      loading = false;
      $("refresh").disabled = $("submit").disabled = false;
    }
  }
}
$("connect").addEventListener("submit", e => {
  e.preventDefault();
  if (loading) return;
  key = $("key").value.trim();
  $("key").value = "";
  if (key) refresh();
});
$("refresh").onclick = () => refresh();
$("leave").onclick = logout;
$("close").onclick = () => $("dialog").close();
$("dialog").onclose = () => { $("dialog").dataset.account = ""; };
$("logs").onclick = events;
$("provider").onchange = renderHome;
$("period").onchange = renderUsage;
$("query").oninput = $("failed").onchange = renderRequests;
$("accountQuery").oninput = $("accountFilter").onchange = renderAccounts;
for (const b of document.querySelectorAll("[data-page],[data-go]")) b.onclick = () => go(b.dataset.page || b.dataset.go);
window.addEventListener("pagehide",logout);
setInterval(() => { if (summary && !document.hidden && !$("dialog").open) refresh(false); },30000);
