/* Small, dependency-free renderer for the Fire tablet's WebView. */
(function () {
  "use strict";
  var latest = null;
  var names = { claude: "Claude Code", codex: "Codex", deepseek: "DeepSeek" };
  var labels = { running: "Working", waiting: "Needs you", completed: "Completed", failed: "Failed", stopped: "Stopped", observed: "Observed", stale: "Stale" };
  function el(id) { return document.getElementById(id); }
  function html(id, value) { if (el(id).innerHTML !== value) el(id).innerHTML = value; }
  function esc(s) { return String(s == null ? "" : s).replace(/[&<>"']/g, function (c) { return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]; }); }
  function age(at, now) {
    if (!at) return "";
    var seconds = Math.max(0, (now - at) / 1000);
    return seconds < 60 ? "just now" : seconds < 3600 ? Math.floor(seconds / 60) + "m ago" : Math.floor(seconds / 3600) + "h ago";
  }
  function effective(s, now) {
    return (s.state === "running" || s.state === "waiting") && now - s.updatedAt > 120000 ? "stale" : s.state;
  }
  function belongs(s, group) {
    var deepseek = s.runner === "deepseek" || String(s.model || "").toLowerCase().indexOf("deepseek") >= 0;
    return group === "deepseek" ? deepseek : s.runner === group && !deepseek;
  }
  function row(runner, all, now) {
    var sessions = all.filter(function (s) { return belongs(s, runner); });
    // Prefer an actionable session, then work in progress, then the newest observation.
    function rank(s) { var st = effective(s, now); return st === "waiting" || st === "failed" || (st === "stale" && s.reportedState === "waiting") ? 0 : st === "running" ? 1 : 2; }
    sessions.sort(function (a, b) { return rank(a) - rank(b) || b.updatedAt - a.updatedAt; });
    var s = sessions[0], state = s ? effective(s, now) : "unknown";
    var project = s ? (s.project || "Local session") : "No recent session";
    var task = s ? s.task : runner === "deepseek" ? "Connect a runner to report activity" : "Listening for local activity";
    var model = s && s.model ? s.model : "Model unavailable";
    if (s && runner === "deepseek" && s.runner !== "deepseek") model += " via " + names[s.runner];
    var elapsed = s && state === "running" && s.startedAt > 0 ? " · " + Math.max(0, Math.floor((now - s.startedAt) / 60000)) + "m elapsed" : "";
    var meta = s ? model + elapsed + " · " + age(s.updatedAt, now) + (s.source === "log" ? " · local log" : " · reported") : "Waiting for telemetry";
    return '<article class="agent-row" role="button" tabindex="0" data-runner="' + runner + '" aria-label="View ' + names[runner] + ' sessions" data-state="' + esc(state) + '"><div class="agent-row-top"><span class="agent-mark ' + runner + '">' + (runner === "claude" ? "✳" : runner === "codex" ? "⌘" : "D") + '</span><b>' + names[runner] + '</b><span class="agent-badge">' + (labels[state] || "Not connected") + '</span></div>' +
      '<div class="agent-project">' + esc(project) + (sessions.length > 1 ? '<span class="agent-extra"> +' + (sessions.length - 1) + ' sessions</span>' : '') + '</div><div class="agent-task">' + esc(task) + '</div><div class="agent-meta">' + esc(meta) + '</div></article>';
  }
  function render(data) {
    latest = data;
    var enabled = !!data;
    document.body.classList.toggle("agent-mode", enabled);
    el("agent-desk").hidden = !enabled;
    if (!enabled) return;
    var now = data.updatedAt || Date.now(), all = data.sessions || [];
    var attention = all.filter(function (s) { var st = effective(s, now); return st === "waiting" || st === "failed" || (st === "stale" && s.reportedState === "waiting"); });
    var running = all.filter(function (s) { return effective(s, now) === "running"; }).length;
    el("agent-live").textContent = data.loading ? "Reading activity…" : running + " working";
    el("agent-attention").className = attention.length ? "needs-you" : "all-clear";
    el("agent-attention").textContent = attention.length ? attention.length + " need attention · " + names[attention[0].runner] + " / " + (attention[0].project || "Local session") : "No reported blockers";
    html("agent-rows", ["claude", "codex", "deepseek"].map(function (r) { return row(r, all, now); }).join(""));
    html("agent-results", (data.recent || []).slice(0, 2).map(function (s) {
      return '<div class="agent-result"><span class="result-mark ' + esc(s.state) + '">' + (s.state === "completed" ? "✓" : "!") + '</span><div><b>' + esc(s.project || names[s.runner]) + '</b><span>' + esc(s.task) + '</span></div><time>' + esc(age(s.updatedAt, now)) + '</time></div>';
    }).join("") || '<div class="agent-empty">Completed turns and reported results appear here.</div>');
    el("agent-footnote").textContent = data.issues && data.issues.length ? data.issues.join(" · ") : "Local metadata · observed ≠ confirmed status";
  }
  function disconnected() {
    if (!document.body.classList.contains("agent-mode")) return;
    el("agent-live").textContent = "Connection lost";
    el("agent-attention").className = "needs-you";
    el("agent-attention").textContent = "Mac unreachable · showing last known activity";
    Array.prototype.forEach.call(document.querySelectorAll('.agent-row[data-state="running"], .agent-row[data-state="waiting"]'), function (r) {
      r.setAttribute("data-state", "stale"); r.querySelector(".agent-badge").textContent = "Last known";
    });
  }
  function detail(runner) {
    var all = latest && latest.sessions || [], now = latest && latest.updatedAt || Date.now();
    var sessions = all.filter(function (s) { return !runner || belongs(s, runner); });
    return sessions.map(function (s) {
      var state = effective(s, now);
      return '<div class="agent-detail"><b>' + esc(s.project || names[s.runner]) + '</b><span class="agent-badge">' + esc(labels[state] || state) + '</span>' +
        '<p>' + esc(s.task) + '</p><small>' + esc(names[s.runner] + ' · ' + (s.model || 'Model unavailable') + ' · ' + age(s.updatedAt, now)) +
        '</small><p><small>' + esc(s.source === 'log' ? 'Local log observation' : 'Explicit agent report') + ' · Session ' + esc(s.id) + '</small></p></div>';
    }).join('') || '<p class="agent-empty">No recent sessions. Connect this runner to report activity.</p>';
  }
  function openRow(event) {
    if (event.type === "keydown" && event.key !== "Enter" && event.key !== " ") return;
    var row = event.target.closest("[data-runner]");
    if (row && window.PlinthSheets) {
      if (event.type === "keydown") event.preventDefault();
      window.PlinthSheets.open("agents", { runner: row.getAttribute("data-runner") });
    }
  }
  el("agent-rows").addEventListener("click", openRow);
  el("agent-rows").addEventListener("keydown", openRow);
  window.AgentDesk = { render: render, disconnected: disconnected, detail: detail };
}());
