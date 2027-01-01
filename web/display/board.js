(function () {
  "use strict";
  var enabled = false, timer = null, busy = false, data = null, selected = "doing", pinned = false, lastError = "";
  var groups = [["doing", "In progress"], ["review", "Review"], ["blocked", "Blocked"], ["todo", "To do"]];
  var labels = { doing: "In progress", review: "In review", blocked: "Blocked", todo: "To do", next: "Next", postponed: "Postponed" };
  function el(id) { return document.getElementById(id); }
  function esc(s) { return String(s == null ? "" : s).replace(/[&<>"']/g, function (c) { return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]; }); }
  function html(id, value) { if (el(id).innerHTML !== value) el(id).innerHTML = value; }
  function pretty(s) { return String(s == null ? "" : s).replace(/[-_]+/g, " ").replace(/\b\w/g, function (m) { return m.toUpperCase(); }); }
  // Every active card must land on a tab. The four canonical buckets keep their
  // order and labels; a status the board starts emitting later (or a legacy
  // bucket such as next/postponed) gets its own tab instead of disappearing
  // from the tablet while its count still shows in the payload.
  function tabsFor(cards) {
    var tabs = groups.slice(), seen = {};
    groups.forEach(function (g) { seen[g[0]] = true; });
    cards.forEach(function (c) {
      if (!c || !c.status || seen[c.status]) return;
      seen[c.status] = true;
      tabs.push([c.status, labels[c.status] || pretty(c.status)]);
    });
    return tabs;
  }
  // #1447: until someone taps a tab, show the first tab (in tab order) that has
  // cards, so a board with nothing in progress opens on Review, Blocked or To do
  // instead of an empty In progress. A tapped tab stays until the board is reopened.
  function autoSelect(cards) {
    if (pinned) return;
    var tabs = tabsFor(cards);
    for (var i = 0; i < tabs.length; i++) {
      if (cards.some(function (c) { return c && c.status === tabs[i][0]; })) { selected = tabs[i][0]; return; }
    }
    selected = "doing";
  }
  // A scheduled row says when an agent may start. The Mac never acts on this;
  // it is the coordinator's state, shown so the desk can see why a task waits.
  function startTime(c) {
    var t = Date.parse(c.startAfter || "");
    if (isNaN(t)) return null;
    return { at: t, clock: new Date(t).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" }) };
  }
  function remaining(t) {
    var mins = Math.round((t - Date.now()) / 60000);
    if (mins > 90) return "in " + Math.round(mins / 60) + "h";
    if (mins > 0) return "in " + mins + "m";
    return "due";
  }
  function startChip(c) {
    var s = startTime(c);
    if (!s) return "";
    var due = s.at <= Date.now();
    return '<span class="board-task-start' + (due ? ' due' : '') + '">' +
      (due ? "⚠ due " : "⏳ ") + esc(s.clock) + (due ? "" : " · " + esc(remaining(s.at))) +
      (c.hold ? " · " + esc(c.hold) : "") + '</span>';
  }
  function startDetail(c) {
    var s = startTime(c);
    if (!s) return "";
    return (s.at <= Date.now() ? "Due " : "Earliest start ") + s.clock +
      (s.at <= Date.now() ? "" : " (" + remaining(s.at) + ")") +
      (c.hold ? " · " + c.hold : "");
  }
  function render() {
    if (!enabled) return;
    var counts = data && data.counts || {}, cards = data && data.cards || [];
    autoSelect(cards);
    html("board-tabs", tabsFor(cards).map(function (g) {
      return '<button type="button" data-status="' + esc(g[0]) + '" aria-pressed="' + (selected === g[0]) + '">' + esc(g[1]) + '<b>' + (counts[g[0]] || 0) + '</b></button>';
    }).join(""));
    var stale = data && data.checkedAt && Date.now() - data.checkedAt > 90000;
    el("board-message").textContent = lastError || (data && data.error) || (stale ? "No recent refresh · showing last loaded tasks" : "");
    el("board-message").hidden = !el("board-message").textContent;
    var visible = cards.filter(function (c) { return c.status === selected; }).sort(function (a, b) { return Number(b.id) - Number(a.id); });
    html("board-tasks", visible.map(function (c) {
      return '<button type="button" class="board-task" data-task="' + esc(c.id) + '"><span class="board-task-meta"><b>#' + esc(c.id) + '</b><span>' + esc(c.platform) + '</span></span>' +
        '<span class="board-task-title">' + esc(c.title) + '</span><span class="board-task-owner">' + esc(c.owner === "-" ? "Unassigned" : c.owner) + '</span>' + startChip(c) + '</button>';
    }).join("") || '<div class="board-empty">' + (!data || data.loading ? "Reading your board…" : "No " + (labels[selected] || selected).toLowerCase() + " tasks") + '</div>');
    var checked = data && data.checkedAt ? new Date(data.checkedAt).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" }) : "—";
    el("board-footnote").textContent = "NAS board · " + (data && data.total || 0) + " tasks · checked " + checked;
  }
  function poll() {
    clearTimeout(timer);
    if (!enabled || busy) return;
    busy = true; el("board-refresh").disabled = true;
    var request = new XMLHttpRequest();
    request.open("GET", "/api/board"); request.timeout = 8000;
    function finish() { busy = false; el("board-refresh").disabled = false; if (enabled) timer = setTimeout(poll, 15000); }
    request.onload = function () {
      try {
        if (request.status !== 200) throw Error("Board unavailable");
        var fresh = JSON.parse(request.responseText);
        if (fresh.disabled) { enable(false); finish(); return; }
        if (!Array.isArray(fresh.cards)) throw Error("Invalid board response");
        data = fresh; lastError = "";
      } catch (_) { lastError = "Board unavailable · showing last loaded tasks"; }
      render(); finish();
    };
    request.onerror = request.ontimeout = function () { lastError = "Mac unreachable · showing last loaded tasks"; render(); finish(); };
    request.send();
  }
  function enable(on) {
    if (on === enabled) return;
    enabled = on; document.body.classList.toggle("board-mode", on); el("task-board").hidden = !on;
    if (window.PlinthCore && window.PlinthCore.sizeCanvases) setTimeout(window.PlinthCore.sizeCanvases, 60);
    if (on) { pinned = false; render(); poll(); } else { clearTimeout(timer); }
  }
  function detail(id) {
    var c = data && data.cards.filter(function (c) { return c.id === id; })[0];
    if (!c) return '<p class="board-empty">Task is no longer in the active board.</p>';
    return '<div class="board-detail"><div class="agent-eyebrow">TASK #' + esc(c.id) + ' · ' + esc(labels[c.status] || c.status) + '</div><h2>' + esc(c.title) + '</h2><p>' +
      esc(c.platform + ' · ' + (c.owner === '-' ? 'Unassigned' : c.owner)) + '</p><p class="board-branch">' + esc(c.branch === '-' ? '' : c.branch) +
      '</p>' + (startDetail(c) ? '<p class="board-start">' + esc(startDetail(c)) + '</p>' : '') +
      '<div class="board-notes">' + esc(c.notes || 'No notes yet.') + '</div><small>Latest board notes, limited to 1,800 characters. Full board: board.comicland.net</small></div>';
  }
  el("board-tabs").addEventListener("click", function (e) {
    var b = e.target.closest("[data-status]"); if (b) { selected = b.getAttribute("data-status"); pinned = true; render(); }
  });
  el("board-tasks").addEventListener("click", function (e) {
    var b = e.target.closest("[data-task]");
    if (b && window.PlinthSheets) window.PlinthSheets.open("board", { id: b.getAttribute("data-task") });
  });
  el("board-refresh").addEventListener("click", poll);
  window.BoardDesk = { enable: enable, detail: detail, disconnected: function () { if (enabled) { lastError = "Mac unreachable · showing last loaded tasks"; render(); } } };
}());
