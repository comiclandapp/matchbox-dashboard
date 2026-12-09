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
  // Which of the three desks a session reports under; Claude Code sessions running DeepSeek count as DeepSeek.
  function group(s) { return belongs(s, "deepseek") ? "deepseek" : s.runner; }
  // A finished turn is a result, not a live status. An old failure must not sit at the
  // top of the desk or count as "needs you" after the session ended — the task it
  // belonged to may already be merged. Only a fresh terminal state is still current.
  var RESULT_FRESH_MS = 15 * 60 * 1000;
  function terminal(st) { return st === "completed" || st === "failed" || st === "stopped"; }
  function fresh(s, now) { return now - (s.updatedAt || 0) <= RESULT_FRESH_MS; }
  function needsAttention(s, now) {
    var st = effective(s, now);
    if (st === "failed") return fresh(s, now);
    return st === "waiting" || (st === "stale" && s.reportedState === "waiting");
  }
  // Prefer an actionable session, then work in progress, then the newest observation.
  function rank(s, now) { return needsAttention(s, now) ? 0 : effective(s, now) === "running" ? 1 : 2; }
  // Live desk rows show current activity; aged terminal sessions stay in Recent results.
  function live(s, now) { var st = effective(s, now); return !terminal(st) || fresh(s, now); }
  function row(runner, s, now) {
    var state = s ? effective(s, now) : "unknown";
    var label = names[runner] || runner || "Agent";
    var project = s ? (s.project || "Local session") : "No recent session";
    var task = s ? s.task : runner === "deepseek" ? "Connect a runner to report activity" : "Listening for local activity";
    var model = s && s.model ? s.model : "Model unavailable";
    if (s && runner === "deepseek" && s.runner !== "deepseek") model += " via " + names[s.runner];
    var elapsed = s && state === "running" && s.startedAt > 0 ? " · " + Math.max(0, Math.floor((now - s.startedAt) / 60000)) + "m elapsed" : "";
    var meta = s ? model + elapsed + " · " + age(s.updatedAt, now) + (s.source === "log" ? " · local log" : " · reported") : "Waiting for telemetry";
    var mark = runner === "claude" ? "✳" : runner === "codex" ? "⌘" : runner === "deepseek" ? "D" : "•";
    return '<article class="agent-row" role="button" tabindex="0" data-runner="' + esc(runner) + '" aria-label="View ' + esc(label) + ' sessions" data-state="' + esc(state) + '"><div class="agent-row-top"><span class="agent-mark ' + esc(runner) + '">' + mark + '</span><b>' + esc(label) + '</b><span class="agent-badge">' + (labels[state] || "Not connected") + '</span></div>' +
      '<div class="agent-project">' + esc(project) + '</div><div class="agent-task">' + esc(task) + '</div><div class="agent-meta">' + esc(meta) + '</div></article>';
  }
  function render(data) {
    latest = data;
    var enabled = !!data;
    document.body.classList.toggle("agent-mode", enabled);
    el("agent-desk").hidden = !enabled;
    if (!enabled) return;
    var now = data.updatedAt || Date.now(), all = (data.sessions || []).filter(function (s) { return live(s, now); });
    var attention = all.filter(function (s) { return needsAttention(s, now); });
    var running = all.filter(function (s) { return effective(s, now) === "running"; }).length;
    el("agent-live").textContent = data.loading ? "Reading activity…" : running + " working";
    el("agent-attention").className = attention.length ? "needs-you" : "all-clear";
    el("agent-attention").textContent = attention.length ? attention.length + " need attention · " + names[attention[0].runner] + " / " + (attention[0].project || "Local session") : "No reported blockers";
    // One row per session, most actionable first. The list scrolls; a desk with no session keeps a quiet row.
    var rows = all.slice().sort(function (a, b) { return rank(a, now) - rank(b, now) || b.updatedAt - a.updatedAt; }).map(function (s) { return row(group(s), s, now); });
    ["claude", "codex", "deepseek"].forEach(function (r) {
      if (!all.some(function (s) { return group(s) === r; })) rows.push(row(r, null, now));
    });
    // Ages change every poll; keep the reader where they scrolled to instead of snapping back to the top.
    var list = el("agent-rows"), scrolled = list.scrollTop;
    html("agent-rows", rows.join(""));
    if (scrolled) list.scrollTop = scrolled;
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
