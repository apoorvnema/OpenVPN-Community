"use strict";

const $ = (id) => document.getElementById(id);
const REFRESH_MS = 10000;

let info = { vpn_type: "wireguard", needs_passphrase: false, conf_ext: ".conf" };
let clients = [];
let refreshTimer = null;
let revokeTarget = null;

const COLUMNS = {
  openvpn: [
    { key: "name", label: "Client", cls: "name" },
    { key: "status", label: "Status", badge: true },
    { key: "login", label: "Last / current login" },
    { key: "duration", label: "Duration" },
    { key: "real_ip", label: "Real IP", cls: "mono" },
  ],
  wireguard: [
    { key: "name", label: "Client", cls: "name" },
    { key: "status", label: "Status", badge: true },
    { key: "vpn_ip", label: "VPN IP", cls: "mono" },
    { key: "last_handshake", label: "Last handshake" },
    { key: "transfer", label: "Down / Up" },
    { key: "real_ip", label: "Real IP", cls: "mono" },
  ],
};

const FOOTNOTES = {
  openvpn: "Status refreshes from the OpenVPN status file, which the server rewrites every 60 seconds.",
  wireguard: "A client is Active if it completed a handshake in the last 3 minutes.",
};

// ------------------------------------------------------------------ API

async function api(path, options = {}) {
  const res = await fetch(path, {
    ...options,
    credentials: "same-origin",
    headers: { "X-VPN-GUI": "1", ...(options.body ? { "Content-Type": "application/json" } : {}) },
  });
  if (res.status === 401 && path !== "/api/login") {
    showLogin();
    throw new Error("Session expired. Please sign in again.");
  }
  return res;
}

async function json(res) {
  try { return await res.json(); } catch { return { ok: false, error: `Server error (${res.status})` }; }
}

// ------------------------------------------------------------------ views

function showLogin() {
  clearInterval(refreshTimer);
  $("app-view").hidden = true;
  $("login-view").hidden = false;
  $("password").value = "";
  $("password").focus();
}

function showApp() {
  $("login-view").hidden = true;
  $("app-view").hidden = false;
  const title = info.vpn_type === "openvpn" ? "OpenVPN Manager" : "WireGuard Manager";
  $("brand-name").textContent = title;
  document.title = title;
  $("footnote").textContent = FOOTNOTES[info.vpn_type];
  document.querySelectorAll(".passphrase-field").forEach((el) => {
    el.hidden = !info.needs_passphrase;
    el.querySelector("input").required = info.needs_passphrase;
  });
  renderHead();
  refresh();
  clearInterval(refreshTimer);
  refreshTimer = setInterval(() => { if (!document.hidden) refresh(); }, REFRESH_MS);
}

function toast(msg) {
  const t = $("toast");
  t.textContent = msg;
  t.hidden = false;
  clearTimeout(toast.timer);
  toast.timer = setTimeout(() => { t.hidden = true; }, 3500);
}

// ------------------------------------------------------------------ table

function el(tag, props = {}, children = []) {
  const node = document.createElement(tag);
  Object.assign(node, props);
  for (const c of [].concat(children)) node.append(c);
  return node;
}

function renderHead() {
  const row = el("tr");
  for (const col of COLUMNS[info.vpn_type]) row.append(el("th", { textContent: col.label }));
  row.append(el("th", { textContent: "" }));
  $("thead").replaceChildren(row);
}

function renderBody() {
  const cols = COLUMNS[info.vpn_type];
  const q = $("search").value.trim().toLowerCase();
  const rows = clients.filter((c) => !q || c.name.toLowerCase().includes(q) || (c.real_ip || "").includes(q) || (c.vpn_ip || "").includes(q));

  if (rows.length === 0) {
    const msg = clients.length === 0 ? "No clients yet. Click “Add client” to create one." : "No clients match your search.";
    $("tbody").replaceChildren(el("tr", {}, el("td", { className: "empty", colSpan: cols.length + 1, textContent: msg })));
    return;
  }

  $("tbody").replaceChildren(...rows.map((c) => {
    const tr = el("tr");
    for (const col of cols) {
      const value = c[col.key] || "—";
      if (col.badge) {
        const active = value === "ACTIVE";
        const td = el("td", {}, el("span", { className: "badge " + (active ? "active" : "offline"), textContent: active ? "Active" : "Offline" }));
        td.dataset.label = col.label;
        tr.append(td);
      } else {
        const td = el("td", { className: col.cls || "", textContent: value === "---" || value === "N/A" ? "—" : value });
        td.dataset.label = col.label;
        tr.append(td);
      }
    }
    const actions = el("td", { className: "actions" });
    actions.append(el("button", { className: "btn ghost sm", textContent: "Download", onclick: () => download(c.name) }));
    if (info.vpn_type === "wireguard") {
      actions.append(el("button", { className: "btn ghost sm", textContent: "QR code", onclick: () => showQr(c.name) }));
    }
    actions.append(el("button", { className: "btn link-danger sm", textContent: "Revoke", onclick: () => openRevoke(c.name) }));
    tr.append(actions);
    return tr;
  }));
}

