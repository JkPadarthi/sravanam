/* Sravanam — web client (vanilla JS, no build step). */
"use strict";

/* ============================================================ utilities */
const $ = (s, el = document) => el.querySelector(s);
const $$ = (s, el = document) => [...el.querySelectorAll(s)];

const store = {
  get(k, d = null) { try { const v = localStorage.getItem("sravanam_" + k); return v === null ? d : JSON.parse(v); } catch { return d; } },
  set(k, v) { try { localStorage.setItem("sravanam_" + k, JSON.stringify(v)); } catch { /* private mode */ } },
  del(k) { try { localStorage.removeItem("sravanam_" + k); } catch { /* ignore */ } },
};

const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) =>
  ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
const human = (s) => String(s || "").replace(/_/g, " ").trim();
const icon = (name, cls = "i") => `<svg class="${cls}" aria-hidden="true"><use href="#i-${name}"/></svg>`;

function fmtDur(s) {
  s = Math.round(s || 0);
  if (!s) return "";
  const h = Math.floor(s / 3600), m = Math.round((s % 3600) / 60);
  return h ? `${h}h ${m}m` : `${Math.max(1, m)}m`;
}
function fmtClock(s) {
  s = Math.max(0, Math.floor(s || 0));
  const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), sec = String(s % 60).padStart(2, "0");
  return h ? `${h}:${String(m).padStart(2, "0")}:${sec}` : `${m}:${sec}`;
}
function fmtDate(d) {
  try { return new Date(d).toLocaleDateString("en-IN", { day: "numeric", month: "short", year: "numeric" }); } catch { return ""; }
}
const plural = (n, w) => `${n} ${w}${n === 1 || w.endsWith("s") ? "" : "s"}`;

function toast(msg, kind = "") {
  const el = document.createElement("div");
  el.className = "toast " + kind;
  el.textContent = msg;
  $("#toasts").append(el);
  setTimeout(() => el.remove(), 3200);
}

/* deterministic generated covers */
const PALETTE = [
  ["#9a4517", "#2a1108"], ["#8a2433", "#25090f"], ["#33548a", "#0e1626"], ["#2f7464", "#0b201c"],
  ["#7c5717", "#1f1406"], ["#653279", "#1a0d21"], ["#4b6c2c", "#121c0c"], ["#a0521f", "#3a1208"],
];
function hash(s) { let h = 2166136261; for (const c of String(s)) { h ^= c.codePointAt(0); h = Math.imul(h, 16777619); } return h >>> 0; }
function initials(title) {
  const w = human(title).split(/\s+/).filter((x) => /^[\p{L}]/u.test(x));
  return (w.slice(0, 2).map((x) => [...x][0]).join("") || "॰").toUpperCase();
}
function cover(series, cls = "") {
  const [c1, c2] = PALETTE[hash(series.title + series.category) % PALETTE.length];
  return `<span class="cover ${cls}" style="--c1:${c1};--c2:${c2}" aria-hidden="true">
    <span class="cover-glyph">${esc(initials(series.title))}</span>
    <span class="cover-cat">${esc(human(series.category))}</span></span>`;
}

/* ============================================================ API */
const state = {
  token: store.get("token", ""),
  me: null,
  catalog: [],               // SeriesOut[]
  seriesById: new Map(),     // id -> SeriesOut
  details: new Map(),        // series id -> {series, items}
  items: new Map(),          // item id -> ItemOut
  progress: new Map(),       // item id -> {position_s, updated_at, item, series_title}
};

function errText(data, fallback = "Something went wrong") {
  const d = data && data.detail;
  if (typeof d === "string") return d;
  if (Array.isArray(d) && d.length) {
    return d.map((e) => {
      const f = Array.isArray(e.loc) ? e.loc[e.loc.length - 1] : "";
      const name = typeof f === "string" && f !== "body" ? f[0].toUpperCase() + f.slice(1) + ": " : "";
      return name + String(e.msg || "").replace(/^Value error, /, "");
    }).join(" · ");
  }
  return fallback;
}

async function api(path, { method = "GET", json, keepalive = false } = {}) {
  const headers = {};
  if (state.token) headers.Authorization = "Bearer " + state.token;
  let body;
  if (json !== undefined) { headers["Content-Type"] = "application/json"; body = JSON.stringify(json); }
  let r;
  try { r = await fetch(path, { method, headers, body, keepalive }); }
  catch { return { ok: false, status: 0, data: { detail: "Can't reach Sravanam — check your connection." } }; }
  const data = await r.json().catch(() => ({}));
  if (r.status === 401 && state.token && !path.startsWith("/auth/login")) {
    signOut();
    toast("Your session ended — please sign in again.");
  }
  return { ok: r.ok, status: r.status, data };
}

