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
  // Round ONCE, to whole minutes, then carry: rounding the remainder separately
  // printed "1h 60m" for 59m59s, which is what the Continue hero showed.
  const totalMin = Math.round(s / 60);
  const h = Math.floor(totalMin / 60), m = totalMin % 60;
  if (!h) return `${Math.max(1, m)}${t("m")}`;
  return m ? `${h}${t("h")} ${m}${t("m")}` : `${h}${t("h")}`;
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

/* ---- Telugu names for the catalogue (shown only when every word is known) ---- */
const TE = {
  bala: "బాల", ayodhya: "అయోధ్య", aranya: "అరణ్య", kishkindha: "కిష్కింధ", sundara: "సుందర", yuddha: "యుద్ధ",
  uttara: "ఉత్తర", kanda: "కాండ",
  adi: "ఆది", sabha: "సభా", virata: "విరాట", udyoga: "ఉద్యోగ", bheeshma: "భీష్మ", bhishma: "భీష్మ", drona: "ద్రోణ",
  karna: "కర్ణ", salya: "శల్య", shalya: "శల్య", sauptika: "సౌప్తిక", stree: "స్త్రీ", stri: "స్త్రీ", shanti: "శాంతి",
  santi: "శాంతి", anushasana: "అనుశాసనిక", aswamedha: "అశ్వమేధ", ashwamedha: "అశ్వమేధ", ashramavasa: "ఆశ్రమవాస",
  mausala: "మౌసల", mahaprasthanika: "మహాప్రస్థానిక", svargarohana: "స్వర్గారోహణ", swargarohana: "స్వర్గారోహణ",
  parvam: "పర్వం", parva: "పర్వం",
  mahabharatam: "మహాభారతం", mahabharata: "మహాభారతం", ramayanam: "రామాయణం", ramayana: "రామాయణం",
  sampoorna: "సంపూర్ణ", srimad: "శ్రీమద్", bhagavatam: "భాగవతం", bhagavad: "భగవద్", gita: "గీత",
  shiva: "శివ", puranam: "పురాణం", chaganti: "చాగంటి", koteswara: "కోటేశ్వర", rao: "రావు", sri: "శ్రీ",
};
function teName(s) {
  const words = human(s).split(/\s+/).filter(Boolean);
  if (!words.length) return "";
  const out = words.map((w) => TE[w.toLowerCase()]);
  return out.every(Boolean) ? out.join(" ") : "";
}

const STATUS = { open: "Waiting", accepted: "Accepted", added: "Added", declined: "Declined" };
const statusPill = (s) => `<span class="pill-status ${esc(s)}">${esc(STATUS[s] || s)}</span>`;

/* square cover art, generated per series */
const PALETTE = [
  ["#c2511c", "#6b1f0a"], ["#8c2246", "#3d0b1e"], ["#24588a", "#0e2742"], ["#2f6f52", "#123424"],
  ["#6c3f9c", "#2b1546"], ["#b07a12", "#5a3a04"], ["#1d6d78", "#0a3137"], ["#9b2f2f", "#3e0f10"],
];
function hash(s) { let h = 2166136261; for (const c of String(s)) { h ^= c.codePointAt(0); h = Math.imul(h, 16777619); } return h >>> 0; }
/* style hook for the blurred cover backdrop (.art) behind hero blocks */
function artVars(series) {
  if (series.cover_url) return `--art:url('${esc(series.cover_url)}')`;
  const [c1, c2] = PALETTE[hash(series.title + (series.category || "")) % PALETTE.length];
  return `--c1:${c1};--c2:${c2}`;
}
function cover(series, cls = "") {
  // Real artwork when the series folder has a cover image; generated art otherwise.
  if (series.cover_url) {
    return `<span class="cover has-img ${cls}" aria-hidden="true"><img src="${esc(series.cover_url)}" alt="" loading="lazy" decoding="async" /></span>`;
  }
  const title = human(series.title);
  const te = teName(series.title);
  const [c1, c2] = PALETTE[hash(series.title + (series.category || "")) % PALETTE.length];
  const by = series.speaker ? (teName(series.speaker) || series.speaker) : "";
  return `<span class="cover ${cls}" style="--c1:${c1};--c2:${c2}" aria-hidden="true">
    ${series.category ? `<span class="cv-cat">${esc(human(series.category))}</span>` : ""}
    <span class="cv-te">${esc(te || title)}</span>${te ? `<span class="cv-en">${esc(title)}</span>` : ""}
    ${by ? `<span class="cv-by">${esc(by)}</span>` : ""}</span>`;
}

