// Dev-harness driver: a mock extension (model + view + update in JS) that exercises the
// widget vocabulary with no server. The no-server fallback demo and fast widget-iteration
// surface.
//
// Exercises the whole loop including live push: a fake per-block height tick mutates the
// model and re-renders, like an extension calling ces.ui.push() on a spontaneous state
// change. The real model/view/update lives in Lua; the harness stands in and targets the
// identical wire frames.

(function () {
  "use strict";

  // ---- the mock extension: model + view(model) + update(event, model) -----
  function initialModel() {
    return {
      chain: "hyle-hello",
      height: 41,
      running: false,
      tick: 0,
      series: [34, 36, 35, 38, 40, 39, 41, 43, 42, 44, 46, 45, 47, 49, 48, 50],
      peers: [
        ["node-a", "34.10.2.1", "in-sync", "12ms"],
        ["node-b", "34.10.2.7", "in-sync", "18ms"],
        ["node-c", "51.20.9.4", "syncing", "44ms"],
        ["node-d", "51.20.9.9", "in-sync", "9ms"]
      ],
      selectedPeer: null,
      // active tab, held in the model so it survives live-push re-renders.
      activeTab: "overview",
      // config form model
      pace: "1000",
      mode: "balanced",
      note: "",
      autostart: true,
      pass: "",
      // live-push feed
      log: ["boot: hyle-hello", "state: stopped", "peers: 4 discovered"],
      lastAction: null
    };
  }
  var model = initialModel();

  function memUsage(m) {
    // deterministic 0..1 wave for the progress bar demo
    return 0.45 + 0.25 * Math.sin(m.height / 4) + (m.running ? 0.12 : 0);
  }
  function clamp01(x) { return x < 0 ? 0 : x > 1 ? 1 : x; }

  function view(m) {
    var mem = clamp01(memUsage(m));
    var stateBadge = m.running
      ? ["badge", { tone: "ok" }, "running"]
      : ["badge", { tone: "warn" }, "stopped"];

    return ["card", { title: m.chain, subtitle: "Mene widget showcase — dev harness",
                      tone: m.running ? "ok" : "default" },

      // top summary row: stats + live badge
      ["row", { gap: 12, wrap: true },
        ["stat", { label: "height", value: m.height, delta: "+" + m.tick + " blocks" }],
        ["stat", { label: "state", value: m.running ? "up" : "down",
                   tone: m.running ? "ok" : "warn" }],
        ["stat", { label: "peers", value: m.peers.length }],
        ["stat", { label: "tip", value: "0x3c..77", tone: "default" }],
        ["spacer", { size: 12 }],
        stateBadge],

      ["divider"],

      // tabs — each panel shows a family of widgets. `active` comes from the model so the
      // selected tab survives live-push re-renders.
      ["tabs", { active: m.activeTab, on: "tab" },

        // ---- overview: chart family + kv + progress + log ----
        ["tab", { id: "overview", label: "Overview" },
          ["heading", { level: 3 }, "Block production"],
          ["chart", { kind: "line", data: m.series, width: 560, height: 120 }],
          ["row", { gap: 16, wrap: true },
            ["stack", { gap: 6 },
              ["text", { tone: "muted" }, "sparkline"],
              ["chart", { kind: "sparkline", data: m.series, width: 200, height: 40 }]],
            ["stack", { gap: 6 },
              ["text", { tone: "muted" }, "bar"],
              ["chart", { kind: "bar", data: m.series.slice(-8), width: 200, height: 60 }]]],
          ["divider"],
          ["grid", { cols: 2, gap: 16 },
            ["kv", { rows: [
              ["chain", m.chain],
              ["height", m.height],
              ["genesis", "0x9f..a1"],
              ["head", "0x3c..77"],
              ["mode", m.mode]] }],
            ["stack", { gap: 10 },
              ["progress", { label: "memory", value: mem,
                             tone: mem > 0.85 ? "err" : mem > 0.7 ? "warn" : "ok" }],
              ["progress", { label: "sync", value: m.running ? 1 : 0.62, tone: "ok" }],
              ["progress", { label: "disk", value: 0.38 }]]],
          ["divider"],
          ["heading", { level: 4 }, "Event log (live)"],
          ["log", { lines: m.log, height: 140, follow: true }]],

        // ---- peers: clickable table + selection alert ----
        ["tab", { id: "peers", label: "Peers" },
          ["heading", { level: 3 }, "Connected peers"],
          ["text", { tone: "muted" }, "Click a row to inspect (emits a table row event)."],
          ["table", { on: "peer", cols: ["node", "address", "status", "latency"],
                      rows: m.peers }],
          m.selectedPeer != null
            ? ["alert", { tone: "info", title: "Selected peer" },
                "row " + m.selectedPeer + " — " + m.peers[m.selectedPeer][0] +
                " @ " + m.peers[m.selectedPeer][1]]
            : ["alert", { tone: "info" }, "No peer selected."]],

        // ---- controls: buttons + config form (all field kinds) ----
        ["tab", { id: "controls", label: "Controls" },
          ["section", { title: "Node control" },
            ["row", { gap: 8, wrap: true },
              ["button", { on: "start", kind: "primary", disabled: m.running }, "Start"],
              ["button", { on: "stop", disabled: !m.running }, "Stop"],
              ["button", { on: "restart", kind: "ghost" }, "Restart"],
              ["button", { on: "wipe", kind: "danger",
                           confirm: "Wipe all chain data? This cannot be undone." }, "Wipe"]],
            m.lastAction
              ? ["text", { tone: "muted" }, "last action: " + m.lastAction]
              : null],
          ["divider"],
          ["section", { title: "Configuration" },
            ["form", { on: "save" },
              ["field", { name: "pace", kind: "number", label: "block pace (ms)",
                          value: m.pace, placeholder: "1000" }],
              ["select", { name: "mode", label: "mode", value: m.mode, options: [
                ["fast", "Fast"], ["balanced", "Balanced"], ["safe", "Safe"]] }],
              ["field", { name: "pass", kind: "password", label: "admin secret",
                          placeholder: "••••••" }],
              ["field", { name: "note", kind: "textarea", label: "operator note",
                          value: m.note, placeholder: "notes for this run…" }],
              ["checkbox", { name: "autostart", label: "auto-start on boot",
                             checked: m.autostart }],
              ["submit", { kind: "primary" }, "Save config"]]],
          ["divider"],
          ["section", { title: "Live inputs (change events, no form)" },
            ["row", { gap: 12, wrap: true },
              ["select", { name: "mode", label: "quick mode", value: m.mode, on: "setmode",
                           options: [["fast", "Fast"], ["balanced", "Balanced"], ["safe", "Safe"]] }],
              ["checkbox", { name: "running", label: "running", checked: m.running,
                             on: "toggle" }]]]],

        // ---- gallery: display widgets + alerts + code ----
        ["tab", { id: "gallery", label: "Gallery" },
          ["heading", { level: 3 }, "Text tones"],
          ["row", { gap: 10, wrap: true },
            ["text", {}, "default"],
            ["text", { tone: "muted" }, "muted"],
            ["text", { tone: "strong" }, "strong"],
            ["text", { tone: "code" }, "code()"],
            ["text", { tone: "ok" }, "ok"],
            ["text", { tone: "warn" }, "warn"],
            ["text", { tone: "err" }, "err"]],
          ["heading", { level: 3 }, "Badges"],
          ["row", { gap: 8, wrap: true },
            ["badge", {}, "default"],
            ["badge", { tone: "ok" }, "ok"],
            ["badge", { tone: "warn" }, "warn"],
            ["badge", { tone: "err" }, "err"],
            ["badge", { tone: "info" }, "info"]],
          ["heading", { level: 3 }, "Alerts"],
          ["stack", { gap: 8 },
            ["alert", { tone: "info", title: "Info" }, "Informational banner."],
            ["alert", { tone: "ok", title: "Success" }, "Operation completed."],
            ["alert", { tone: "warn", title: "Warning" }, "Disk usage is high."],
            ["alert", { tone: "err", title: "Error" }, "Peer node-c failed to sync."]],
          ["heading", { level: 3 }, "Code"],
          ["code", { lang: "lua" },
            "local app = mene.app{\n  model = { height = 0 },\n  view  = function(m) return mene.stat{label='h',value=m.height} end,\n}"],
          ["heading", { level: 3 }, "Escaping check (must render as literal text)"],
          ["text", {}, "<script>alert('xss')</script> & <b>bold</b> \"quotes\""],
          ["heading", { level: 3 }, "Unknown widget (must render a visible error)"],
          ["boguswidget", { foo: 1 }, "should not appear as markup"]]]];
  }

  function update(event, m) {
    switch (event.on) {
      case "start":
        m.running = true; m.lastAction = "start";
        m.log = m.log.concat("cmd: start -> running").slice(-40); break;
      case "stop":
        m.running = false; m.lastAction = "stop";
        m.log = m.log.concat("cmd: stop -> stopped").slice(-40); break;
      case "restart":
        m.lastAction = "restart";
        m.log = m.log.concat("cmd: restart").slice(-40); break;
      case "wipe":
        m.lastAction = "wipe (confirmed)"; m.height = 0; m.running = false;
        m.series = [0]; m.log = m.log.concat("cmd: WIPE — chain reset").slice(-40); break;
      case "save":
        m.pace = event.value.pace; m.mode = event.value.mode;
        m.note = event.value.note; m.autostart = !!event.value.autostart;
        m.pass = ""; m.lastAction = "save config";
        m.log = m.log.concat("config saved: pace=" + m.pace + " mode=" + m.mode +
          " autostart=" + m.autostart).slice(-40); break;
      case "setmode":
        m.mode = event.value;
        m.log = m.log.concat("mode -> " + m.mode).slice(-40); break;
      case "toggle":
        m.running = !!event.value;
        m.log = m.log.concat("running -> " + m.running).slice(-40); break;
      case "peer":
        m.selectedPeer = event.value.row;
        m.log = m.log.concat("inspect peer " + m.peers[event.value.row][0]).slice(-40); break;
      case "tab":
        m.activeTab = event.value.tab;
        m.log = m.log.concat("tab -> " + event.value.tab).slice(-40); break;
      default:
        m.log = m.log.concat("unhandled: " + event.on).slice(-40);
    }
    return m;
  }

  // spontaneous state change (the per-block tick, standing in for ces.ui.push()).
  function tickModel(m) {
    m.tick += 1;
    if (m.running || m.height > 0) m.height += 1;
    m.series = m.series.concat(m.height).slice(-40);
    if (m.height % 3 === 0) m.log = m.log.concat("block " + m.height + " sealed").slice(-40);
    return m;
  }

  // ---- harness wiring -----------------------------------------------------
  var panel = document.getElementById("panel");
  var logEl = document.getElementById("eventlog");
  var modelBox = document.getElementById("model");

  function logLine(cls, text) {
    var span = document.createElement("div");
    span.className = cls;
    span.textContent = text;
    logEl.appendChild(span);
    logEl.scrollTop = logEl.scrollHeight;
  }

  // server->browser "render" frame. Logs the framed envelope too.
  function pushRender(reason) {
    var tree = view(model);
    Mene.mountPanel(panel, tree, onEvent);
    modelBox.value = JSON.stringify(model, null, 2);
    if (reason) logLine("ev-in", "← {type:\"render\"} " + reason);
  }

  // browser->server "event" frame -> update -> auto re-render.
  function onEvent(ev) {
    logLine("ev-out", "→ {type:\"event\", event:" + JSON.stringify(ev) + "}");
    model = update(ev, model);
    pushRender("(after update: " + ev.on + ")");
  }

  var timer = null;
  function tick() {
    model = tickModel(model);
    pushRender("(spontaneous push, height=" + model.height + ")");
  }

  document.getElementById("btn-tick").onclick = tick;
  document.getElementById("btn-live").onclick = function () {
    if (timer) {
      clearInterval(timer); timer = null; this.textContent = "▶ live push";
    } else {
      timer = setInterval(tick, 1000); this.textContent = "⏸ stop";
    }
  };
  document.getElementById("btn-reset").onclick = function () {
    if (timer) {
      clearInterval(timer); timer = null;
      document.getElementById("btn-live").textContent = "▶ live push";
    }
    model = initialModel();
    pushRender("(reset)");
  };

  pushRender("(hello -> initial render)");
})();