async function loadCatalog() {
  const { ok, data } = await api("/catalog/series");
  if (!ok) return;
  state.catalog = data;
  state.seriesById = new Map(data.map((s) => [s.id, s]));
}
async function loadProgress() {
  const { ok, data } = await api("/progress");
  if (!ok) return;
  state.progress = new Map(data.map((p) => [p.item_id, p]));
  for (const p of data) state.items.set(p.item.id, p.item);
}
async function getSeries(id, fresh = false) {
  if (!fresh && state.details.has(id)) return state.details.get(id);
  const { ok, data } = await api(`/catalog/series/${id}`);
  if (!ok) return null;
  state.details.set(id, data);
  for (const it of data.items) state.items.set(it.id, it);
  return data;
}
async function getItem(id) {
  if (state.items.has(id)) return state.items.get(id);
  const { ok, data } = await api(`/catalog/items/${id}`);
  if (!ok) return null;
  state.items.set(id, data);
  return data;
}

const isFinished = (p) => p.item && p.item.duration_s && p.position_s >= p.item.duration_s - 30;
const resumeList = () => [...state.progress.values()]
  .filter((p) => p.position_s > 5 && !isFinished(p))
  .sort((a, b) => new Date(b.updated_at) - new Date(a.updated_at));

/* ============================================================ auth */
let registerMode = false;
function setAuthMode(reg) {
  registerMode = reg;
  $("#tabLogin").setAttribute("aria-selected", String(!reg));
  $("#tabRegister").setAttribute("aria-selected", String(reg));
  $("#nameField").hidden = !reg;
  $("#pwHint").hidden = !reg;
  $("#fPassword").autocomplete = reg ? "new-password" : "current-password";
  $("#authSubmit").textContent = reg ? "Create account" : "Sign in";
  $("#authError").hidden = true;
}
function showAuth() {
  $("#auth").hidden = false;
  $("#app").hidden = true;
  $("#tabbar").hidden = true;
  $("#player").hidden = true;
  document.body.classList.remove("has-player");
}
async function submitAuth(e) {
  e.preventDefault();
  const err = $("#authError");
  const name = $("#fName").value.trim(), email = $("#fEmail").value.trim(), password = $("#fPassword").value;
  const fail = (m) => { err.textContent = m; err.hidden = false; };
  if (registerMode && !name) return fail("Please enter your name.");
  if (!email || !password) return fail("Email and password are required.");
  if (registerMode && password.length < 8) return fail("Password must be at least 8 characters.");
  const btn = $("#authSubmit");
  btn.disabled = true;
  const { ok, data } = await api(registerMode ? "/auth/register" : "/auth/login", {
    method: "POST", json: registerMode ? { name, email, password } : { email, password },
  });
  btn.disabled = false;
  if (!ok) return fail(errText(data));
  state.token = data.access_token;
  store.set("token", state.token);
  $("#fPassword").value = "";
  await enterApp();
}
function signOut() {
  saveProgress(true);
  audio.pause();
  audio.removeAttribute("src");
  P.item = null;
  state.token = ""; state.me = null;
  state.progress.clear();
  store.del("token"); store.del("last");
  collapsePlayer();
  showAuth();
}

async function enterApp() {
  const { ok, data } = await api("/auth/me");
  if (!ok) { if (state.token) signOut(); else showAuth(); return; }
  state.me = data;
  $("#auth").hidden = true;
  $("#app").hidden = false;
  $("#tabbar").hidden = false;
  const label = data.name || data.email;
  $("#meName").textContent = label;
  $("#meEmail").textContent = data.email;
  $("#meAvatar").textContent = [...label][0].toUpperCase();
  $("#adminLink").hidden = $("#adminTab").hidden = !data.is_admin;
  $("#view").innerHTML = `<div class="skeleton" style="height:220px"></div>`;
  await Promise.all([loadCatalog(), loadProgress()]);
  route();
  restoreLast();
}