/* ============================================================ language (Settings → Language) */
let LANG = store.get("lang", "en") === "te" ? "te" : "en";
const STR = {
  en: {
    home: "Home", library: "Library", requests: "Requests", admin: "Admin", settings: "Settings", search: "Search",
    continue: "Continue listening", resume: "Resume", recent: "Recently played", seeAll: "See all", more: "More pravachanam",
    left: "{d} left", episodes: "{n} episodes", episode: "{n} episode", namaskaram: "Namaskaram",
    pickSeries: "Pick a series below — Sravanam remembers where you stop.",
    emptyLib: "The library is empty", emptyLibSub: "Nothing has been added yet.",
    all: "All", inProgress: "In progress", searchLib: "Search series or speaker", seriesCount: "{n} series",
    finishedOf: "{a} of {b} finished", noMatch: "No matches", noMatchSub: "Try another word — or <a href=\"#/requests\">request it</a>.",
    by: "By {s}", length: "Length", episodesLbl: "Episodes", finished: "Finished", play: "Play", upNextChip: "Up next",
    playEp: "Play episode {n}", resumeEp: "Resume episode {n}", episodesHead: "Episodes", heard: "Finished",
    back: "Library", loading: "Loading…", notFound: "Series not found", backLib: "Back to the library",
    reqLede: "Can't find a discourse? Ask for it and we'll try to add it.", reqFormH: "Request a discourse",
    reqFormP: "Name the book or series — add the speaker or a link if you have one.", reqTitleLbl: "Title",
    reqNotes: "Notes", optional: "optional", reqPh: "e.g. Srimad Bhagavatam — Dasama Skandham",
    reqNotesPh: "Speaker, a YouTube playlist, anything that helps", send: "Send request", yourReqs: "Your requests",
    noReqs: "No requests yet", noReqsSub: "Your requests and their status will show here.", listen: "Listen",
    thanks: "Thanks — your request is in the queue.", sendFail: "Could not send — try again.",
    st_open: "Waiting", st_accepted: "Accepted", st_added: "Added", st_declined: "Declined",
    language: "Language", languageHint: "Series, episode and speaker names, and the app's labels.",
    theme: "Theme", dark: "Dark", light: "Light", account: "Account", signOut: "Sign out",
    sleep: "Sleep", upNext: "Up next: {t}", seriesDone: "You've finished this series. 🙏", h: "h", m: "m",
    getApp: "Android app",
    appLede: "The same library in your pocket — and the only way to listen where the signal isn't. Downloaded episodes play offline.",
    appDownload: "Download APK",
    markListened: "Mark as listened", unmarkListened: "Mark as not listened",
    markFail: "Couldn't update that — try again.",
  },
  te: {
    home: "హోమ్", library: "గ్రంథాలయం", requests: "అభ్యర్థనలు", admin: "నిర్వహణ", settings: "సెట్టింగ్‌లు", search: "వెతకండి",
    continue: "వినడం కొనసాగించండి", resume: "కొనసాగించండి", recent: "ఇటీవల విన్నవి", seeAll: "అన్నీ చూడండి", more: "మరిన్ని ప్రవచనాలు",
    left: "ఇంకా {d}", episodes: "{n} భాగాలు", episode: "{n} భాగం", namaskaram: "నమస్కారం",
    pickSeries: "ఏదైనా ప్రవచనం ఎంచుకోండి — మీరు ఎక్కడ ఆపారో శ్రవణం గుర్తుంచుకుంటుంది.",
    emptyLib: "గ్రంథాలయం ఖాళీగా ఉంది", emptyLibSub: "ఇంకా ఏమీ చేర్చలేదు.",
    all: "అన్నీ", inProgress: "వింటున్నవి", searchLib: "ప్రవచనం లేదా ప్రవచనకర్త పేరు", seriesCount: "{n} ప్రవచనాలు",
    finishedOf: "{b}లో {a} పూర్తయ్యాయి", noMatch: "ఏమీ దొరకలేదు", noMatchSub: "వేరే పదంతో వెతకండి — లేదా <a href=\"#/requests\">అభ్యర్థించండి</a>.",
    by: "{s}", length: "నిడివి", episodesLbl: "భాగాలు", finished: "పూర్తయినవి", play: "వినండి", upNextChip: "తదుపరి",
    playEp: "{n}వ భాగం వినండి", resumeEp: "{n}వ భాగం కొనసాగించండి", episodesHead: "భాగాలు", heard: "పూర్తయింది",
    back: "గ్రంథాలయం", loading: "లోడ్ అవుతోంది…", notFound: "ప్రవచనం దొరకలేదు", backLib: "గ్రంథాలయానికి వెళ్ళండి",
    reqLede: "మీకు కావలసిన ప్రవచనం లేదా? అడగండి — చేర్చడానికి ప్రయత్నిస్తాం.", reqFormH: "ప్రవచనాన్ని అభ్యర్థించండి",
    reqFormP: "గ్రంథం లేదా ప్రవచనం పేరు రాయండి — ప్రవచనకర్త పేరు లేదా లింక్ ఉంటే జోడించండి.", reqTitleLbl: "పేరు",
    reqNotes: "వివరాలు", optional: "ఐచ్ఛికం", reqPh: "ఉదా. శ్రీమద్భాగవతం — దశమ స్కంధం",
    reqNotesPh: "ప్రవచనకర్త, యూట్యూబ్ ప్లేలిస్ట్, ఏదైనా సమాచారం", send: "పంపండి", yourReqs: "మీ అభ్యర్థనలు",
    noReqs: "ఇంకా అభ్యర్థనలు లేవు", noReqsSub: "మీ అభ్యర్థనలు, వాటి స్థితి ఇక్కడ కనిపిస్తాయి.", listen: "వినండి",
    thanks: "ధన్యవాదాలు — మీ అభ్యర్థన అందింది.", sendFail: "పంపలేకపోయాం — మళ్ళీ ప్రయత్నించండి.",
    st_open: "పరిశీలనలో", st_accepted: "అంగీకరించాం", st_added: "చేర్చాం", st_declined: "కుదరలేదు",
    language: "భాష", languageHint: "ప్రవచనాలు, భాగాలు, ప్రవచనకర్తల పేర్లు, యాప్‌లోని పదాలు.",
    theme: "థీమ్", dark: "డార్క్", light: "లైట్", account: "ఖాతా", signOut: "సైన్ అవుట్",
    sleep: "నిద్ర", upNext: "తరువాత: {t}", seriesDone: "ఈ ప్రవచనం పూర్తయింది. 🙏", h: "గం", m: "ని",
    getApp: "Android యాప్",
    appLede: "మీ జేబులో అదే గ్రంథాలయం — సిగ్నల్ లేని చోటా వినగలిగే మార్గం. డౌన్‌లోడ్ చేసిన భాగాలు ఇంటర్నెట్ లేకుండా వినవచ్చు.",
    appDownload: "APK డౌన్‌లోడ్",
    markListened: "విన్నట్టు గుర్తించండి", unmarkListened: "వినలేదని గుర్తించండి",
    markFail: "అది మార్చలేకపోయాం — మళ్ళీ ప్రయత్నించండి.",
  },
};
const t = (k, vars = {}) => String(STR[LANG][k] ?? STR.en[k] ?? k).replace(/\{(\w+)\}/g, (_, v) => vars[v] ?? "");