async function refresh() {
  try {
    const data = await json(await api("/api/clients"));
    if (!data.ok) throw new Error(data.error);
    clients = data.clients;
    $("stat-total").textContent = data.total;
    $("stat-active").textContent = data.active;
    $("stat-offline").textContent = data.total - data.active;
    $("list-error").hidden = true;
    $("refreshed").textContent = "Updated " + new Date().toLocaleTimeString();
    renderBody();
  } catch (e) {
    $("list-error").textContent = "Could not load clients: " + e.message;
    $("list-error").hidden = false;
  }
}

// ------------------------------------------------------------------ actions

async function download(name) {
  try {
    const res = await api(`/api/clients/${encodeURIComponent(name)}/config`);
    if (!res.ok) throw new Error((await json(res)).error);
    const url = URL.createObjectURL(await res.blob());
    el("a", { href: url, download: name + info.conf_ext }).click();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  } catch (e) {
    toast("Download failed: " + e.message);
  }
}

async function showQr(name) {
  try {
    const res = await api(`/api/clients/${encodeURIComponent(name)}/qr`);
    if (!res.ok) throw new Error((await json(res)).error);
    const img = $("qr-img");
    if (img.src) URL.revokeObjectURL(img.src);
    img.src = URL.createObjectURL(await res.blob());
    $("qr-title").textContent = name;
    $("qr-dialog").showModal();
  } catch (e) {
    toast("Could not load QR code: " + e.message);
  }
}

function openRevoke(name) {
  revokeTarget = name;
  $("revoke-name").textContent = name;
  $("revoke-pass").value = "";
  $("revoke-error").textContent = "";
  $("revoke-dialog").showModal();
}

// The scripts print a single "Error: ..." line explaining what went wrong
function scriptError(data, fallback) {
  const line = (data.output || "").split("\n").find((l) => l.startsWith("Error:"));
  if (!line) return data.error || fallback;
  const msg = line.replace(/^Error:\s*/, "");
  return msg.charAt(0).toUpperCase() + msg.slice(1);
}

async function submitWithButton(button, fn) {
  const label = button.textContent;
  button.disabled = true;
  button.textContent = "Working…";
  try { await fn(); } finally { button.disabled = false; button.textContent = label; }
}

// ------------------------------------------------------------------ events

$("login-form").addEventListener("submit", async (e) => {
  e.preventDefault();
  $("login-error").textContent = "";
  const btn = e.submitter || $("login-form").querySelector("button");
  await submitWithButton(btn, async () => {
    const data = await json(await api("/api/login", { method: "POST", body: JSON.stringify({ password: $("password").value }) }));
    if (data.ok) showApp();
    else $("login-error").textContent = data.error || "Sign in failed.";
  });
});

$("logout").addEventListener("click", async () => {
  await api("/api/logout", { method: "POST" }).catch(() => {});
  showLogin();
});

$("search").addEventListener("input", renderBody);

$("add-btn").addEventListener("click", () => {
  $("add-form").reset();
  $("add-error").textContent = "";
  $("add-dialog").showModal();
});

$("add-form").addEventListener("submit", async (e) => {
  e.preventDefault();
  $("add-error").textContent = "";
  const name = $("add-name").value.trim();
  await submitWithButton($("add-submit"), async () => {
    const data = await json(await api("/api/clients", { method: "POST", body: JSON.stringify({ name, passphrase: $("add-pass").value }) }));
    if (!data.ok) {
      $("add-error").textContent = scriptError(data, "Could not create the client.");
      return;
    }
    $("add-dialog").close();
    toast(`Client “${name}” created.`);
    await refresh();
    if (info.vpn_type === "wireguard") showQr(name);
    else download(name);
  });
});

$("revoke-form").addEventListener("submit", async (e) => {
  e.preventDefault();
  $("revoke-error").textContent = "";
  const name = revokeTarget;
  await submitWithButton($("revoke-submit"), async () => {
    const data = await json(await api(`/api/clients/${encodeURIComponent(name)}`, { method: "DELETE", body: JSON.stringify({ passphrase: $("revoke-pass").value }) }));
    if (!data.ok) {
      $("revoke-error").textContent = scriptError(data, "Could not revoke the client.");
      return;
    }
    $("revoke-dialog").close();
    toast(`Client “${name}” revoked.`);
    await refresh();
  });
});

document.querySelectorAll("[data-close]").forEach((b) => b.addEventListener("click", () => b.closest("dialog").close()));

// ------------------------------------------------------------------ start

(async () => {
  const res = await fetch("/api/session", { credentials: "same-origin" });
  info = await res.json();
  if (info.logged_in) showApp();
  else showLogin();
})();