/* ============================================================ router */
let renderSeq = 0;
function parseHash() {
  const raw = location.hash.replace(/^#\/?/, "");
  const [path, qs = ""] = raw.split("?");
  const parts = path.split("/").filter(Boolean);
  return { name: parts[0] || "home", id: parts[1] ? Number(parts[1]) : null, params: new URLSearchParams(qs) };
}
function route() {
  if (!state.me) return;
  const r = parseHash();
  const seq = ++renderSeq;
  const navName = r.name === "series" ? "library" : r.name;
  $$("[data-route]").forEach((a) =>
    a.dataset.route === navName ? a.setAttribute("aria-current", "page") : a.removeAttribute("aria-current"));
  collapsePlayer();
  const views = { home: viewHome, library: viewLibrary, series: viewSeries, requests: viewRequests, admin: viewAdmin };
  (views[r.name] || viewHome)(r, seq);
  window.scrollTo(0, 0);
}
const stale = (seq) => seq !== renderSeq;
function setView(html, title) {
  $("#view").innerHTML = html;
  document.title = title ? `${title} · Sravanam` : "Sravanam — Telugu Pravachanam";
  markPlaying();
}

/* ============================================================ views */
function seriesCard(s) {
  return `<a class="card" href="#/series/${s.id}">
    ${cover(s)}
    <span><span class="card-title">${esc(s.title)}</span>
    <span class="card-meta">${plural(s.item_count, "episode")}${s.duration_s ? " · " + fmtDur(s.duration_s) : ""}</span></span></a>`;
}
function groupByCategory(list) {
  const g = new Map();
  for (const s of list) { if (!g.has(s.category)) g.set(s.category, []); g.get(s.category).push(s); }
  return g;
}
function resumeCard(p) {
  const s = state.seriesById.get(p.item.series_id) || { title: p.series_title, category: "" };
  const pct = p.item.duration_s ? Math.min(100, (p.position_s / p.item.duration_s) * 100) : 0;
  const left = p.item.duration_s ? fmtDur(p.item.duration_s - p.position_s) + " left" : "";
  return `<button type="button" class="resume" data-play="${p.item.id}">
    ${cover(s, "cover-sm")}
    <span class="resume-body">
      <span class="resume-title">${esc(p.item.title)}</span>
      <span class="resume-sub">${esc(p.series_title)}${left ? " · " + left : ""}</span>
      <span class="meter"><i style="width:${pct.toFixed(1)}%"></i></span>
    </span>
    <span class="resume-play">${icon("play")}</span></button>`;
}

function viewHome(_r, seq) {
  const first = (state.me.name || "").split(/\s+/)[0];
  const episodes = state.catalog.reduce((a, s) => a + s.item_count, 0);
  const hours = Math.round(state.catalog.reduce((a, s) => a + (s.duration_s || 0), 0) / 3600);
  const resume = resumeList();
  const groups = groupByCategory(state.catalog);
  const top = resume[0];

  let html = `<section class="hero">
    <div class="hero-kicker">నమస్కారం${first ? ", " + esc(first) : ""}</div>
    <h1>What would you like to hear today?</h1>
    <p>Ad-free pravachanam that remembers where you stopped, on every device.</p>
    <div class="hero-stats">
      <div><b>${state.catalog.length}</b><span>series</span></div>
      <div><b>${episodes}</b><span>episodes</span></div>
      <div><b>${hours}</b><span>hours of listening</span></div>
    </div>
    ${top
      ? `<button type="button" class="btn btn-primary" data-play="${top.item.id}">${icon("play")} Resume ${esc(top.item.title)}</button>`
      : `<a class="btn btn-primary" href="#/library">${icon("library")} Browse the library</a>`}
  </section>`;

  if (resume.length) {
    html += `<section class="section"><div class="section-head"><h2>Continue listening</h2></div>
      <div class="resume-row">${resume.slice(0, 12).map(resumeCard).join("")}</div></section>`;
  }
  if (groups.size > 1) {
    html += `<section class="section"><div class="section-head"><h2>Collections</h2><a href="#/library">See all</a></div>
      <div class="collections">${[...groups].map(([cat, list]) => {
        const n = list.reduce((a, s) => a + s.item_count, 0);
        return `<a class="collection" href="#/library?cat=${encodeURIComponent(cat)}">
          ${cover({ title: human(cat), category: cat }, "cover-sm")}
          <span><b>${esc(human(cat))}</b><span>${plural(list.length, "series")} · ${plural(n, "episode")}</span></span></a>`;
      }).join("")}</div></section>`;
  }
  for (const [cat, list] of groups) {
    html += `<section class="section"><div class="section-head"><h2>${esc(human(cat))}</h2>
      <a href="#/library?cat=${encodeURIComponent(cat)}">See all</a></div>
      <div class="shelf">${list.map(seriesCard).join("")}</div></section>`;
  }
  if (!state.catalog.length) {
    html += `<div class="empty"><b>The library is empty</b>Nothing has been ingested yet.</div>`;
  }
  if (!stale(seq)) setView(html);
}

function viewLibrary(r) {
  const cats = [...groupByCategory(state.catalog).keys()];
  let cat = r.params.get("cat") || "";
  if (cat && !cats.includes(cat)) cat = "";
  let q = r.params.get("q") || "";
  const episodes = state.catalog.reduce((a, s) => a + s.item_count, 0);

  setView(`<div class="page-head"><div><h1>Library</h1>
      <p>${plural(state.catalog.length, "series")} · ${plural(episodes, "episode")}</p></div></div>
    <div class="lib-tools">
      <label class="search-box">${icon("search")}<input id="libSearch" type="search" placeholder="Search series, speakers, collections…" value="${esc(q)}" aria-label="Search the library" /></label>
      <div class="chips" role="group" aria-label="Collection">
        <button type="button" class="chip" data-cat="" aria-pressed="${!cat}">All</button>
        ${cats.map((c) => `<button type="button" class="chip" data-cat="${esc(c)}" aria-pressed="${c === cat}">${esc(human(c))}</button>`).join("")}
      </div>
    </div>
    <div id="libList"></div>`, "Library");

  const draw = () => {
    const needle = q.trim().toLowerCase();
    const list = state.catalog.filter((s) =>
      (!cat || s.category === cat) &&
      (!needle || `${s.title} ${s.speaker} ${human(s.category)}`.toLowerCase().includes(needle)));
    const groups = groupByCategory(list);
    $("#libList").innerHTML = list.length
      ? [...groups].map(([c, l]) => (cat ? "" : `<div class="cat-label">${esc(human(c))}</div>`) +
          `<div class="grid">${l.map(seriesCard).join("")}</div>`).join("")
      : `<div class="empty"><b>No matches</b>Try a different word — or <a href="#/requests" style="color:var(--accent)">request it</a>.</div>`;
  };
  const sync = () => {
    const p = new URLSearchParams();
    if (cat) p.set("cat", cat);
    if (q) p.set("q", q);
    history.replaceState(null, "", "#/library" + (p.toString() ? "?" + p : ""));
  };
  let t;
  $("#libSearch").addEventListener("input", (e) => {
    q = e.target.value;
    clearTimeout(t);
    t = setTimeout(() => { draw(); sync(); }, 120);
  });
  $$(".chip[data-cat]").forEach((b) => b.addEventListener("click", () => {
    cat = b.dataset.cat;
    $$(".chip[data-cat]").forEach((x) => x.setAttribute("aria-pressed", String(x === b)));
    draw(); sync();
  }));
  draw();
}

async function viewSeries(r, seq) {
  if (!state.details.has(r.id)) setView(`<div class="skeleton" style="height:260px"></div>`);
  const d = await getSeries(r.id);
  if (stale(seq)) return;
  if (!d) { setView(`<div class="empty"><b>Series not found</b><a href="#/library" style="color:var(--accent)">Back to the library</a></div>`); return; }
  const { series: s, items } = d;

  const inSeries = items.map((it) => state.progress.get(it.id)).filter(Boolean)
    .sort((a, b) => new Date(b.updated_at) - new Date(a.updated_at));
  const last = inSeries[0];
  let target = items[0], label = "Play from the start";
  if (last) {
    const idx = items.findIndex((it) => it.id === last.item_id);
    if (isFinished(last) && items[idx + 1]) { target = items[idx + 1]; label = `Play episode ${items[idx + 1].index_no || idx + 2}`; }
    else { target = items[idx]; label = `Resume episode ${items[idx].index_no || idx + 1}`; }
  }
  const started = inSeries.length;

  setView(`<a class="back" href="#/library?cat=${encodeURIComponent(s.category)}">${icon("left")} ${esc(human(s.category)) || "Library"}</a>
    <section class="series-hero">
      ${cover(s)}
      <div>
        <div class="series-kicker">${esc(human(s.category))}</div>
        <h1>${esc(s.title)}</h1>
        <div class="series-meta">${esc(s.speaker)} · ${plural(items.length, "episode")} · ${fmtDur(s.duration_s)}</div>
        ${s.description ? `<p class="muted" style="margin-top:10px;max-width:60ch">${esc(s.description)}</p>` : ""}
        <div class="series-actions">
          ${target ? `<button type="button" class="btn btn-primary" data-play="${target.id}">${icon("play")} ${esc(label)}</button>` : ""}
        </div>
        ${started ? `<div class="series-progress">Started ${started} of ${items.length} episodes
          <div class="meter"><i style="width:${(started / items.length * 100).toFixed(1)}%"></i></div></div>` : ""}
      </div>
    </section>
    <div class="episodes">${items.map((it, ix) => {
      const p = state.progress.get(it.id);
      const done = p && isFinished(p);
      const pct = p && it.duration_s ? Math.min(100, (p.position_s / it.duration_s) * 100) : 0;
      const sub = p && !done
        ? `<span class="meter"><i style="width:${pct.toFixed(1)}%"></i></span><span>${fmtDur(it.duration_s - p.position_s)} left</span>`
        : done ? `<span>${icon("check", "i")}</span><span>Finished</span>` : "";
      return `<button type="button" class="ep${done ? " done" : ""}" data-play="${it.id}" data-ep="${it.id}">
        <span class="ep-num" data-num="${it.index_no || ix + 1}">${it.index_no || ix + 1}</span>
        <span class="ep-main"><span class="ep-title">${esc(it.title)}</span>${sub ? `<span class="ep-sub">${sub}</span>` : ""}</span>
        <span class="ep-dur">${fmtDur(it.duration_s)}</span></button>`;
    }).join("")}</div>`, s.title);
}

async function viewRequests(_r, seq) {
  const { data } = await api("/requests/mine");
  if (stale(seq)) return;
  const mine = Array.isArray(data) ? data : [];
  setView(`<div class="page-head"><div><h1>Requests</h1>
      <p>Missing a discourse you love? Ask, and it may join the library.</p></div></div>
    <div class="two-col">
      <section class="panel">
        <h2>Request a discourse</h2>
        <p>Name the book, parvam or series — add the speaker or a link if you have one.</p>
        <form id="reqForm" class="form">
          <label class="field"><span>What should we add?</span>
            <input id="reqTitle" maxlength="300" required placeholder="e.g. Srimad Bhagavatam — Dasama Skandham" /></label>
          <label class="field"><span>Notes <small class="hint">optional</small></span>
            <textarea id="reqNotes" maxlength="4000" placeholder="Speaker, YouTube playlist, anything that helps"></textarea></label>
          <button type="submit" class="btn btn-primary">Send request</button>
        </form>
      </section>
      <section>
        <div class="section-head"><h2>Your requests</h2></div>
        ${mine.length ? `<div class="req-list">${mine.map((r) => `
          <div class="req">
            <div class="req-main">
              <div class="req-title">${esc(r.title)}</div>
              ${r.notes ? `<div class="req-notes">${esc(r.notes)}</div>` : ""}
              <div class="req-date">${fmtDate(r.created_at)}</div>
            </div>
            <div class="req-side">
              <span class="badge ${esc(r.status)}">${esc(r.status)}</span>
              ${r.resolved_item_id ? `<button type="button" class="btn btn-sm" data-play="${r.resolved_item_id}">${icon("play")} Listen</button>` : ""}
            </div>
          </div>`).join("")}</div>`
          : `<div class="empty"><b>No requests yet</b>Your requests and their status will show here.</div>`}
      </section>
    </div>`, "Requests");

  $("#reqForm").addEventListener("submit", async (e) => {
    e.preventDefault();
    const title = $("#reqTitle").value.trim();
    if (!title) { $("#reqTitle").focus(); return; }
    const btn = e.submitter || $("#reqForm button");
    btn.disabled = true;
    const res = await api("/requests", { method: "POST", json: { title, notes: $("#reqNotes").value.trim() } });
    btn.disabled = false;
    if (!res.ok) { toast(errText(res.data, "Could not send — try again."), "err"); return; }
    toast("Thank you — your request is in the queue.");
    route();
  });
}

async function viewAdmin(_r, seq) {
  if (!state.me.is_admin) { setView(`<div class="empty"><b>Admins only</b></div>`); return; }
  const [sum, reqs] = await Promise.all([api("/admin/summary"), api("/admin/requests")]);
  if (stale(seq)) return;
  const s = sum.data || {};
  const list = Array.isArray(reqs.data) ? reqs.data : [];
  const statuses = ["open", "accepted", "added", "declined"];
  setView(`<div class="page-head"><div><h1>Admin</h1><p>Catalogue health and the request queue.</p></div></div>
    <div class="stats">
      <div class="stat hl"><b>${s.open_requests ?? "–"}</b><span>Open requests</span></div>
      <div class="stat"><b>${s.users ?? "–"}</b><span>Listeners</span></div>
      <div class="stat"><b>${s.series ?? "–"}</b><span>Series</span></div>
      <div class="stat"><b>${s.items ?? "–"}</b><span>Episodes</span></div>
      <div class="stat"><b>${s.speakers ?? "–"}</b><span>Speakers</span></div>
      <div class="stat"><b>${s.downloads ?? "–"}</b><span>Downloads</span></div>
    </div>
    <section class="section panel">
      <h2>Media archive</h2>
      <p>Re-scan the mounted archive. Safe to run any time — existing items are updated in place.</p>
      <button type="button" class="btn" id="ingestBtn">${icon("refresh")} Re-scan catalogue</button>
      <div id="ingestResult" class="ingest-result" hidden></div>
    </section>
    <section class="section">
      <div class="section-head"><h2>Request queue</h2><span class="muted">${plural(list.length, "request")}</span></div>
      ${list.length ? `<div class="req-list">${list.map((r) => `
        <div class="req admin-req" data-rid="${r.id}">
          <div class="req-main">
            <div class="req-title">#${r.id} · ${esc(r.title)}</div>
            ${r.notes ? `<div class="req-notes">${esc(r.notes)}</div>` : ""}
            <div class="req-date">${esc(r.requester)} · ${fmtDate(r.created_at)}</div>
          </div>
          <div class="admin-ctl">
            <span class="badge ${esc(r.status)}">${esc(r.status)}</span>
            <select aria-label="Status for request ${r.id}">${statuses.map((x) => `<option value="${x}"${x === r.status ? " selected" : ""}>${x}</option>`).join("")}</select>
            <input type="number" min="1" inputmode="numeric" placeholder="Item #" aria-label="Resolved item id" value="${r.resolved_item_id ?? ""}" />
            <button type="button" class="btn btn-sm">Save</button>
          </div>
        </div>`).join("")}</div>`
        : `<div class="empty"><b>Queue is empty</b>No one has asked for anything yet.</div>`}
    </section>`, "Admin");

  $("#ingestBtn").addEventListener("click", async (e) => {
    const btn = e.currentTarget, out = $("#ingestResult");
    btn.disabled = true; btn.lastChild.textContent = " Scanning…";
    const res = await api("/admin/ingest", { method: "POST" });
    btn.disabled = false; btn.lastChild.textContent = " Re-scan catalogue";
    out.hidden = false;
    if (!res.ok) { out.textContent = errText(res.data, "Ingest failed."); out.style.color = "var(--danger)"; return; }
    const d = res.data;
    out.style.color = "";
    out.textContent = `${d.created} new, ${d.updated} updated, ${d.series_created} new series` +
      (d.missing ? ` · ${d.missing} catalogue items have no file on disk` : "");
    state.details.clear();
    await loadCatalog();
  });
  $$(".admin-req").forEach((row) => {
    $("button", row).addEventListener("click", async () => {
      const status = $("select", row).value;
      const raw = $("input", row).value.trim();
      const json = { status };
      if (raw) json.resolved_item_id = Number(raw);
      const res = await api(`/admin/requests/${row.dataset.rid}`, { method: "PATCH", json });
      if (!res.ok) { toast(errText(res.data), "err"); return; }
      toast(`Request #${row.dataset.rid} → ${status}`);
      route();
    });
  });
}

/* ============================================================ player */
const audio = $("#audio");
const SPEEDS = [0.75, 1, 1.25, 1.5, 1.75, 2];
const SLEEP = [0, 15, 30, 45, 60, "end"];
const P = {
  item: null, series: null, queue: [], idx: -1,
  speed: store.get("speed", 1), sleep: 0, sleepTimer: null, sleepUntil: 0,
  dragging: false, retried: false, lastSaved: 0, pendingSeek: null,
};
const narrow = window.matchMedia("(max-width: 860px)");

async function loadItem(id, { autoplay = true } = {}) {
  if (P.item && P.item.id === id) { if (autoplay) togglePlay(true); return; }
  const it = await getItem(id);
  if (!it) { toast("That episode is no longer available.", "err"); return; }
  const d = await getSeries(it.series_id);
  if (P.item) saveProgress(true);

  P.item = it;
  P.series = d ? d.series : state.seriesById.get(it.series_id) || null;
  P.queue = d ? d.items : [it];
  P.idx = P.queue.findIndex((x) => x.id === it.id);
  P.retried = false;

  const s = P.series || { title: "", category: "" };
  $("#plTitle").textContent = it.title;
  $("#plSub").textContent = [s.title, s.speaker].filter(Boolean).join(" · ");
  $("#plCover").outerHTML = cover(s, "cover-sm").replace('class="cover', 'id="plCover" class="cover');
  $("#plPrev").disabled = P.idx <= 0;
  $("#plNext").disabled = P.idx < 0 || P.idx >= P.queue.length - 1;
  $("#player").hidden = false;
  document.body.classList.add("has-player");
  updateTime(0, it.duration_s);

  const p = state.progress.get(it.id);
  P.pendingSeek = p && p.position_s > 10 && !isFinished(p) ? p.position_s : null;
  store.set("last", { id: it.id });

  if (!(await setSource())) return;
  setMediaSession();
  markPlaying();
  if (autoplay) togglePlay(true);
}

async function setSource() {
  const res = await api(`/media/${P.item.id}/url`);
  if (!res.ok) { toast(errText(res.data, "Couldn't load this episode."), "err"); return false; }
  audio.src = res.data.stream;
  audio.defaultPlaybackRate = audio.playbackRate = P.speed;
  $("#plDownload").href = res.data.download;
  $("#plDownload").setAttribute("download", P.item.title.replace(/[^\p{L}\p{N}]+/gu, "_") + ".mp3");
  return true;
}

function togglePlay(forcePlay) {
  if (!P.item) return;
  if (forcePlay === true || audio.paused) {
    audio.play().catch((e) => { if (e.name !== "AbortError") toast("Tap play to start listening."); });
  } else {
    audio.pause();
  }
}
function skip(delta) {
  if (!P.item || !isFinite(audio.duration)) return;
  audio.currentTime = Math.min(Math.max(0, audio.currentTime + delta), audio.duration - 0.5);
}
function playNext() { if (P.idx >= 0 && P.idx < P.queue.length - 1) loadItem(P.queue[P.idx + 1].id); }
function playPrev() {
  if (audio.currentTime > 5 || P.idx <= 0) { audio.currentTime = 0; return; }
  loadItem(P.queue[P.idx - 1].id);
}

function saveProgress(force = false) {
  if (!P.item || !state.token) return;
  const pos = audio.currentTime;
  if (!pos || pos < 5) return;
  if (!force && Math.abs(pos - P.lastSaved) < 15) return;
  P.lastSaved = pos;
  const it = P.item;
  state.progress.set(it.id, {
    item_id: it.id, position_s: pos, updated_at: new Date().toISOString(),
    item: it, series_title: P.series ? P.series.title : "",
  });
  api(`/progress/${it.id}`, { method: "PUT", json: { position_s: Math.round(pos) }, keepalive: true });
}

function updateTime(cur, dur) {
  dur = dur || (P.item && P.item.duration_s) || 0;
  const pct = dur ? Math.min(100, (cur / dur) * 100) : 0;
  if (!P.dragging) {
    $("#plSeek").value = Math.round(pct * 10);
    $("#plSeek").style.setProperty("--pct", pct + "%");
    $("#plCur").textContent = fmtClock(cur);
  }
  $("#plDur").textContent = fmtClock(dur);
  $("#plMiniFill").style.width = pct + "%";
}

function setPlayIcon() {
  const playing = !audio.paused;
  $("#plPlay").innerHTML = icon(playing ? "pause" : "play");
  $("#plPlay").setAttribute("aria-label", playing ? "Pause" : "Play");
  if ("mediaSession" in navigator) navigator.mediaSession.playbackState = playing ? "playing" : "paused";
  markPlaying();
}

function markPlaying() {
  $$(".ep[data-ep]").forEach((el) => {
    const on = P.item && Number(el.dataset.ep) === P.item.id;
    el.classList.toggle("playing", !!on);
    const num = $(".ep-num", el);
    num.innerHTML = on && !audio.paused ? icon("bars") : esc(num.dataset.num);
  });
}

function setMediaSession() {
  if (!("mediaSession" in navigator) || !P.item) return;
  const s = P.series || {};
  navigator.mediaSession.metadata = new MediaMetadata({
    title: P.item.title, artist: s.speaker || "", album: s.title || "Sravanam",
  });
}
if ("mediaSession" in navigator) {
  const ms = navigator.mediaSession;
  const h = {
    play: () => togglePlay(true), pause: () => audio.pause(),
    seekbackward: (d) => skip(-(d.seekOffset || 15)), seekforward: (d) => skip(d.seekOffset || 30),
    previoustrack: playPrev, nexttrack: playNext,
    seekto: (d) => { if (d.seekTime != null) audio.currentTime = d.seekTime; },
  };
  for (const [k, fn] of Object.entries(h)) { try { ms.setActionHandler(k, fn); } catch { /* unsupported */ } }
}

/* sleep timer */
function setSleep(mode) {
  clearInterval(P.sleepTimer);
  P.sleep = mode;
  const btn = $("#plSleep");
  btn.classList.toggle("on", !!mode);
  const label = $("span", btn);
  if (!mode) { label.textContent = "Sleep"; return; }
  if (mode === "end") { label.textContent = "End of episode"; return; }
  P.sleepUntil = Date.now() + mode * 60000;
  const tick = () => {
    const left = P.sleepUntil - Date.now();
    if (left <= 0) { audio.pause(); setSleep(0); toast("Sleep timer — paused. శుభరాత్రి 🌙"); return; }
    label.textContent = `${Math.ceil(left / 60000)} min`;
  };
  tick();
  P.sleepTimer = setInterval(tick, 15000);
}

/* expand / collapse (mobile sheet) */
function expandPlayer() {
  if (!narrow.matches) {
    if (P.item) location.hash = `#/series/${P.item.series_id}`;
    return;
  }
  $("#player").classList.add("expanded");
  document.body.classList.add("sheet-open");
}
function collapsePlayer() {
  $("#player").classList.remove("expanded");
  document.body.classList.remove("sheet-open");
}

async function restoreLast() {
  const last = store.get("last");
  if (!last || P.item) return;
  await loadItem(last.id, { autoplay: false });
}

/* audio events */
audio.addEventListener("loadedmetadata", () => {
  if (P.pendingSeek != null && P.pendingSeek < audio.duration - 5) audio.currentTime = P.pendingSeek;
  P.pendingSeek = null;
  P.lastSaved = audio.currentTime;
  updateTime(audio.currentTime, audio.duration);
});
let lastPosState = 0;
audio.addEventListener("timeupdate", () => {
  updateTime(audio.currentTime, audio.duration);
  if (!audio.paused) saveProgress();
  if ("mediaSession" in navigator && navigator.mediaSession.setPositionState && Date.now() - lastPosState > 5000 && isFinite(audio.duration)) {
    lastPosState = Date.now();
    try { navigator.mediaSession.setPositionState({ duration: audio.duration, position: audio.currentTime, playbackRate: audio.playbackRate }); } catch { /* ignore */ }
  }
});
audio.addEventListener("play", setPlayIcon);
audio.addEventListener("pause", () => { setPlayIcon(); saveProgress(true); });
audio.addEventListener("waiting", () => $("#player").classList.add("loading"));
audio.addEventListener("playing", () => $("#player").classList.remove("loading"));
audio.addEventListener("canplay", () => $("#player").classList.remove("loading"));
audio.addEventListener("ended", async () => {
  const it = P.item;
  if (!it) return;
  // Finished: forget the resume point so it doesn't reappear in "Continue listening".
  state.progress.set(it.id, { item_id: it.id, position_s: it.duration_s || audio.duration, updated_at: new Date().toISOString(), item: it, series_title: P.series ? P.series.title : "" });
  api(`/progress/${it.id}`, { method: "PUT", json: { position_s: Math.round(it.duration_s || audio.duration) } });
  P.lastSaved = 0;
  if (P.sleep === "end") { setSleep(0); toast("Sleep timer — stopped at the end of the episode."); return; }
  if (P.idx >= 0 && P.idx < P.queue.length - 1) { toast("Up next: " + P.queue[P.idx + 1].title); playNext(); }
  else toast("You've finished this series. 🙏");
});
audio.addEventListener("error", async () => {
  if (!P.item || !audio.src) return;
  // Most likely the signed link expired after a long pause — fetch a fresh one once.
  if (!P.retried) {
    P.retried = true;
    const at = audio.currentTime, wasPlaying = !audio.paused || $("#player").classList.contains("loading");
    P.pendingSeek = at > 1 ? at : P.pendingSeek;
    if (await setSource()) { if (wasPlaying) togglePlay(true); return; }
  }
  $("#player").classList.remove("loading");
  toast("Playback failed — the file may be missing.", "err");
});

/* player controls */
$("#plPlay").addEventListener("click", () => togglePlay());
$("#plBack").addEventListener("click", () => skip(-15));
$("#plFwd").addEventListener("click", () => skip(30));
$("#plPrev").addEventListener("click", playPrev);
$("#plNext").addEventListener("click", playNext);
$("#plExpand").addEventListener("click", expandPlayer);
$("#plCollapse").addEventListener("click", collapsePlayer);
$("#plSpeed").addEventListener("click", () => {
  P.speed = SPEEDS[(SPEEDS.indexOf(P.speed) + 1) % SPEEDS.length] || 1;
  audio.defaultPlaybackRate = audio.playbackRate = P.speed;
  $("#plSpeed").textContent = P.speed + "×";
  $("#plSpeed").classList.toggle("on", P.speed !== 1);
  store.set("speed", P.speed);
});
$("#plSleep").addEventListener("click", () => {
  const next = SLEEP[(SLEEP.indexOf(P.sleep) + 1) % SLEEP.length];
  setSleep(next);
  toast(!next ? "Sleep timer off" : next === "end" ? "Will stop at the end of this episode" : `Will pause in ${next} minutes`);
});
const seek = $("#plSeek");
seek.addEventListener("input", () => {
  P.dragging = true;
  const dur = audio.duration || (P.item && P.item.duration_s) || 0;
  seek.style.setProperty("--pct", seek.value / 10 + "%");
  $("#plCur").textContent = fmtClock((seek.value / 1000) * dur);
});
seek.addEventListener("change", () => {
  P.dragging = false;
  if (isFinite(audio.duration)) audio.currentTime = (seek.value / 1000) * audio.duration;
  saveProgress(true);
});

/* ============================================================ global wiring */
document.addEventListener("click", (e) => {
  const el = e.target.closest("[data-play]");
  if (!el) return;
  e.preventDefault();
  const id = Number(el.dataset.play);
  if (P.item && P.item.id === id) togglePlay();
  else loadItem(id);
});

document.addEventListener("keydown", (e) => {
  if (!P.item || e.ctrlKey || e.metaKey || e.altKey) return;
  const tag = (e.target.tagName || "").toLowerCase();
  if (["input", "textarea", "select"].includes(tag) || e.target.isContentEditable) return;
  if (e.key === "Escape") { collapsePlayer(); return; }
  if ((e.key === " " && !["button", "a"].includes(tag)) || e.key === "k") { e.preventDefault(); togglePlay(); }
  else if (e.key === "ArrowLeft" || e.key === "j") { e.preventDefault(); skip(-15); }
  else if (e.key === "ArrowRight" || e.key === "l") { e.preventDefault(); skip(30); }
});

document.addEventListener("visibilitychange", () => { if (document.visibilityState === "hidden") saveProgress(true); });
window.addEventListener("pagehide", () => saveProgress(true));
window.addEventListener("hashchange", route);

/* theme */
function applyTheme(t) {
  if (t) document.documentElement.dataset.theme = t; else delete document.documentElement.dataset.theme;
  const dark = t ? t === "dark" : !window.matchMedia("(prefers-color-scheme: light)").matches;
  $("#themeBtn").innerHTML = icon(dark ? "sun" : "moon");
  $("#themeBtn").setAttribute("aria-label", dark ? "Switch to light theme" : "Switch to dark theme");
}
$("#themeBtn").addEventListener("click", () => {
  const cur = document.documentElement.dataset.theme ||
    (window.matchMedia("(prefers-color-scheme: light)").matches ? "light" : "dark");
  const next = cur === "dark" ? "light" : "dark";
  store.set("theme", next);
  applyTheme(next);
});
applyTheme(store.get("theme"));

/* auth wiring */
$("#tabLogin").addEventListener("click", () => setAuthMode(false));
$("#tabRegister").addEventListener("click", () => setAuthMode(true));
$("#authForm").addEventListener("submit", submitAuth);
$("#logoutBtn").addEventListener("click", signOut);

$("#plSpeed").textContent = P.speed + "×";
$("#plSpeed").classList.toggle("on", P.speed !== 1);

if (state.token) enterApp(); else showAuth();