/* Telugu names as written on the covers: joined, classical (సుందరకాండ, ఆదిపర్వము) */
const NAMES_TE = {
  "bala kanda": "బాలకాండ", "ayodhya kanda": "అయోధ్యకాండ", "aranya kanda": "అరణ్యకాండ",
  "kishkindha kanda": "కిష్కింధాకాండ", "sundara kanda": "సుందరకాండ", "yuddha kanda": "యుద్ధకాండ", "uttara kanda": "ఉత్తరకాండ",
  "bhagavad gita": "భగవద్గీత", "srimad bhagavatam": "శ్రీమద్భాగవతం",
  "mahabharatam chaganti": "మహాభారతం", "sampoorna ramayanam": "సంపూర్ణ రామాయణం",
  "chaganti koteswara rao": "చాగంటి కోటేశ్వర రావు",
};
function teFull(name) {
  const k = human(name).toLowerCase();
  if (NAMES_TE[k]) return NAMES_TE[k];
  const parva = k.match(/^(\w+) parv(?:am|a)$/);
  if (parva && TE[parva[1]]) return TE[parva[1]] + "పర్వము";
  return teName(name);
}
const L = {
  series: (s) => (LANG === "te" && teFull(s.title)) || s.title,
  cat: (c) => (LANG === "te" && teFull(c)) || human(c),
  speaker: (n) => (n ? (LANG === "te" && teFull(n)) || n : ""),
  item(it) {
    if (LANG !== "te") return it.title;
    const s = state.seriesById.get(it.series_id) || (P.series && P.series.id === it.series_id ? P.series : null);
    return s && it.index_no && teFull(s.title) ? `${teFull(s.title)} — ${it.index_no}` : it.title;
  },
};

function applyLang() {
  document.documentElement.lang = LANG;
  $$("[data-i18n]").forEach((el) => { el.textContent = t(el.dataset.i18n); });
  $$("[data-i18n-ph]").forEach((el) => { el.placeholder = t(el.dataset.i18nPh); });
  if (P.item) {
    const s = P.series || {};
    $("#plTitle").textContent = L.item(P.item);
    $("#plSub").textContent = [s.title ? L.series(s) : "", L.speaker(s.speaker)].filter(Boolean).join(" · ");
    setMediaSession();
  }
  if (!P.sleep) $("#plSleep span").textContent = t("sleep");
}
function setLang(lang) {
  LANG = lang === "te" ? "te" : "en";
  store.set("lang", LANG);
  applyLang();
  route();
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
  books: [],                 // every book (kanda/parva) in series order
  booksBySeries: new Map(),  // series id -> [books]
  booksById: new Map(),      // book id -> book
  cont: null,                // GET /progress/continue — what to play NEXT, server-decided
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
async function loadBooks() {
  const { ok, data } = await api("/catalog/books");
  if (!ok) return;
  state.books = data;
  state.booksBySeries = new Map();
  state.booksById = new Map(data.map((b) => [b.id, b]));
  for (const b of data) {
    if (!state.booksBySeries.has(b.series_id)) state.booksBySeries.set(b.series_id, []);
    state.booksBySeries.get(b.series_id).push(b);
  }
}

async function loadProgress() {
  const { ok, data } = await api("/progress");
  if (!ok) return;
  state.progress = new Map(data.map((p) => [p.item_id, p]));
  for (const p of data) state.items.set(p.item.id, p.item);
  // Separately: the server decides what to play NEXT, so finishing Bala 5
  // offers Bala 6 instead of dropping the series out of "Continue listening".
  const next = await api("/progress/continue");
  state.cont = next.ok ? next.data : null;
  for (const p of state.cont || []) state.items.set(p.item.id, p.item);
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
// Home's Continue rail: the server's verdict when we have it, and the old
// local rule only as a fallback for an offline/failed fetch.
const resumeList = () =>
  state.cont !== null
    ? state.cont
    : [...state.progress.values()]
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
  state.cont = null;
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
  $("#meAvatar").textContent = [...label][0].toUpperCase();
  $("#meAvatar").title = `${data.name || ""} <${data.email}>`;
  $("#adminLink").hidden = $("#adminTab").hidden = !data.is_admin;
  $("#view").innerHTML = `<div class="empty">Loading…</div>`;
  await Promise.all([loadCatalog(), loadProgress(), loadBooks()]);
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
  const views = { home: viewHome, library: viewLibrary, series: viewSeries, requests: viewRequests, admin: viewAdmin, settings: viewSettings };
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
function groupByCategory(list) {
  const g = new Map();
  for (const s of list) { if (!g.has(s.category)) g.set(s.category, []); g.get(s.category).push(s); }
  return g;
}
const seriesOf = (p) => state.seriesById.get(p.item.series_id) || { title: p.series_title, category: "", speaker: "" };

/// The art for a chapter: its own book (kanda/parva) first, the epic only as a
/// last resort. Continue listening must not wear the epic's cover — the listener
/// is in one kanda, and that is the shelf they recognise.
const bookOf = (p) => (p.item.book_id != null ? state.booksById.get(p.item.book_id) : null);
const artOf = (p) => {
  const b = bookOf(p);
  const s = seriesOf(p);
  if (b && b.cover_url) {
    return { cover_url: b.cover_url, title: b.title, category: s.category, speaker: s.speaker };
  }
  return s;
};
const pctOf = (pos, dur) => (dur ? Math.min(100, (pos / dur) * 100) : 0);
const bar = (pct) => `<span class="bar"><i style="width:${pct.toFixed(1)}%"></i></span>`;
const epCount = (n) => t(n === 1 ? "episode" : "episodes", { n });
const statusPillT = (s) => `<span class="pill-status ${esc(s)}">${esc(t("st_" + s))}</span>`;

/* per-series listening state, from the progress map */
function seriesProgress(s) {
  const rows = [...state.progress.values()].filter((p) => p.item.series_id === s.id);
  const heard = rows.filter(isFinished).length;
  return { started: rows.length, heard };
}

function tile(s) {
  return `<a class="tile" href="#/series/${s.id}">${cover(s)}
    <span><span class="tile-title">${esc(L.series(s))}</span>
    <span class="tile-meta">${epCount(s.item_count)} · ${fmtDur(s.duration_s)}</span></span></a>`;
}
function bookTile(b, series) {
  // Books carry the artwork; the series only supplies speaker/category so the
  // generated fallback looks like the rest of the library.
  const art = cover({ ...b, category: series.category, speaker: series.speaker });
  return `<a class="tile" href="#/series/${series.id}?book=${b.id}">${art}
    <span><span class="tile-title">${esc(L.series(b))}</span>
    <span class="tile-meta">${epCount(b.item_count)} · ${fmtDur(b.duration_s)}</span></span></a>`;
}

function resumeTile(p) {
  return `<button type="button" class="tile" data-play="${p.item.id}">${cover(artOf(p))}
    <span><span class="tile-title">${esc(L.item(p.item))}</span>
    <span class="tile-meta">${t("left", { d: fmtDur(p.item.duration_s - p.position_s) })}</span></span>
    ${bar(pctOf(p.position_s, p.item.duration_s))}</button>`;
}

function viewHome(_r, seq) {
  const resume = resumeList();
  const groups = groupByCategory(state.catalog);
  const top = resume[0];
  let html = "";

  if (top) {
    const s = seriesOf(top);
    const b = bookOf(top);
    const pct = pctOf(top.position_s, top.item.duration_s);
    const to = b ? `#/series/${s.id}?book=${b.id}` : `#/series/${s.id}`;
    html += `<section class="section continue art" style="${artVars(s)}">
      <a href="${to}">${cover(artOf(top))}</a>
      <div>
        <div class="eyebrow">${top.up_next ? t("upNextChip") : t("continue")}</div>
        <h2>${esc(L.item(top.item))}</h2>
        <div class="by">${esc(L.series(s))}${s.speaker ? ` · <b>${esc(t("by", { s: L.speaker(s.speaker) }))}</b>` : ""}</div>
        <div class="continue-progress">${bar(pct)}<span>${t("left", { d: fmtDur(top.item.duration_s - top.position_s) })}</span></div>
        <button type="button" class="btn btn-primary" data-play="${top.item.id}">${icon("play")} ${top.up_next ? t("play") : t("resume")}</button>
      </div>
    </section>`;
  } else {
    const first = (state.me.name || "").split(/\s+/)[0];
    html += `<section class="section"><h1 class="page-title">${t("namaskaram")}${first ? ", " + esc(first) : ""}</h1>
      <p class="muted" style="margin-top:4px">${t("pickSeries")}</p></section>`;
  }
  if (resume.length > 1) {
    html += `<section class="section"><div class="section-head"><h2>${t("recent")}</h2></div>
      <div class="carousel">${resume.slice(1, 13).map(resumeTile).join("")}</div></section>`;
  }
  // Each series, then its books — a kanda is not a shelf of its own.
  for (const s of state.catalog) {
    const books = state.booksBySeries.get(s.id) || [];
    html += `<section class="section"><div class="section-head">
      <h2>${esc(L.series(s))}</h2>
      <a href="#/series/${s.id}">${t("seeAll")}</a></div>
      <div class="carousel">${
        books.length ? books.map((b) => bookTile(b, s)).join("") : tile(s)
      }</div></section>`;
  }
  if (!state.catalog.length) html += `<div class="empty"><b>${t("emptyLib")}</b>${t("emptyLibSub")}</div>`;
  if (!stale(seq)) setView(html);
}

function viewLibrary(r) {
  const cats = [...groupByCategory(state.catalog).keys()];
  let cat = r.params.get("cat") || "";
  if (cat && cat !== "_progress" && !cats.includes(cat)) cat = "";
  let q = r.params.get("q") || "";
  const chip = (val, label) => `<button type="button" class="chip" data-cat="${esc(val)}" aria-pressed="${val === cat}">${esc(label)}</button>`;

  setView(`<div class="lib-head"><h1 class="page-title">${t("library")}</h1>
      <label class="lib-search">${icon("search")}<input id="libSearch" type="search" placeholder="${esc(t("searchLib"))}" value="${esc(q)}" aria-label="${esc(t("search"))}" /></label></div>
    <div class="chips" role="group" aria-label="Filter">
      ${chip("", t("all"))}${chip("_progress", t("inProgress"))}${cats.map((c) => chip(c, L.cat(c))).join("")}
    </div>
    <div id="libList"></div>`, t("library"));

  const draw = () => {
    const needle = q.trim().toLowerCase();
    const list = [...groupByCategory(state.catalog).values()].flat().filter((s) => {
      if (cat === "_progress") { if (!seriesProgress(s).started) return false; }
      else if (cat && s.category !== cat) return false;
      // match English and Telugu names, whichever the listener types
      return !needle || `${s.title} ${s.speaker} ${human(s.category)} ${teFull(s.title)} ${teFull(s.category)} ${teFull(s.speaker)}`.toLowerCase().includes(needle);
    });
    $("#libList").innerHTML = list.length
      ? `<p class="count-line">${t("seriesCount", { n: list.length })}</p><div class="rows">${list.map((s) => {
          const { started, heard } = seriesProgress(s);
          const prog = !started ? `<span>${fmtDur(s.duration_s)}</span>`
            : `${bar(Math.max(3, heard / s.item_count * 100))}<span>${heard ? t("finishedOf", { a: heard, b: s.item_count }) : t("inProgress")}</span>`;
          return `<a class="row" href="#/series/${s.id}">${cover(s)}
            <span class="row-main"><span class="row-title">${esc(L.series(s))}</span>
              <span class="row-sub">${esc(t("by", { s: L.speaker(s.speaker) }))} · ${epCount(s.item_count)}</span>
              <span class="row-meta">${prog}</span></span>
            <span class="row-go">${icon("right")}</span></a>`;
        }).join("")}</div>`
      : `<div class="empty"><b>${t("noMatch")}</b>${t("noMatchSub")}</div>`;
  };
  const sync = () => {
    const p = new URLSearchParams();
    if (cat) p.set("cat", cat);
    if (q) p.set("q", q);
    history.replaceState(null, "", "#/library" + (p.toString() ? "?" + p : ""));
  };
  let timer;
  $("#libSearch").addEventListener("input", (e) => {
    q = e.target.value;
    clearTimeout(timer);
    timer = setTimeout(() => { draw(); sync(); }, 120);
  });
  $$(".chip[data-cat]").forEach((b) => b.addEventListener("click", () => {
    cat = b.dataset.cat;
    $$(".chip[data-cat]").forEach((x) => x.setAttribute("aria-pressed", String(x === b)));
    draw(); sync();
  }));
  draw();
}

async function viewSeries(r, seq) {
  if (!state.details.has(r.id)) setView(`<div class="empty">${t("loading")}</div>`);
  const d = await getSeries(r.id);
  if (stale(seq)) return;
  if (!d) { setView(`<div class="empty"><b>${t("notFound")}</b><a href="#/library">${t("backLib")}</a></div>`); return; }
  const { series: s, items } = d;

  const inSeries = items.map((it) => state.progress.get(it.id)).filter(Boolean)
    .sort((a, b) => new Date(b.updated_at) - new Date(a.updated_at));
  const last = inSeries[0];
  let target = items[0], label = t("play");
  if (last) {
    const idx = items.findIndex((it) => it.id === last.item_id);
    if (isFinished(last) && items[idx + 1]) { target = items[idx + 1]; label = t("playEp", { n: items[idx + 1].index_no || idx + 2 }); }
    else { target = items[idx]; label = t("resumeEp", { n: items[idx].index_no || idx + 1 }); }
  }
  const heard = inSeries.filter(isFinished).length;
  // the secondary line shows the *other* language
  const alt = LANG === "te" ? s.title : teFull(s.title);

  // Chapters grouped under their book (kanda/parva), with the book's own art.
  // index_no is the chapter's place in the whole epic, so it keeps counting
  // across books instead of restarting at 1.
  const chapterRow = (it, ix) => {
    const n = it.index_no || ix + 1;
    const p = state.progress.get(it.id);
    const done = p && isFinished(p);
    const sub = done
      ? `<span class="ep-sub">${icon("check")}<span>${t("heard")}</span></span>`
      : p ? `<span class="ep-sub">${bar(pctOf(p.position_s, it.duration_s))}<span>${t("left", { d: fmtDur(it.duration_s - p.position_s) })}</span></span>` : "";
    // The tick is a real toggle: set the flag on, and pressing it again clears
    // the row so the chapter reads as unheard. It sits BESIDE the play button,
    // never inside it — a button inside a button swallows the click.
    const tick = `<button type="button" class="ep-tick${done ? " on" : ""}"
      data-tick="${it.id}" aria-pressed="${done ? "true" : "false"}"
      title="${done ? t("unmarkListened") : t("markListened")}"
      aria-label="${done ? t("unmarkListened") : t("markListened")}">${icon("check")}</button>`;
    return `<div class="ep-row">
      <button type="button" class="ep${done ? " done" : ""}" data-play="${it.id}" data-ep="${it.id}">
      <span class="ep-num" data-num="${n}">${n}</span>
      <span class="ep-main"><span class="ep-title">${esc(L.item(it))}</span>${sub}</span>
      <span class="ep-dur">${fmtDur(it.duration_s)}</span></button>${tick}
    </div>`;
  };

  const bookList = d.books || [];
  let chaptersHtml = "";
  if (bookList.length > 1) {
    const strip = bookList
      .map((b) => `<button type="button" class="chip" data-book-jump="${b.id}">${esc(L.series(b))}</button>`)
      .join("");
    chaptersHtml += `<div class="chips book-strip" role="group" aria-label="${t("episodesHead")}">${strip}</div>`;
    for (const b of bookList) {
      const chapters = items.filter((it) => it.book_id === b.id);
      if (!chapters.length) continue;
      chaptersHtml += `<section class="section book-section" id="book-${b.id}">
        <div class="section-head book-head">
          ${cover({ ...b, category: s.category, speaker: s.speaker }, "cover-thumb")}
          <div><h2>${esc(L.series(b))}</h2>
            <span class="muted">${epCount(chapters.length)} · ${fmtDur(b.duration_s)}</span></div>
        </div>
        <div class="episodes">${chapters.map(chapterRow).join("")}</div>
      </section>`;
    }
  } else {
    chaptersHtml = `<section class="section">
      <div class="section-head"><h2>${t("episodesHead")}</h2><span class="muted">${epCount(items.length)}</span></div>
      <div class="episodes">${items.map(chapterRow).join("")}</div>
    </section>`;
  }

  setView(`<a class="back" href="#/library">${icon("left")} ${t("back")}</a>
    <section class="title-hero art" style="${artVars(s)}">
      ${cover(s)}
      <div class="title-info">
        <div class="eyebrow">${esc(L.cat(s.category))}</div>
        <h1>${esc(L.series(s))}</h1>
        ${alt && alt !== L.series(s) ? `<div class="title-te">${esc(alt)}</div>` : ""}
        <div class="by"><b>${esc(t("by", { s: L.speaker(s.speaker) }))}</b></div>
        ${s.description ? `<p class="muted" style="margin-top:10px;max-width:60ch">${esc(s.description)}</p>` : ""}
        <div class="facts">
          <div><span>${t("length")}</span><b>${fmtDur(s.duration_s)}</b></div>
          <div><span>${t("episodesLbl")}</span><b>${items.length}</b></div>
          <div><span>${t("finished")}</span><b>${heard} / ${items.length}</b></div>
        </div>
        <div class="title-actions">
          ${target ? `<button type="button" class="btn btn-primary" data-play="${target.id}">${icon("play")} ${esc(label)}</button>` : ""}
        </div>
      </div>
    </section>
    <section class="section">
      <div class="section-head"><h2>${t("episodesHead")}</h2><span class="muted">${epCount(items.length)}</span></div>
    </section>
    ${chaptersHtml}`, L.series(s));

  $$(".ep-tick[data-tick]").forEach((btn) =>
    btn.addEventListener("click", (e) => {
      e.stopPropagation(); // the row underneath would otherwise start playing
      toggleListened(s.id, Number(btn.dataset.tick), btn);
    }));

  // A book tile on Home lands here with ?book= — take the listener straight to
  // that kanda instead of the top of a 42-chapter page.
  const wanted = r.params.get("book");
  if (wanted) {
    const el = document.getElementById(`book-${wanted}`);
    if (el) requestAnimationFrame(() => el.scrollIntoView({ block: "start", behavior: "smooth" }));
  }
}

/// Mark a chapter listened, or un-mark it by pressing the same tick again.
/// Un-marking DELETES the progress row rather than setting finished:false: the
/// server re-derives the flag from the position, so a row left at the end would
/// immediately read as finished again.
async function toggleListened(seriesId, itemId, btn) {
  const d = state.details.get(seriesId);
  const it = (d && d.items.find((x) => x.id === itemId)) || state.items.get(itemId);
  if (!it) return;

  const p = state.progress.get(itemId);
  const done = !!(p && isFinished(p));
  btn.disabled = true;
  try {
    if (done) {
      await api(`/progress/${itemId}`, { method: "DELETE" });
      state.progress.delete(itemId);
    } else {
      const pos = it.duration_s || 0;
      await api(`/progress/${itemId}`, {
        method: "PUT",
        json: { position_s: pos, finished: true },
      });
      state.progress.set(itemId, {
        item_id: itemId,
        position_s: pos,
        finished: true,
        updated_at: new Date().toISOString(),
        item: it,
        series_title: (d && d.series && d.series.title) || "",
      });
    }
    // Re-render this series only: a full route() would jump the page to the top.
    viewSeries({ name: "series", id: seriesId, params: new URLSearchParams() }, ++renderSeq);
  } catch {
    toast(t("markFail"));
    btn.disabled = false;
  }
}

async function viewRequests(_r, seq) {
  const { data } = await api("/requests/mine");
  if (stale(seq)) return;
  const mine = Array.isArray(data) ? data : [];
  setView(`<h1 class="page-title">${t("requests")}</h1>
    <p class="muted" style="margin-top:4px">${t("reqLede")}</p>
    <div class="two-col">
      <section class="card">
        <h2>${t("reqFormH")}</h2>
        <p>${t("reqFormP")}</p>
        <form id="reqForm" class="form">
          <label class="field"><span>${t("reqTitleLbl")}</span>
            <input id="reqTitle" maxlength="300" required placeholder="${esc(t("reqPh"))}" /></label>
          <label class="field"><span>${t("reqNotes")} <small class="hint">${t("optional")}</small></span>
            <textarea id="reqNotes" maxlength="4000" placeholder="${esc(t("reqNotesPh"))}"></textarea></label>
          <button type="submit" class="btn btn-primary">${t("send")}</button>
        </form>
      </section>
      <section>
        <div class="section-head"><h2>${t("yourReqs")}</h2></div>
        ${mine.length ? mine.map((r) => `
          <div class="req">
            <div>
              <div class="req-title">${esc(r.title)}</div>
              ${r.notes ? `<div class="req-notes">${esc(r.notes)}</div>` : ""}
              <div class="req-date">${fmtDate(r.created_at)}</div>
            </div>
            <div class="req-side">
              ${r.resolved_item_id ? `<button type="button" class="btn btn-sm" data-play="${r.resolved_item_id}">${icon("play")} ${t("listen")}</button>` : ""}
              ${statusPillT(r.status)}
            </div>
          </div>`).join("")
          : `<div class="empty"><b>${t("noReqs")}</b>${t("noReqsSub")}</div>`}
      </section>
    </div>`, t("requests"));

  $("#reqForm").addEventListener("submit", async (e) => {
    e.preventDefault();
    const title = $("#reqTitle").value.trim();
    if (!title) { $("#reqTitle").focus(); return; }
    const btn = e.submitter || $("#reqForm button");
    btn.disabled = true;
    const res = await api("/requests", { method: "POST", json: { title, notes: $("#reqNotes").value.trim() } });
    btn.disabled = false;
    if (!res.ok) { toast(errText(res.data, t("sendFail")), "err"); return; }
    toast(t("thanks"));
    route();
  });
}

function viewSettings() {
  const theme = document.documentElement.dataset.theme || "dark";
  const seg = (attr, val, label, on) =>
    `<button type="button" class="seg-btn" ${attr}="${val}" aria-pressed="${on}" aria-selected="${on}">${label}</button>`;
  setView(`<h1 class="page-title">${t("settings")}</h1>
    <div class="settings">
      <section class="card">
        <h2>${t("language")}</h2>
        <p>${t("languageHint")}</p>
        <div class="seg">${seg("data-lang", "te", "తెలుగు", LANG === "te")}${seg("data-lang", "en", "English", LANG === "en")}</div>
      </section>
      <section class="card">
        <h2>${t("theme")}</h2>
        <div class="seg" style="margin-top:14px">${seg("data-theme-set", "dark", t("dark"), theme === "dark")}${seg("data-theme-set", "light", t("light"), theme === "light")}</div>
      </section>
      <section class="card">
        <h2>${t("getApp")}</h2>
        <p>${t("appLede")}</p>
        <a class="btn" href="/app">${icon("download")} ${t("appDownload")}</a>
      </section>
      <section class="card">
        <h2>${t("account")}</h2>
        <p>${esc(state.me.name || "")}${state.me.name ? " · " : ""}${esc(state.me.email)}</p>
        <button type="button" class="btn" id="settingsLogout">${icon("logout")} ${t("signOut")}</button>
      </section>
    </div>`, t("settings"));
  $$("[data-lang]").forEach((b) => b.addEventListener("click", () => setLang(b.dataset.lang)));
  $$("[data-theme-set]").forEach((b) => b.addEventListener("click", () => {
    store.set("theme", b.dataset.themeSet);
    applyTheme(b.dataset.themeSet);
    viewSettings();
  }));
  $("#settingsLogout").addEventListener("click", signOut);
}

async function viewAdmin(_r, seq) {
  if (!state.me.is_admin) { setView(`<div class="empty"><b>Admins only</b></div>`); return; }
  const [sum, reqs] = await Promise.all([api("/admin/summary"), api("/admin/requests")]);
  if (stale(seq)) return;
  const s = sum.data || {};
  const list = Array.isArray(reqs.data) ? reqs.data : [];
  const stat = (n, label, hl = "") => `<div class="stat ${hl}"><b>${n ?? "–"}</b><span>${label}</span></div>`;
  setView(`<h1 class="page-title">Admin</h1>
    <div class="stats">
      ${stat(s.open_requests, "Open requests", "hl")}${stat(s.users, "Listeners")}${stat(s.series, "Series")}
      ${stat(s.items, "Episodes")}${stat(s.speakers, "Speakers")}${stat(s.downloads, "Downloads")}
    </div>
    <section class="section card">
      <h2>Media archive</h2>
      <p>Re-scan the mounted archive. Safe to run any time — existing items are updated in place.</p>
      <button type="button" class="btn" id="ingestBtn">${icon("refresh")}<span>Re-scan catalogue</span></button>
      <div id="ingestResult" class="ingest-result" hidden></div>
    </section>
    <section class="section">
      <div class="section-head"><h2>Request queue</h2><span class="muted">${plural(list.length, "request")}</span></div>
      ${list.length ? list.map((r) => `
        <div class="req admin-req" data-rid="${r.id}">
          <div>
            <div class="req-title">#${r.id} · ${esc(r.title)}</div>
            ${r.notes ? `<div class="req-notes">${esc(r.notes)}</div>` : ""}
            <div class="req-date">${esc(r.requester)} · ${fmtDate(r.created_at)}</div>
          </div>
          <div class="admin-ctl">
            ${statusPill(r.status)}
            <select aria-label="Status for request ${r.id}">${Object.entries(STATUS).map(([k, v]) => `<option value="${k}"${k === r.status ? " selected" : ""}>${v}</option>`).join("")}</select>
            <input type="number" min="1" inputmode="numeric" placeholder="Item #" aria-label="Resolved item id" value="${r.resolved_item_id ?? ""}" />
            <button type="button" class="btn btn-primary btn-sm">Save</button>
          </div>
        </div>`).join("")
        : `<div class="empty"><b>Queue is empty</b>No one has asked for anything yet.</div>`}
    </section>`, "Admin");

  $("#ingestBtn").addEventListener("click", async (e) => {
    const btn = e.currentTarget, out = $("#ingestResult"), label = $("span", btn);
    btn.disabled = true; label.textContent = "Scanning…";
    const res = await api("/admin/ingest", { method: "POST" });
    btn.disabled = false; label.textContent = "Re-scan catalogue";
    out.hidden = false;
    if (!res.ok) { out.textContent = errText(res.data, "Ingest failed."); out.style.color = "var(--danger)"; return; }
    const d = res.data;
    out.style.color = "";
    out.textContent = `${d.created} new, ${d.updated} updated, ${d.series_created} new series, ${d.covers_changed} covers changed` +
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
      toast(`Request #${row.dataset.rid} → ${STATUS[status]}`);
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
const narrow = window.matchMedia("(max-width: 760px)");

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
  $("#plTitle").textContent = L.item(it);
  $("#plSub").textContent = [s.title ? L.series(s) : "", L.speaker(s.speaker)].filter(Boolean).join(" · ");
  $("#plCover").outerHTML = cover(artOf({ item: it }), "cover-thumb")
    .replace('class="cover', 'id="plCover" class="cover');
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
  if (delta < 0) P.rewound = true;
  audio.currentTime = Math.min(Math.max(0, audio.currentTime + delta), audio.duration - 0.5);
}
function playNext() { if (P.idx >= 0 && P.idx < P.queue.length - 1) loadItem(P.queue[P.idx + 1].id); }
function playPrev() {
  if (audio.currentTime > 5 || P.idx <= 0) { P.rewound = true; audio.currentTime = 0; saveProgress(true); return; }
  loadItem(P.queue[P.idx - 1].id);
}

function saveProgress(force = false) {
  if (!P.item || !state.token) return;
  const pos = audio.currentTime;
  if (!pos || pos < 5) return;
  if (!force && Math.abs(pos - P.lastSaved) < 15) return;
  const it = P.item;
  // A paused tab holds an old playhead. If another device has listened further,
  // writing this one would erase that listening — the server refuses it anyway,
  // but a tab should not even ask.
  const known = (state.progress.get(it.id) || {}).position_s || 0;
  const rewound = P.rewound === true;
  P.rewound = false;
  P.lastSaved = pos;
  if (!rewound && known - pos > 60) return;
  state.progress.set(it.id, {
    item_id: it.id, position_s: pos, updated_at: new Date().toISOString(),
    item: it, series_title: P.series ? P.series.title : "",
  });
  api(`/progress/${it.id}`, {
    method: "PUT",
    json: { position_s: Math.round(pos), rewind: rewound },
    keepalive: true,
  });
}

function updateTime(cur, dur) {
  dur = dur || (P.item && P.item.duration_s) || 0;
  const pct = dur ? Math.min(100, (cur / dur) * 100) : 0;
  if (!P.dragging) {
    $("#plSeek").value = Math.round(pct * 10);
    $("#plSeek").style.setProperty("--pct", pct + "%");
    $("#plCur").textContent = fmtClock(cur);
  }
  // audiobook-style: the right-hand clock counts down the time remaining
  $("#plDur").textContent = "-" + fmtClock(Math.max(0, dur - cur));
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
    title: L.item(P.item), artist: L.speaker(s.speaker), album: s.title ? L.series(s) : "Sravanam",
    // The kanda's art on the OS media widget, matching the player.
    artwork: artOf(P).cover_url ? [{ src: new URL(artOf(P).cover_url, location.href).href }] : [],
  });
}
if ("mediaSession" in navigator) {
  const ms = navigator.mediaSession;
  const h = {
    play: () => togglePlay(true), pause: () => audio.pause(),
    seekbackward: (d) => skip(-(d.seekOffset || 30)), seekforward: (d) => skip(d.seekOffset || 30),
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
  if (!mode) { label.textContent = t("sleep"); return; }
  if (mode === "end") { label.textContent = "End of episode"; return; }
  P.sleepUntil = Date.now() + mode * 60000;
  const tick = () => {
    const left = P.sleepUntil - Date.now();
    if (left <= 0) { audio.pause(); setSleep(0); toast("Sleep timer — paused."); return; }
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
  if (P.idx >= 0 && P.idx < P.queue.length - 1) { toast(t("upNext", { t: L.item(P.queue[P.idx + 1]) })); playNext(); }
  else toast(t("seriesDone"));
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
$("#plBack").addEventListener("click", () => skip(-30));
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
  if (isFinite(audio.duration)) {
    const target = (seek.value / 1000) * audio.duration;
    if (target < audio.currentTime - 60) P.rewound = true;
    audio.currentTime = target;
  }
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

// In-page jumps between kandas. Deliberately NOT href="#book-N": the router owns
// location.hash, and an unknown hash sends the visitor back to Home.
document.addEventListener("click", (e) => {
  const el = e.target.closest("[data-book-jump]");
  if (!el) return;
  const target = document.getElementById(`book-${el.dataset.bookJump}`);
  if (!target) return;
  target.scrollIntoView({ block: "start", behavior: "smooth" });
  // Keep the address bar on the series, with the book, so a refresh lands here.
  const here = location.hash.split("?")[0];
  history.replaceState(null, "", `${here}?book=${el.dataset.bookJump}`);
  $$("[data-book-jump]").forEach((b) =>
    b.setAttribute("aria-pressed", b === el ? "true" : "false"));
});

document.addEventListener("keydown", (e) => {
  if (!P.item || e.ctrlKey || e.metaKey || e.altKey) return;
  const tag = (e.target.tagName || "").toLowerCase();
  if (["input", "textarea", "select"].includes(tag) || e.target.isContentEditable) return;
  if (e.key === "Escape") { collapsePlayer(); return; }
  if ((e.key === " " && !["button", "a"].includes(tag)) || e.key === "k") { e.preventDefault(); togglePlay(); }
  else if (e.key === "ArrowLeft" || e.key === "j") { e.preventDefault(); skip(-30); }
  else if (e.key === "ArrowRight" || e.key === "l") { e.preventDefault(); skip(30); }
});

document.addEventListener("visibilitychange", () => { if (document.visibilityState === "hidden") saveProgress(true); });
window.addEventListener("pagehide", () => saveProgress(true));
window.addEventListener("hashchange", route);

/* top-bar search jumps to the library */
$("#topSearch").addEventListener("submit", (e) => {
  e.preventDefault();
  const q = $("#topSearchInput").value.trim();
  location.hash = "#/library" + (q ? "?q=" + encodeURIComponent(q) : "");
});

/* theme */
function applyTheme(t) {
  if (t) document.documentElement.dataset.theme = t; else delete document.documentElement.dataset.theme;
  const dark = t !== "light";  // dark is the default look; light is opt-in
  $("#themeBtn").innerHTML = icon(dark ? "sun" : "moon");
  $("#themeBtn").setAttribute("aria-label", dark ? "Switch to light theme" : "Switch to dark theme");
}
$("#themeBtn").addEventListener("click", () => {
  const cur = document.documentElement.dataset.theme || "dark";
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

applyLang();
if (state.token) enterApp(); else showAuth();
