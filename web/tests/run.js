// Render-half unit tests: plain node, zero npm deps (no jsdom, no test runner).
// Run:  node web/tests/run.js         (exits nonzero on any failure)
//
// Covers the DOM-free core (core.js) directly, and the DOM renderer (renderer.js)
// through a tiny inline fake `document`/DOM shim (below), asserting structural output,
// text escaping, and the unknown-type error node with no browser.

"use strict";

var path = require("path");
var S = require(path.join(__dirname, "..", "core.js"));

// ============================ tiny assert harness ==========================
var passed = 0, failed = 0;
var failures = [];

function ok(cond, msg) {
  if (cond) { passed++; }
  else { failed++; failures.push(msg); console.error("  FAIL: " + msg); }
}
function eq(actual, expected, msg) {
  var a = JSON.stringify(actual), e = JSON.stringify(expected);
  ok(a === e, msg + "  (got " + a + ", want " + e + ")");
}
function group(name, fn) {
  console.log("• " + name);
  fn();
}

// ============================ core: node parsing ===========================
group("parseNode — disambiguation (attrs vs first child)", function () {
  // object at index 1 => attrs
  var p = S.parseNode(["card", { title: "hi" }, "body"]);
  ok(p.ok, "object at [1] parses ok");
  eq(p.type, "card", "type is index 0");
  eq(p.attrs, { title: "hi" }, "attrs = the object at [1]");
  eq(p.children, ["body"], "children start after attrs");

  // string at index 1 => first child, no attrs
  p = S.parseNode(["text", "hello"]);
  eq(p.attrs, {}, "string at [1] => no attrs (empty)");
  eq(p.children, ["hello"], "string at [1] => it is the first child");

  // array at index 1 => first child (a node), no attrs
  p = S.parseNode(["row", ["button", "A"], ["button", "B"]]);
  eq(p.attrs, {}, "array at [1] => no attrs");
  eq(p.children.length, 2, "array at [1] => first child; two children total");

  // number / bool at index 1 => first child
  eq(S.parseNode(["text", 42]).children, [42], "number at [1] => child");
  eq(S.parseNode(["text", true]).children, [true], "bool at [1] => child");

  // empty {} at index 1 is attrs
  p = S.parseNode(["divider", {}]);
  eq(p.attrs, {}, "empty {} at [1] => attrs (still empty map)");
  eq(p.children, [], "empty {} at [1] => no children");

  // null/undefined children are skipped (Lua `cond and node or nil`)
  p = S.parseNode(["stack", { gap: 4 }, "a", null, "b", undefined, "c"]);
  eq(p.children, ["a", "b", "c"], "null/undefined children skipped");

  // null child directly after type (no attrs) still skipped
  p = S.parseNode(["stack", null, "x"]);
  eq(p.attrs, {}, "null at [1] is not attrs");
  eq(p.children, ["x"], "null at [1] is a skipped child");

  // node with only a type
  p = S.parseNode(["divider"]);
  ok(p.ok && p.type === "divider", "type-only node ok");
  eq(p.children, [], "type-only node has no children");
});

group("parseNode — malformed nodes", function () {
  ok(!S.parseNode("nope").ok, "string is not a node");
  ok(!S.parseNode(null).ok, "null is not a node");
  ok(!S.parseNode(42).ok, "number is not a node");
  ok(!S.parseNode({}).ok, "object is not a node");
  ok(!S.parseNode([]).ok, "empty array is malformed (no type)");
  ok(!S.parseNode([123, {}]).ok, "non-string type is malformed");
  ok(!S.parseNode([{ a: 1 }]).ok, "object at [0] is malformed");
});

// ============================ core: known types ============================
group("isKnownType — closed vocabulary", function () {
  ["card", "row", "stack", "grid", "tabs", "tab", "section", "divider", "spacer",
   "text", "heading", "badge", "stat", "kv", "table", "chart", "progress", "log",
   "code", "alert",
   // monitoring tier
   "gauge", "metric", "timeseries", "netgraph",
   "button", "form", "field", "select", "checkbox", "submit"
  ].forEach(function (t) { ok(S.isKnownType(t), "known: " + t); });
  ok(!S.isKnownType("blink"), "unknown: blink");
  ok(!S.isKnownType("script"), "unknown: script");
  ok(!S.isKnownType(""), "unknown: empty string");
  // 27 v1 widgets + 4 monitoring-tier widgets = 31.
  eq(S.WIDGET_TYPES.length, 31, "exactly 31 widgets (27 v1 + 4 monitoring)");
});

// ============================ core: text helpers ===========================
group("textOf — scalar normalization", function () {
  eq(S.textOf("x"), "x", "string passthrough");
  eq(S.textOf(42), "42", "number -> string");
  eq(S.textOf(0), "0", "zero -> \"0\"");
  eq(S.textOf(true), "true", "true -> \"true\"");
  eq(S.textOf(false), "false", "false -> \"false\"");
  eq(S.textOf(null), "", "null -> empty");
  eq(S.textOf(undefined), "", "undefined -> empty");
});

group("escapeText — HTML entity escaping (defense-in-depth helper)", function () {
  eq(S.escapeText("<b>"), "&lt;b&gt;", "angle brackets escaped");
  eq(S.escapeText("a & b"), "a &amp; b", "ampersand escaped");
  eq(S.escapeText('"q"'), "&quot;q&quot;", "double quote escaped");
  eq(S.escapeText("it's"), "it&#39;s", "single quote escaped");
  eq(S.escapeText("<script>alert(1)</script>"),
     "&lt;script&gt;alert(1)&lt;/script&gt;", "script tag neutralized");
  eq(S.escapeText("plain"), "plain", "plain text untouched");
});

group("enumClass — whitelist mapping (never arbitrary classes)", function () {
  eq(S.enumClass("tone", "ok"), "ok", "whitelisted tone maps");
  eq(S.enumClass("tone", "evil"), null, "non-whitelisted tone -> null");
  eq(S.enumClass("kind", "primary"), "primary", "whitelisted kind maps");
  eq(S.enumClass("align", "between"), "between", "whitelisted align maps");
  eq(S.enumClass("align", "top"), null, "non-whitelisted align -> null");
  eq(S.enumClass("bogus", "x"), null, "unknown enum group -> null");
  eq(S.enumClass("tone", "'; DROP"), null, "injection-shaped value -> null");
});

// ============================ core: form collection ========================
group("collectFormValue — submit value shaping", function () {
  var v = S.collectFormValue([
    { kind: "field", name: "key", value: "block_pace_ms" },
    { kind: "field", name: "value", value: "1000" }
  ]);
  eq(v, { key: "block_pace_ms", value: "1000" }, "fields -> string map");

  // number-kind field still sent as string form
  eq(S.collectFormValue([{ kind: "field", name: "n", value: 1000 }]),
     { n: "1000" }, "number field value coerced to string");

  // checkbox -> boolean
  eq(S.collectFormValue([
    { kind: "checkbox", name: "on", checked: true },
    { kind: "checkbox", name: "off", checked: false }
  ]), { on: true, off: false }, "checkbox -> boolean");

  // select -> selected value string
  eq(S.collectFormValue([{ kind: "select", name: "mode", value: "safe" }]),
     { mode: "safe" }, "select -> value string");

  // unnamed descriptors skipped
  eq(S.collectFormValue([
    { kind: "field", name: "", value: "x" },
    { kind: "field", value: "y" },
    { kind: "field", name: "z", value: "z" }
  ]), { z: "z" }, "descriptors without a name are skipped");

  // later duplicate name overwrites earlier
  eq(S.collectFormValue([
    { kind: "field", name: "d", value: "1" },
    { kind: "field", name: "d", value: "2" }
  ]), { d: "2" }, "duplicate name -> last wins");

  // missing value -> empty string
  eq(S.collectFormValue([{ kind: "field", name: "e" }]),
     { e: "" }, "missing field value -> empty string");

  eq(S.collectFormValue([]), {}, "empty form -> empty object");
});

// ============================ core: event-JSON =============================
group("event builders — one {on,value} shape per interaction", function () {
  eq(S.eventButton("start"), { on: "start", value: null }, "button -> value null");

  eq(S.eventSubmit("put", { key: "x", value: "y" }),
     { on: "put", value: { key: "x", value: "y" } }, "form submit -> named field map");
  eq(S.eventSubmit("put"), { on: "put", value: {} }, "form submit with no fields -> {}");

  eq(S.eventChange("setname", "abc"), { on: "setname", value: "abc" }, "field change -> scalar");
  eq(S.eventChange("setnum", 5), { on: "setnum", value: "5" }, "field change coerces to string");
  eq(S.eventChange("x", null), { on: "x", value: "" }, "field change null -> empty string");

  eq(S.eventToggle("flag", true), { on: "flag", value: true }, "checkbox -> true");
  eq(S.eventToggle("flag", 0), { on: "flag", value: false }, "checkbox coerces truthiness -> bool");

  eq(S.eventRow("peer", 3), { on: "peer", value: { row: 3 } }, "table row -> {row:i}");
  eq(S.eventRow("peer", "2"), { on: "peer", value: { row: 2 } }, "table row index coerced to int");
  // A >2^31 index must not wrap.
  eq(S.eventRow("peer", 3000000000), { on: "peer", value: { row: 3000000000 } },
     "C10: huge row index preserved (Math.trunc, not 32-bit | 0)");
  eq(S.eventRow("peer", 4.9), { on: "peer", value: { row: 4 } }, "C10: fractional index truncated");

  eq(S.eventTab("nav", "peers"), { on: "nav", value: { tab: "peers" } }, "tabs select -> {tab:id}");
  eq(S.eventTab("nav", 1), { on: "nav", value: { tab: "1" } }, "tab id coerced to string");
});

// =================== renderer: inline fake DOM shim ========================
// Just enough of document/Element for renderTree. Not a real DOM (no layout, no CSS) but
// structurally faithful (tag, classes, attrs, style, text, children) so the renderer's
// output tree can be asserted.
function makeFakeDom() {
  function Node(tag, ns) {
    this.tagName = tag ? tag.toUpperCase() : tag;
    this.ns = ns || null;
    this.childNodes = [];
    this.attributes = {};
    this.style = {};
    this._className = "";
    this._text = null;         // set when textContent assigned or a text node
    this.isTextNode = false;
    var self = this;
    this.classList = {
      add: function () {
        var cs = self._classArr();
        for (var i = 0; i < arguments.length; i++) if (cs.indexOf(arguments[i]) < 0) cs.push(arguments[i]);
        self._className = cs.join(" ");
      },
      toggle: function (c, on) {
        var cs = self._classArr(), has = cs.indexOf(c) >= 0;
        var want = (arguments.length > 1) ? !!on : !has;
        if (want && !has) cs.push(c); else if (!want && has) cs.splice(cs.indexOf(c), 1);
        self._className = cs.join(" ");
      },
      contains: function (c) { return self._classArr().indexOf(c) >= 0; }
    };
  }
  Node.prototype._classArr = function () {
    return this._className ? this._className.split(/\s+/).filter(Boolean) : [];
  };
  Object.defineProperty(Node.prototype, "className", {
    get: function () { return this._className; },
    set: function (v) { this._className = v == null ? "" : String(v); }
  });
  // `.value`: for a <select>, reflect the selected <option> (real-DOM behavior the
  // renderer relies on: it marks options .selected but never sets select.value). For every
  // other element it is a plain stored property.
  Object.defineProperty(Node.prototype, "value", {
    get: function () {
      if (this.tagName === "SELECT") {
        var opts = this.childNodes.filter(function (c) { return c.tagName === "OPTION"; });
        for (var i = 0; i < opts.length; i++) if (opts[i].selected) return opts[i]._value || "";
        return opts.length ? (opts[0]._value || "") : "";  // default: first option
      }
      return this._value == null ? "" : this._value;
    },
    set: function (v) {
      if (this.tagName === "SELECT") {
        var opts = this.childNodes.filter(function (c) { return c.tagName === "OPTION"; });
        opts.forEach(function (o) { o.selected = (o._value === String(v)); });
      }
      this._value = v == null ? "" : String(v);
    }
  });
  // A bare text node (like document.createTextNode), so the textContent setter can model
  // real-DOM semantics: assigning textContent replaces all children with a single text
  // node carrying the string.
  function mkText(t) {
    var n = new Node(null); n.isTextNode = true; n._text = t == null ? "" : String(t); return n;
  }
  Object.defineProperty(Node.prototype, "textContent", {
    get: function () {
      if (this.isTextNode) return this._text;
      return this.childNodes.map(function (c) { return c.textContent; }).join("");
    },
    set: function (v) {
      // On a text node, textContent sets the character data (real-DOM semantics — a text
      // node has no children). On an element, it replaces children with one text node.
      if (this.isTextNode) { this._text = v == null ? "" : String(v); return; }
      for (var i = 0; i < this.childNodes.length; i++) this.childNodes[i].parentNode = null;
      this.childNodes = [mkText(v)];
      this.childNodes[0].parentNode = this;
    }
  });
  // nodeValue: the reconciler updates text nodes via nodeValue (real-DOM). On a text node
  // it is the character data; on an element it is null (real-DOM). Mirrors _text.
  Object.defineProperty(Node.prototype, "nodeValue", {
    get: function () { return this.isTextNode ? this._text : null; },
    set: function (v) { if (this.isTextNode) this._text = v == null ? "" : String(v); }
  });
  // nodeType: 3 for text nodes, 1 for elements (enough for the reconciler's isText()).
  Object.defineProperty(Node.prototype, "nodeType", {
    get: function () { return this.isTextNode ? 3 : 1; }
  });
  // Detach a node from its current parent (real-DOM insert/append/replace move nodes
  // rather than duplicate them). Without this, moving an existing child via
  // insertBefore/replaceChild would leave a stale copy in the prior slot.
  function detach(c) {
    var p = c.parentNode;
    if (p) { var i = p.childNodes.indexOf(c); if (i >= 0) p.childNodes.splice(i, 1); c.parentNode = null; }
  }
  Node.prototype.appendChild = function (c) { detach(c); c.parentNode = this; this.childNodes.push(c); return c; };
  Node.prototype.removeChild = function (c) {
    var i = this.childNodes.indexOf(c); if (i >= 0) { this.childNodes.splice(i, 1); c.parentNode = null; } return c;
  };
  // insertBefore(newNode, ref): ref null => append (real-DOM semantics). Detaches
  // newNode from any prior position first (so moving an existing child does not clone).
  Node.prototype.insertBefore = function (c, ref) {
    detach(c);
    c.parentNode = this;
    if (ref == null) { this.childNodes.push(c); return c; }
    var i = this.childNodes.indexOf(ref);
    if (i < 0) this.childNodes.push(c); else this.childNodes.splice(i, 0, c);
    return c;
  };
  // replaceChild(newNode, oldNode): swap oldNode for newNode in place (real-DOM). Used
  // by the reconciler's replace path; detaches newNode from any prior position first.
  Node.prototype.replaceChild = function (newNode, oldNode) {
    var i = this.childNodes.indexOf(oldNode);
    if (i < 0) return oldNode;
    detach(newNode);
    newNode.parentNode = this;
    this.childNodes[i] = newNode;
    oldNode.parentNode = null;
    return oldNode;
  };
  // contains(node): is `node` this element or a descendant? (focus/scope guards.)
  Node.prototype.contains = function (node) {
    for (var n = node; n; n = n.parentNode) if (n === this) return true;
    return false;
  };
  Object.defineProperty(Node.prototype, "firstChild", {
    get: function () { return this.childNodes.length ? this.childNodes[0] : null; }
  });
  // nextSibling: the following child under the same parent (null if last / detached).
  Object.defineProperty(Node.prototype, "nextSibling", {
    get: function () {
      var p = this.parentNode; if (!p) return null;
      var i = p.childNodes.indexOf(this);
      return (i >= 0 && i + 1 < p.childNodes.length) ? p.childNodes[i + 1] : null;
    }
  });
  // namespaceURI: real elements expose this (HTML in the XHTML namespace, SVG in the SVG
  // namespace); createElementNS stashes it on `.ns`. HTML nodes (ns null) report the
  // XHTML namespace so the reconciler's namespace comparison matches the browser.
  Object.defineProperty(Node.prototype, "namespaceURI", {
    get: function () {
      if (this.isTextNode) return null;
      return this.ns || "http://www.w3.org/1999/xhtml";
    }
  });
  Node.prototype.setAttribute = function (k, v) { this.attributes[k] = String(v); };
  Node.prototype.getAttribute = function (k) { return k in this.attributes ? this.attributes[k] : null; };
  Node.prototype.removeAttribute = function (k) { delete this.attributes[k]; };

  // -- focus + text-caret model. focus() records document.activeElement; text-ish inputs
  //    expose selectionStart/End + setSelectionRange so the renderer's caret
  //    capture/restore has real values to move. SELECT/checkbox expose neither
  //    (selectionStart is undefined there), matching the renderer's guards.
  function isTextCaretNode(node) {
    if (node.tagName === "TEXTAREA") return true;
    if (node.tagName !== "INPUT") return false;
    var t = node.type || "text";
    return t === "text" || t === "number" || t === "password" ||
           t === "search" || t === "tel" || t === "url";
  }
  Node.prototype.focus = function () { document.activeElement = this; };
  Node.prototype.blur = function () { if (document.activeElement === this) document.activeElement = null; };
  Node.prototype.setSelectionRange = function (s, e) { this._selStart = s; this._selEnd = e; };
  Object.defineProperty(Node.prototype, "selectionStart", {
    get: function () {
      if (!isTextCaretNode(this)) return undefined;
      return typeof this._selStart === "number" ? this._selStart : this.value.length;
    }
  });
  Object.defineProperty(Node.prototype, "selectionEnd", {
    get: function () {
      if (!isTextCaretNode(this)) return undefined;
      return typeof this._selEnd === "number" ? this._selEnd : this.value.length;
    }
  });

  // -- minimal CSS matcher: supports ONLY the compound selectors the renderer uses:
  //    an optional tag, then any number of `.class`, `[attr]`, `[attr=val]` parts
  //    (no combinators / descendant selectors). Enough to back closest/querySelectorAll.
  function matchesSelector(node, selector) {
    if (node.isTextNode) return false;
    var parts = selector.match(/([a-zA-Z][\w-]*)|(\.[\w-]+)|(\[[^\]]+\])/g) || [];
    for (var i = 0; i < parts.length; i++) {
      var p = parts[i];
      if (p[0] === ".") {
        // SVG fidelity: SVG elements set their class via setAttribute("class",…), not
        // the className/classList path HTML elements use. Match a `.class` selector
        // against EITHER (so closest/querySelectorAll works on the netgraph's <g> nodes).
        if (!nodeHasClass(node, p.slice(1))) return false;
      } else if (p[0] === "[") {
        var body = p.slice(1, -1), eq = body.indexOf("=");
        if (eq < 0) { if (node.getAttribute(body) == null) return false; }
        else {
          var name = body.slice(0, eq), want = body.slice(eq + 1).replace(/^["']|["']$/g, "");
          if (node.getAttribute(name) !== want) return false;
        }
      } else { // tag
        if (node.tagName !== p.toUpperCase()) return false;
      }
    }
    return true;
  }
  // True if `node` carries CSS class `cls`, whether stored via className (HTML) or the
  // class attribute (SVG). Backs the `.class` matcher above.
  function nodeHasClass(node, cls) {
    if (node.classList && node.classList.contains(cls)) return true;
    var attr = node.getAttribute ? node.getAttribute("class") : null;
    return !!attr && (" " + attr + " ").indexOf(" " + cls + " ") >= 0;
  }
  Node.prototype.matches = function (sel) { return matchesSelector(this, sel); };
  Node.prototype.closest = function (sel) {
    var n = this;
    while (n && !n.isTextNode) { if (matchesSelector(n, sel)) return n; n = n.parentNode; }
    return null;
  };
  Node.prototype.querySelectorAll = function (sel) {
    return this.findAll(function (n) { return matchesSelector(n, sel); });
  };
  // helpers used by tests only
  Node.prototype.findAll = function (pred, out) {
    out = out || [];
    for (var i = 0; i < this.childNodes.length; i++) {
      var c = this.childNodes[i];
      if (!c.isTextNode) { if (pred(c)) out.push(c); c.findAll(pred, out); }
    }
    return out;
  };
  // Concatenated text a user would see (identical to textContent for this shim).
  Node.prototype.textDump = function () { return this.textContent; };

  // -- event plumbing: addEventListener + a test-only dispatch(type, targetNode).
  Node.prototype.addEventListener = function (type, fn) {
    (this._listeners || (this._listeners = {}))[type] = (this._listeners[type] || []).concat(fn);
  };
  // Dispatch an event of `type` at `target`, bubbling to this (the root) — mirrors
  // the delegated-listener model the renderer relies on. `extra` merges extra event
  // fields (e.g. { key: "ArrowRight" } for keydown nav tests).
  Node.prototype.dispatch = function (type, target, extra) {
    var ev = { type: type, target: target, defaultPrevented: false,
               preventDefault: function () { this.defaultPrevented = true; } };
    if (extra) for (var k in extra) if (Object.prototype.hasOwnProperty.call(extra, k)) ev[k] = extra[k];
    var fns = (this._listeners && this._listeners[type]) || [];
    for (var i = 0; i < fns.length; i++) fns[i].call(this, ev);
    return ev;
  };

  var document = {
    activeElement: null,
    createElement: function (tag) { return new Node(tag); },
    createElementNS: function (ns, tag) { return new Node(tag, ns); },
    createTextNode: function (t) { return mkText(t); }
  };
  return { document: document, Node: Node };
}

// Load renderer.js against the fake DOM. It is a UMD-ish IIFE keyed off `window`: build a
// global object exposing `document`, `MeneCore`, and `confirm`, run the source with `this`
// bound to it, and read back `this.Mene`.
function loadRenderer(fake) {
  var fs = require("fs");
  var vm = require("vm");
  var src = fs.readFileSync(path.join(__dirname, "..", "renderer.js"), "utf8");
  var sandbox = {
    document: fake.document,
    MeneCore: S,
    confirm: function () { return true; },
    console: console
  };
  sandbox.window = sandbox;      // renderer targets `window`
  sandbox.self = sandbox;
  vm.createContext(sandbox);
  // wrap so top-level `this` === sandbox (the IIFE uses `typeof window ... : this`)
  vm.runInContext("(function(){ " + src + " }).call(this);", sandbox,
                  { filename: "renderer.js" });
  // Expose the sandbox so tests can inject window-level shims (e.g. a mock
  // navigator.clipboard for the copy-button tests).
  loadRenderer.sandbox = sandbox;
  return sandbox.Mene;
}

var fake = makeFakeDom();
var Mene = loadRenderer(fake);

// Load the renderer into a separate sandbox with a controllable animation environment for
// the rAF-parking test: a manual requestAnimationFrame queue, Intersection/Resize observer
// stubs, a fake performance clock, canvas getContext, and host offsetParent. Returns
// handles to drive frames deterministically and inspect the observers.
function loadRendererWithRaf() {
  var fs = require("fs");
  var vm = require("vm");
  var src = fs.readFileSync(path.join(__dirname, "..", "renderer.js"), "utf8");
  var fk = makeFakeDom();
  var Node = fk.Node, document = fk.document;

  // a no-op 2D canvas context exposing everything draw() touches (methods + settable
  // props), so the controller runs without a real canvas.
  function fakeCtx() {
    var noop = function () {};
    return {
      setTransform: noop, clearRect: noop, save: noop, restore: noop,
      beginPath: noop, rect: noop, clip: noop, moveTo: noop, lineTo: noop,
      stroke: noop, fill: noop, arc: noop, closePath: noop,
      createLinearGradient: function () { return { addColorStop: noop }; },
      lineWidth: 1, strokeStyle: "", fillStyle: "", lineJoin: "", lineCap: "",
      shadowColor: "", shadowBlur: 0
    };
  }
  Node.prototype.getContext = function () { return this.__ctx || (this.__ctx = fakeCtx()); };
  // offsetParent: null when the node or any ancestor is hidden (mirrors the real DOM, where
  // a display:none ancestor makes a descendant's offsetParent null; that is how the renderer
  // detects an inactive tab). A test sets node.__offsetParent = null to hide that subtree.
  Object.defineProperty(Node.prototype, "offsetParent", {
    get: function () {
      for (var n = this; n; n = n.parentNode) {
        if ("__offsetParent" in n && n.__offsetParent === null) return null;
      }
      return this.__offsetParentDefault || {};
    },
    configurable: true
  });
  document.body = new Node("body");

  // controllable rAF: schedule pushes a callback; flush() runs the callbacks pending when
  // flush is called (frames scheduled during the flush wait for the next).
  var queue = [], nextHandle = 1, cancelled = {};
  var raf = {
    schedule: function (cb) { var h = nextHandle++; queue.push({ h: h, cb: cb }); return h; },
    cancel: function (h) { cancelled[h] = true; },
    pending: function () {
      var n = 0; for (var i = 0; i < queue.length; i++) if (!cancelled[queue[i].h]) n++; return n;
    },
    flush: function () {
      var batch = queue; queue = [];
      for (var i = 0; i < batch.length; i++) {
        if (cancelled[batch[i].h]) continue;
        try { batch[i].cb(clock.t); } catch (e) { /* surface via test assertions */ }
      }
    }
  };
  var clock = { t: 0, advance: function (ms) { this.t += ms; } };

  // Observer stubs: record instances + expose trigger()/disconnected for assertions.
  function makeObserverClass(store) {
    return function (cb) {
      var self = this;
      self.cb = cb; self.disconnected = false; self.observed = [];
      self.observe = function (n) { self.observed.push(n); };
      self.unobserve = function () {};
      self.disconnect = function () { self.disconnected = true; };
      self.trigger = function (entries) { self.cb(entries || [], self); };
      store.instances.push(self);
    };
  }
  var ioStore = { instances: [] }, roStore = { instances: [] };

  var sandbox = {
    document: document,
    MeneCore: S,
    confirm: function () { return true; },
    console: console,
    requestAnimationFrame: function (cb) { return raf.schedule(cb); },
    cancelAnimationFrame: function (h) { return raf.cancel(h); },
    performance: { now: function () { return clock.t; } },
    devicePixelRatio: 1,
    IntersectionObserver: makeObserverClass(ioStore),
    ResizeObserver: makeObserverClass(roStore),
    getComputedStyle: function () { return { color: "#4aa8ff" }; },
    matchMedia: function () { return { matches: false }; }
  };
  sandbox.window = sandbox;
  sandbox.self = sandbox;
  vm.createContext(sandbox);
  vm.runInContext("(function(){ " + src + " }).call(this);", sandbox,
                  { filename: "renderer.js" });
  return { Mene: sandbox.Mene, doc: document, clock: clock, raf: raf,
           io: ioStore, ro: roStore };
}

group("renderer loads against fake DOM", function () {
  ok(Mene && typeof Mene.renderTree === "function", "Mene.renderTree present");
  ok(typeof Mene.mountPanel === "function", "Mene.mountPanel present");
});

group("renderTree — structural output for representative widgets", function () {
  // card with title + body child
  var card = Mene.renderTree(["card", { title: "Node" }, ["text", "hi"]]);
  eq(card.tagName, "DIV", "card is a div");
  ok(card.classList.contains("mene-card"), "card has mene-card class");
  ok(card.findAll(function (n) { return n.classList.contains("mene-card-title"); }).length === 1,
     "card renders a title element");
  ok(card.findAll(function (n) { return n.classList.contains("mene-card-body"); }).length === 1,
     "card renders a body element");

  // heading level clamps into 1..4 and picks the tag
  eq(Mene.renderTree(["heading", { level: 3 }, "H"]).tagName, "H3", "heading level 3 -> h3");
  eq(Mene.renderTree(["heading", "H"]).tagName, "H2", "heading default -> h2");
  eq(Mene.renderTree(["heading", { level: 99 }, "H"]).tagName, "H2", "out-of-range level -> h2");

  // divider / spacer
  eq(Mene.renderTree(["divider"]).tagName, "HR", "divider -> hr");
  ok(Mene.renderTree(["spacer", { size: 20 }]).style.width === "20px", "spacer size -> width px");

  // stat
  var stat = Mene.renderTree(["stat", { label: "height", value: 41, delta: "+2" }]);
  ok(/41/.test(stat.textDump()), "stat shows value");
  ok(/height/.test(stat.textDump()), "stat shows label");
  ok(/\+2/.test(stat.textDump()), "stat shows delta");

  // kv from attrs
  var kv = Mene.renderTree(["kv", { rows: [["a", 1], ["b", 2]] }]);
  eq(kv.findAll(function (n) { return n.tagName === "TR"; }).length, 2, "kv renders one tr per row");
  ok(/a.*1.*b.*2/s.test(kv.textDump()), "kv shows keys and values");

  // table with cols + rows
  var tbl = Mene.renderTree(["table", { cols: ["x", "y"], rows: [[1, 2], [3, 4]] }]);
  eq(tbl.findAll(function (n) { return n.tagName === "TH"; }).length, 2, "table header cells");
  eq(tbl.findAll(function (n) { return n.tagName === "TD"; }).length, 4, "table body cells");

  // clickable table stamps row metadata + table on
  var ctbl = Mene.renderTree(["table", { on: "peer", cols: ["x"], rows: [["a"], ["b"]] }]);
  eq(ctbl.getAttribute("data-mene-table-on"), "peer", "clickable table carries on");
  var rowsWithIdx = ctbl.findAll(function (n) { return n.getAttribute("data-mene-row") != null; });
  eq(rowsWithIdx.length, 2, "each row tagged with index");
  eq(rowsWithIdx[0].getAttribute("data-mene-row"), "0", "first row index 0");
  eq(rowsWithIdx[1].getAttribute("data-mene-row"), "1", "second row index 1");

  // progress clamps value into 0..1 and sets fill width
  var pr = Mene.renderTree(["progress", { value: 1.5, label: "m" }]);
  var fill = pr.findAll(function (n) { return n.classList.contains("mene-progress-fill"); })[0];
  eq(fill.style.width, "100.0%", "progress value clamped to 100%");
  var pr0 = Mene.renderTree(["progress", { value: -1 }]);
  eq(pr0.findAll(function (n) { return n.classList.contains("mene-progress-fill"); })[0].style.width,
     "0.0%", "progress negative clamped to 0%");
});

group("renderTree — chart is inline SVG, no libraries", function () {
  var spark = Mene.renderTree(["chart", { kind: "sparkline", data: [1, 2, 3, 4] }]);
  eq(spark.tagName, "SVG", "chart root is svg");
  eq(spark.ns, "http://www.w3.org/2000/svg", "svg in SVG namespace");
  ok(spark.findAll(function (n) { return n.tagName === "POLYLINE"; }).length === 1,
     "sparkline draws a polyline");

  var bar = Mene.renderTree(["chart", { kind: "bar", data: [3, 1, 4, 1, 5] }]);
  eq(bar.findAll(function (n) { return n.tagName === "RECT"; }).length, 5, "bar draws one rect per datum");

  var line = Mene.renderTree(["chart", { kind: "line", data: [1, 2, 3] }]);
  ok(line.findAll(function (n) { return n.tagName === "POLYLINE"; }).length === 1, "line draws a polyline");
  ok(line.findAll(function (n) { return n.tagName === "CIRCLE"; }).length === 1, "line draws an endpoint dot");

  // empty data -> just an empty svg (no throw, no shapes)
  var empty = Mene.renderTree(["chart", { kind: "bar", data: [] }]);
  eq(empty.childNodes.length, 0, "empty chart has no shapes");

  // bogus kind falls back to sparkline (no injection of the raw kind).
  // (SVG class is set via setAttribute("class",...), so read the attribute.)
  var bogus = Mene.renderTree(["chart", { kind: "evil", data: [1, 2] }]);
  var bogusCls = bogus.getAttribute("class") || "";
  ok(/mene-chart-sparkline/.test(bogusCls), "unknown chart kind -> sparkline fallback");
  ok(!/evil/.test(bogusCls), "raw bogus kind never becomes a class");
});

group("renderTree — controls stamp dispatch metadata", function () {
  var btn = Mene.renderTree(["button", { on: "go", kind: "primary" }, "Go"]);
  eq(btn.tagName, "BUTTON", "button is a button");
  eq(btn.getAttribute("data-mene-on"), "go", "button carries on");
  ok(btn.classList.contains("mene-button-primary"), "button kind -> class");
  eq(btn.textDump(), "Go", "button label text");

  var dbtn = Mene.renderTree(["button", { on: "x", disabled: true }, "X"]);
  ok(dbtn.disabled === true, "disabled button sets .disabled");

  var cbtn = Mene.renderTree(["button", { on: "wipe", confirm: "sure?" }, "Wipe"]);
  eq(cbtn.getAttribute("data-mene-confirm"), "sure?", "confirm text stamped");

  // field: input + change metadata
  var fld = Mene.renderTree(["field", { name: "k", kind: "password", on: "chg", value: "v" }]);
  var input = fld.findAll(function (n) { return n.tagName === "INPUT"; })[0];
  eq(input.type, "password", "password field -> input type password");
  eq(input.getAttribute("name"), "k", "field carries name");
  eq(input.getAttribute("data-mene-change"), "chg", "field carries change on");
  eq(input.value, "v", "field value set");
  eq(input.getAttribute("data-mene-input"), "field", "field role tagged");

  // textarea kind
  var ta = Mene.renderTree(["field", { name: "n", kind: "textarea" }]);
  eq(ta.findAll(function (n) { return n.tagName === "TEXTAREA"; }).length, 1, "textarea field -> textarea");

  // select with options + selected value
  var sel = Mene.renderTree(["select", { name: "m", value: "b",
    options: [["a", "A"], ["b", "B"]] }]);
  var opts = sel.findAll(function (n) { return n.tagName === "OPTION"; });
  eq(opts.length, 2, "select renders options");
  eq(opts[1].selected, true, "matching option selected");
  eq(sel.findAll(function (n) { return n.tagName === "SELECT"; })[0].getAttribute("data-mene-input"),
     "select", "select role tagged");

  // checkbox
  var cb = Mene.renderTree(["checkbox", { name: "c", checked: true, on: "t", label: "L" }]);
  var box = cb.findAll(function (n) { return n.tagName === "INPUT"; })[0];
  eq(box.type, "checkbox", "checkbox -> input checkbox");
  eq(box.checked, true, "checked reflected");
  eq(box.getAttribute("data-mene-input"), "checkbox", "checkbox role tagged");

  // submit
  var sub = Mene.renderTree(["submit", { kind: "primary" }, "Save"]);
  eq(sub.type, "submit", "submit button type=submit");
  eq(sub.textDump(), "Save", "submit label");
  eq(Mene.renderTree(["submit"]).textDump(), "Submit", "submit default label");
});

group("renderTree — tabs render strip + panels with one active", function () {
  var tabs = Mene.renderTree(["tabs", { active: "b", on: "nav" },
    ["tab", { id: "a", label: "A" }, ["text", "pa"]],
    ["tab", { id: "b", label: "B" }, ["text", "pb"]]]);
  eq(tabs.getAttribute("data-mene-tabs-on"), "nav", "tabs carry on");
  var btns = tabs.findAll(function (n) { return n.classList.contains("mene-tab-btn"); });
  eq(btns.length, 2, "two tab buttons");
  var active = btns.filter(function (n) { return n.classList.contains("is-active"); });
  eq(active.length, 1, "exactly one active button");
  eq(active[0].getAttribute("data-mene-tab"), "b", "active tab = attrs.active");
  var panels = tabs.findAll(function (n) { return n.getAttribute("data-mene-tab-panel") != null; });
  eq(panels.length, 2, "two tab panels");
  var hidden = panels.filter(function (n) { return n.style.display === "none"; });
  eq(hidden.length, 1, "inactive panel hidden");
});

group("SECURITY — text is always escaped (rendered as literal, not markup)", function () {
  var evil = "<script>alert('xss')</script> & <b>x</b>";
  var t = Mene.renderTree(["text", evil]);
  // The shim's text nodes hold raw strings; the point is the renderer put the string
  // into a TEXT NODE (never parsed markup / never an innerHTML assignment). So there
  // are NO SCRIPT/B element children — only a text node carrying the literal string.
  eq(t.findAll(function (n) { return n.tagName === "SCRIPT" || n.tagName === "B"; }).length, 0,
     "no element created from text content");
  eq(t.textDump(), evil, "the literal string is preserved as text");

  // same guarantee inside a card body child
  var card = Mene.renderTree(["card", { title: "<img src=x onerror=1>" }, evil]);
  eq(card.findAll(function (n) { return n.tagName === "IMG" || n.tagName === "SCRIPT"; }).length, 0,
     "attrs/children text never becomes elements");
  ok(/onerror/.test(card.textDump()), "title rendered as literal text");
});

group("SECURITY — enum attrs never inject arbitrary classes", function () {
  var b = Mene.renderTree(["badge", { tone: "'; evil { }" }, "x"]);
  ok(/mene-badge/.test(b.className), "badge keeps its base class");
  ok(!/evil/.test(b.className), "non-whitelisted tone value NOT added as a class");
  var card = Mene.renderTree(["card", { title: "t", tone: "javascript:" }, "b"]);
  ok(!/javascript/.test(card.className), "bogus card tone dropped");
});

group("renderTree — malformed node / unknown type -> visible error node", function () {
  var unk = Mene.renderTree(["blink", { foo: 1 }, "hi"]);
  ok(unk.classList.contains("mene-error"), "unknown type -> mene-error node");
  ok(/unknown widget: blink/.test(unk.textDump()), "error names the unknown type");
  eq(unk.findAll(function (n) { return n.tagName === "BLINK"; }).length, 0, "no blink element created");

  var bad = Mene.renderTree("not a node");
  ok(bad.classList.contains("mene-error"), "non-array -> mene-error node");

  var bad2 = Mene.renderTree([123]);
  ok(bad2.classList.contains("mene-error"), "non-string type -> mene-error node");

  // a malformed CHILD becomes an inline error but does not crash the parent
  var parent = Mene.renderTree(["stack", {}, ["card"], [123], "ok"]);
  ok(parent.findAll(function (n) { return n.classList.contains("mene-error"); }).length >= 1,
     "malformed child renders an inline error");
  ok(/ok/.test(parent.textDump()), "sibling text still renders");
});

group("mountPanel — delegated event collection (DOM interaction -> event-JSON)", function () {
  // Mount a tree into a fresh root, return { root, events } where events[] captures
  // every onEvent({on,value}) the renderer emits.
  function mount(tree) {
    var root = fake.document.createElement("div");
    var events = [];
    Mene.mountPanel(root, tree, function (ev) { events.push(ev); });
    return { root: root, events: events };
  }
  // find the first descendant matching a predicate
  function find(root, pred) { var r = root.findAll(pred); return r[0]; }

  // -- button click -> {on, value:null}
  var m = mount(["button", { on: "start" }, "Start"]);
  var btn = find(m.root, function (n) { return n.tagName === "BUTTON"; });
  m.root.dispatch("click", btn);
  eq(m.events, [{ on: "start", value: null }], "button click emits {on,value:null}");

  // -- disabled button emits nothing
  m = mount(["button", { on: "x", disabled: true }, "X"]);
  m.root.dispatch("click", find(m.root, function (n) { return n.tagName === "BUTTON"; }));
  eq(m.events, [], "disabled button emits nothing");

  // -- confirm button: confirm() stubbed to true in the sandbox -> emits
  m = mount(["button", { on: "wipe", confirm: "sure?" }, "Wipe"]);
  m.root.dispatch("click", find(m.root, function (n) { return n.tagName === "BUTTON"; }));
  eq(m.events, [{ on: "wipe", value: null }], "confirmed button emits");

  // -- form submit -> {on, value:{name:val,...}} walking field/select/checkbox
  m = mount(["form", { on: "save" },
    ["field", { name: "pace", kind: "number", value: "1000" }],
    ["select", { name: "mode", value: "safe", options: [["fast", "F"], ["safe", "S"]] }],
    ["checkbox", { name: "autostart", checked: true }],
    ["field", { name: "note", kind: "textarea", value: "hi" }],
    ["submit", "Save"]]);
  var form = find(m.root, function (n) { return n.tagName === "FORM"; });
  m.root.dispatch("submit", form);
  eq(m.events, [{ on: "save", value: {
    pace: "1000", mode: "safe", autostart: true, note: "hi"
  } }], "form submit collects named descendants (checkbox->bool, rest strings)");

  // -- field live change (widget carries its own `on`) -> {on, value:str}
  m = mount(["field", { name: "k", on: "chg", value: "" }]);
  var input = find(m.root, function (n) { return n.tagName === "INPUT"; });
  input.value = "typed";
  m.root.dispatch("change", input);
  eq(m.events, [{ on: "chg", value: "typed" }], "field change emits new string value");

  // -- select change -> {on, value:str}
  m = mount(["select", { name: "m", on: "setmode", options: [["a", "A"], ["b", "B"]] }]);
  var selEl = find(m.root, function (n) { return n.tagName === "SELECT"; });
  selEl.value = "b";
  m.root.dispatch("change", selEl);
  eq(m.events, [{ on: "setmode", value: "b" }], "select change emits selected value");

  // -- checkbox toggle -> {on, value:bool}
  m = mount(["checkbox", { name: "c", on: "toggle", checked: false }]);
  var boxEl = find(m.root, function (n) { return n.tagName === "INPUT"; });
  boxEl.checked = true;
  m.root.dispatch("change", boxEl);
  eq(m.events, [{ on: "toggle", value: true }], "checkbox toggle emits boolean");

  // -- a field WITHOUT its own `on` inside a form does not fire change events
  m = mount(["form", { on: "f" }, ["field", { name: "k", value: "v" }]]);
  m.root.dispatch("change", find(m.root, function (n) { return n.tagName === "INPUT"; }));
  eq(m.events, [], "field with no `on` emits no live change");

  // -- table row click -> {on, value:{row:i}}
  m = mount(["table", { on: "peer", cols: ["n"], rows: [["a"], ["b"], ["c"]] }]);
  var rows = m.root.querySelectorAll("tr[data-mene-row]");
  m.root.dispatch("click", rows[2]);        // click a <tr>
  eq(m.events, [{ on: "peer", value: { row: 2 } }], "table row click emits {row:i}");
  // clicking a cell inside the row also resolves to the row (closest)
  m = mount(["table", { on: "peer", cols: ["n"], rows: [["a"], ["b"]] }]);
  var td = find(m.root, function (n) { return n.tagName === "TD"; });
  m.root.dispatch("click", td);
  eq(m.events, [{ on: "peer", value: { row: 0 } }], "clicking a cell resolves to its row");
  // a table WITHOUT `on` is not clickable
  m = mount(["table", { cols: ["n"], rows: [["a"]] }]);
  eq(m.root.querySelectorAll("tr[data-mene-row]").length, 0, "non-clickable table has no row metadata");

  // -- tabs select: switches active panel client-side AND emits {tab:id}
  m = mount(["tabs", { active: "a", on: "nav" },
    ["tab", { id: "a", label: "A" }, ["text", "pa"]],
    ["tab", { id: "b", label: "B" }, ["text", "pb"]]]);
  var tabBtnB = m.root.querySelectorAll(".mene-tab-btn[data-mene-tab]").filter(function (n) {
    return n.getAttribute("data-mene-tab") === "b"; })[0];
  m.root.dispatch("click", tabBtnB);
  eq(m.events, [{ on: "nav", value: { tab: "b" } }], "tab click emits {tab:id}");
  // client-side switch: panel b now visible, panel a hidden; button b active
  var panelA = m.root.querySelectorAll("[data-mene-tab-panel]").filter(function (n) {
    return n.getAttribute("data-mene-tab-panel") === "a"; })[0];
  var panelB = m.root.querySelectorAll("[data-mene-tab-panel]").filter(function (n) {
    return n.getAttribute("data-mene-tab-panel") === "b"; })[0];
  eq(panelA.style.display, "none", "clicked-away panel A hidden");
  eq(panelB.style.display, "", "selected panel B shown");
  ok(tabBtnB.classList.contains("is-active"), "selected tab button becomes active");

  // -- tabs with NO `on` still switches client-side but emits nothing
  m = mount(["tabs", { active: "a" },
    ["tab", { id: "a", label: "A" }, ["text", "1"]],
    ["tab", { id: "b", label: "B" }, ["text", "2"]]]);
  var bBtn = m.root.querySelectorAll(".mene-tab-btn[data-mene-tab]").filter(function (n) {
    return n.getAttribute("data-mene-tab") === "b"; })[0];
  m.root.dispatch("click", bBtn);
  eq(m.events, [], "tabs without `on` emit no event");
  ok(bBtn.classList.contains("is-active"), "but still switches active client-side");

  // -- listeners are wired once: a re-mount into the same root does not double-fire. The
  //    second mountPanel's callback is the one that fires — the once-wired listeners route
  //    through rootEl.__meneEmit, refreshed each mount.
  var firstEvents = [], secondEvents = [];
  var root2 = fake.document.createElement("div");
  Mene.mountPanel(root2, ["button", { on: "a" }, "A"], function (ev) { firstEvents.push(ev); });
  Mene.mountPanel(root2, ["button", { on: "b" }, "B"], function (ev) { secondEvents.push(ev); });
  root2.dispatch("click", find(root2, function (n) { return n.tagName === "BUTTON"; }));
  eq(secondEvents, [{ on: "b", value: null }], "C11: latest callback receives the event");
  eq(firstEvents, [], "C11: the superseded first callback does NOT fire (no dup emits)");
});

group("C9 — select value matching no option gets a synthetic selected option", function () {
  // value not among options: a leading selected option carrying `want` is prepended so
  // display == submit == model.
  var sel = Mene.renderTree(["select", { name: "m", value: "ghost",
    options: [["a", "A"], ["b", "B"]] }]);
  var selEl = sel.findAll(function (n) { return n.tagName === "SELECT"; })[0];
  var opts = selEl.findAll(function (n) { return n.tagName === "OPTION"; });
  eq(opts.length, 3, "one synthetic option prepended (2 real + 1)");
  eq(opts[0].value, "ghost", "synthetic option value == want");
  eq(opts[0].selected, true, "synthetic option is the selected one");
  eq(opts[0].textDump(), "ghost", "synthetic option label is the raw value (escaped text)");
  // the select's reported value now matches the model intent (== submit value)
  eq(selEl.value, "ghost", "select.value == model value (display == submit)");

  // a matching value does not get a synthetic option
  var ok = Mene.renderTree(["select", { name: "m", value: "b",
    options: [["a", "A"], ["b", "B"]] }]);
  var okOpts = ok.findAll(function (n) { return n.tagName === "OPTION"; });
  eq(okOpts.length, 2, "matching value -> no synthetic option");

  // synthetic-option label must be escaped text, never markup
  var evil = Mene.renderTree(["select", { name: "m", value: "<img src=x>",
    options: [["a", "A"]] }]);
  eq(evil.findAll(function (n) { return n.tagName === "IMG"; }).length, 0,
     "synthetic option value never becomes markup");
});

group("C12 — tab with neither id nor label renders a non-blank label", function () {
  // no id, no label -> label falls back to the computed id (the index string).
  var tabs = Mene.renderTree(["tabs", {},
    ["tab", {}, ["text", "first"]],
    ["tab", {}, ["text", "second"]]]);
  var btns = tabs.findAll(function (n) { return n.classList.contains("mene-tab-btn"); });
  eq(btns.length, 2, "two tab buttons rendered");
  eq(btns[0].textDump(), "0", "first tab label falls back to index 0");
  eq(btns[1].textDump(), "1", "second tab label falls back to index 1");

  // id present, label absent -> label falls back to the id
  var t2 = Mene.renderTree(["tabs", {}, ["tab", { id: "peers" }, ["text", "x"]]]);
  var b2 = t2.findAll(function (n) { return n.classList.contains("mene-tab-btn"); })[0];
  eq(b2.textDump(), "peers", "label falls back to id when only id is given");
});

group("C3 — tabs ARIA roles + ids + keyboard nav", function () {
  var tabs = Mene.renderTree(["tabs", { active: "a", on: "nav" },
    ["tab", { id: "a", label: "A" }, ["text", "pa"]],
    ["tab", { id: "b", label: "B" }, ["text", "pb"]],
    ["tab", { id: "c", label: "C" }, ["text", "pc"]]]);

  // tablist / tab / tabpanel roles
  var strip = tabs.findAll(function (n) { return n.classList.contains("mene-tab-strip"); })[0];
  eq(strip.getAttribute("role"), "tablist", "strip has role=tablist");
  var btns = tabs.findAll(function (n) { return n.classList.contains("mene-tab-btn"); });
  btns.forEach(function (b) { ok(b.getAttribute("role") === "tab", "each button role=tab"); });
  var panels = tabs.findAll(function (n) { return n.getAttribute("data-mene-tab-panel") != null; });
  panels.forEach(function (p) {
    ok(p.getAttribute("role") === "tabpanel", "each panel role=tabpanel");
    ok(p.getAttribute("tabindex") === "0", "each panel is focusable (tabindex 0)");
  });

  // aria-selected reflects active
  eq(btns[0].getAttribute("aria-selected"), "true", "active tab aria-selected=true");
  eq(btns[1].getAttribute("aria-selected"), "false", "inactive tab aria-selected=false");

  // aria-controls / aria-labelledby cross-link button <-> panel by generated ids
  eq(btns[0].getAttribute("aria-controls"), panels[0].id, "button aria-controls -> panel id");
  eq(panels[0].getAttribute("aria-labelledby"), btns[0].id, "panel aria-labelledby -> button id");
  ok(btns[0].id && btns[0].id !== btns[1].id, "generated tab ids are non-empty and distinct");

  // generated ids are unique PER tabs-widget instance (module counter, not random)
  var tabs2 = Mene.renderTree(["tabs", {}, ["tab", { id: "a", label: "A" }, "x"]]);
  var b2 = tabs2.findAll(function (n) { return n.classList.contains("mene-tab-btn"); })[0];
  ok(b2.id !== btns[0].id, "a second tabs instance gets different generated ids");

  // -- keyboard nav: ArrowRight/Left/Home/End move focus AND activate + emit.
  var root = fake.document.createElement("div");
  var events = [];
  Mene.mountPanel(root, ["tabs", { active: "a", on: "nav" },
    ["tab", { id: "a", label: "A" }, ["text", "pa"]],
    ["tab", { id: "b", label: "B" }, ["text", "pb"]],
    ["tab", { id: "c", label: "C" }, ["text", "pc"]]], function (ev) { events.push(ev); });
  var rbtns = root.querySelectorAll(".mene-tab-btn[data-mene-tab]");
  function panelFor(id) {
    return root.querySelectorAll("[data-mene-tab-panel]").filter(function (n) {
      return n.getAttribute("data-mene-tab-panel") === id; })[0];
  }

  // ArrowRight from A -> B: emits {tab:b}, focuses B, shows panel B, aria-selected moves
  root.dispatch("keydown", rbtns[0], { key: "ArrowRight" });
  eq(events[events.length - 1], { on: "nav", value: { tab: "b" } }, "ArrowRight activates next tab");
  ok(fake.document.activeElement === rbtns[1], "ArrowRight moves focus to the next tab");
  eq(panelFor("b").style.display, "", "next panel shown");
  eq(panelFor("a").style.display, "none", "previous panel hidden");
  eq(rbtns[1].getAttribute("aria-selected"), "true", "aria-selected follows keyboard nav");

  // ArrowLeft from A wraps to the last tab (C)
  events.length = 0;
  root.dispatch("keydown", rbtns[0], { key: "ArrowLeft" });
  eq(events[0], { on: "nav", value: { tab: "c" } }, "ArrowLeft from first wraps to last");
  ok(fake.document.activeElement === rbtns[2], "ArrowLeft wrap focuses last tab");

  // Home -> first, End -> last
  events.length = 0;
  root.dispatch("keydown", rbtns[1], { key: "Home" });
  eq(events[0], { on: "nav", value: { tab: "a" } }, "Home activates first tab");
  events.length = 0;
  root.dispatch("keydown", rbtns[1], { key: "End" });
  eq(events[0], { on: "nav", value: { tab: "c" } }, "End activates last tab");

  // an unrelated key does nothing
  events.length = 0;
  root.dispatch("keydown", rbtns[0], { key: "a" });
  eq(events, [], "non-nav key on a tab emits nothing");
});

group("C4 — clickable table rows are keyboard-operable", function () {
  // clickable rows carry role=button + tabindex=0
  var tbl = Mene.renderTree(["table", { on: "peer", cols: ["n"], rows: [["a"], ["b"]] }]);
  var rows = tbl.findAll(function (n) { return n.getAttribute("data-mene-row") != null; });
  rows.forEach(function (r) {
    eq(r.getAttribute("role"), "button", "clickable row role=button");
    eq(r.getAttribute("tabindex"), "0", "clickable row tabindex=0");
  });
  // non-clickable rows do NOT get the a11y affordances
  var plain = Mene.renderTree(["table", { cols: ["n"], rows: [["a"]] }]);
  var prow = plain.findAll(function (n) { return n.tagName === "TR" && n.parentNode &&
    n.parentNode.tagName === "TBODY"; })[0];
  eq(prow.getAttribute("role"), null, "non-clickable row has no button role");

  // Enter / Space on a focused row emit the same eventRow as a click
  var root = fake.document.createElement("div");
  var events = [];
  Mene.mountPanel(root, ["table", { on: "peer", cols: ["n"], rows: [["a"], ["b"], ["c"]] }],
    function (ev) { events.push(ev); });
  var trs = root.querySelectorAll("tr[data-mene-row]");
  root.dispatch("keydown", trs[2], { key: "Enter" });
  eq(events, [{ on: "peer", value: { row: 2 } }], "Enter on a row emits eventRow");
  events.length = 0;
  root.dispatch("keydown", trs[1], { key: " " });
  eq(events, [{ on: "peer", value: { row: 1 } }], "Space on a row emits eventRow");
  // a keydown inside a cell still resolves to its row (delegated closest)
  events.length = 0;
  var cell = trs[0].findAll(function (n) { return n.tagName === "TD"; })[0];
  root.dispatch("keydown", cell, { key: "Enter" });
  eq(events, [{ on: "peer", value: { row: 0 } }], "Enter on a cell resolves to its row");
});

group("C2 — reconciliation preserves in-progress input focus/caret + log scroll", function () {
  // A form field the operator is editing (uncommitted). Re-render with a DIFFERENT
  // model value for that field must NOT clobber the operator's typed text or caret.
  // Under in-place reconciliation the input element PERSISTS (same identity), so focus,
  // caret, and the uncommitted value survive for free — the value rule additionally
  // refuses to overwrite the value of the focused element from the model.
  var root = fake.document.createElement("div");
  function tree(paceValue) {
    return ["form", { on: "save" },
      ["field", { name: "pace", kind: "text", value: paceValue }],
      ["field", { name: "note", kind: "text", value: "" }]];
  }
  Mene.mountPanel(root, tree("1000"), function () {});
  var paceInput = root.querySelectorAll("[data-mene-input][name]").filter(function (n) {
    return n.getAttribute("name") === "pace"; })[0];

  // operator focuses + types (uncommitted), caret in the middle
  paceInput.focus();
  paceInput.value = "12345";
  paceInput.setSelectionRange(2, 2);
  ok(fake.document.activeElement === paceInput, "precondition: field is focused");

  // a spontaneous push re-renders with a stale/different model value for pace
  Mene.mountPanel(root, tree("999"), function () {});

  var newPace = root.querySelectorAll("[data-mene-input][name]").filter(function (n) {
    return n.getAttribute("name") === "pace"; })[0];
  ok(newPace === paceInput, "reconciliation KEEPS the same input element (identity preserved)");
  ok(fake.document.activeElement === newPace, "focus never left the field (element persisted)");
  eq(newPace.value, "12345", "uncommitted typed text preserved (focused value not overwritten)");
  eq(newPace.selectionStart, 2, "caret start preserved (element never torn down)");
  eq(newPace.selectionEnd, 2, "caret end preserved");

  // -- when the field is NOT being edited, a committed model change DOES show through.
  var root2 = fake.document.createElement("div");
  Mene.mountPanel(root2, tree("1000"), function () {});
  // nothing focused inside root2 -> a re-render with a new model value wins
  fake.document.activeElement = null;
  Mene.mountPanel(root2, tree("2000"), function () {});
  var p2 = root2.querySelectorAll("[data-mene-input][name]").filter(function (n) {
    return n.getAttribute("name") === "pace"; })[0];
  eq(p2.value, "2000", "unfocused field takes the fresh model value");

  // -- robust when nothing was focused (no throw, renders fine).
  fake.document.activeElement = null;
  var root3 = fake.document.createElement("div");
  Mene.mountPanel(root3, ["text", "hi"], function () {});
  Mene.mountPanel(root3, ["text", "bye"], function () {});
  ok(/bye/.test(root3.textDump()), "re-render with nothing focused works");

  // -- non-follow log scroll preserved across a re-render (operator's scroll kept).
  var root4 = fake.document.createElement("div");
  var logTree = ["stack", {},
    ["log", { lines: ["a", "b", "c", "d", "e"] }],          // non-follow
    ["log", { lines: ["x", "y", "z"], follow: true }]];     // follow (autoscrolls)
  Mene.mountPanel(root4, logTree, function () {});
  var logsBefore = root4.querySelectorAll("pre.mene-log");
  logsBefore[0].scrollTop = 120;          // operator scrolled the non-follow log up
  Mene.mountPanel(root4, logTree, function () {});
  var logsAfter = root4.querySelectorAll("pre.mene-log");
  eq(logsAfter[0].scrollTop, 120, "non-follow log scroll position preserved across re-render");
  // the follow log is present and marked for autoscroll (data-mene-follow stamped).
  eq(logsAfter[1].getAttribute("data-mene-follow"), "1", "follow log still marked to autoscroll");
});

// ===================== monitoring tier: pure math (core) ==================
// DOM-free: the chart/graph math lives in core.js so it is unit-testable under plain node
// with no canvas/SVG.

group("RingBuffer — bounded O(1) stream buffer", function () {
  var rb = new S.RingBuffer(3);
  rb.push(1).push(2).push(3);
  eq(rb.toArray(), [1, 2, 3], "fills to capacity oldest->newest");
  rb.push(4);
  eq(rb.toArray(), [2, 3, 4], "overwrites the oldest once full");
  rb.push(5).push(6);
  eq(rb.toArray(), [4, 5, 6], "keeps only the last `cap` samples");
  eq(rb.len, 3, "length caps at capacity");

  // setFrom re-seeds from the tail of an array (server sends last-N points each push).
  var rb2 = new S.RingBuffer(4);
  rb2.setFrom([10, 11, 12, 13, 14, 15]);
  eq(rb2.toArray(), [12, 13, 14, 15], "setFrom keeps the last `cap` of a longer array");
  rb2.setFrom([1, 2]);
  eq(rb2.toArray(), [1, 2], "setFrom shorter array replaces contents");
  eq(new S.RingBuffer(3).setFrom([]).toArray(), [], "setFrom empty -> empty");

  rb.clear();
  eq(rb.toArray(), [], "clear empties the buffer");
});

group("lttb — downsampling preserves endpoints + peaks", function () {
  var xs = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9];
  var ys = [0, 9, 1, 8, 2, 7, 3, 6, 4, 5];
  var out = S.lttb(xs, ys, 5);
  eq(out.length, 5, "downsamples to the requested threshold");
  eq(out[0], [0, 0], "first point always kept");
  eq(out[out.length - 1], [9, 5], "last point always kept");
  // a big spike in the interior survives (that's the whole point of LTTB).
  var xs2 = [0, 1, 2, 3, 4, 5, 6, 7], ys2 = [1, 1, 1, 100, 1, 1, 1, 1];
  var out2 = S.lttb(xs2, ys2, 4);
  var keptSpike = out2.some(function (p) { return p[1] === 100; });
  ok(keptSpike, "interior spike preserved through downsampling");
  // threshold >= n returns everything unchanged
  eq(S.lttb([0, 1, 2], [3, 4, 5], 5).length, 3, "threshold>=n keeps all points");
  eq(S.lttb([0, 1, 2], [3, 4, 5], 2).length, 3, "threshold<=2 keeps all points");
  eq(S.lttb([], [], 5), [], "empty input -> empty output");
});

group("niceScale — human-friendly axis ticks (1/2/5×10ⁿ)", function () {
  var s = S.niceScale(0, 97, 5);
  eq(s.min, 0, "min rounds down to a step boundary");
  eq(s.max, 100, "max rounds up to a step boundary");
  ok(s.step === 20 || s.step === 25, "step is a nice 1/2/5×10ⁿ value");
  ok(s.ticks[0] === s.min && s.ticks[s.ticks.length - 1] >= 97, "ticks span the data");
  // negative range
  var n = S.niceScale(-8, 8, 4);
  ok(n.min <= -8 && n.max >= 8, "negative range covered");
  // degenerate (flat) range must not throw and must open a window
  var flat = S.niceScale(5, 5, 4);
  ok(flat.max > flat.min, "flat range opens a nonzero window");
  ok(flat.ticks.length >= 2, "flat range still yields ticks");
  // ticks never runs away
  ok(S.niceScale(0, 1e9, 5).ticks.length < 50, "huge range stays bounded");
});

group("radialLayout — BFS-depth rings (root centered)", function () {
  var nodes = [{ id: "a" }, { id: "b" }, { id: "c" }, { id: "d" }];
  var edges = [["a", "b"], ["a", "c"], ["c", "d"]];   // a(0) - b,c(1) - d(2)
  var pos = S.radialLayout(nodes, edges, { cx: 0, cy: 0, ringStep: 100 });
  eq(pos.length, 4, "one position per node");
  ok(Math.abs(pos[0].x) < 1e-6 && Math.abs(pos[0].y) < 1e-6, "BFS root at the center");
  var rB = Math.hypot(pos[1].x, pos[1].y), rC = Math.hypot(pos[2].x, pos[2].y);
  ok(Math.abs(rB - 100) < 1e-6 && Math.abs(rC - 100) < 1e-6, "depth-1 nodes on ring radius 100");
  ok(Math.abs(Math.hypot(pos[3].x, pos[3].y) - 200) < 1e-6, "depth-2 node on ring radius 200");
  // adjacency is undirected + deduped
  var g = S.buildAdjacency(nodes, edges);
  eq(g.adj[g.index["a"]].length, 2, "root has two neighbors (undirected)");
  eq(g.adj[g.index["d"]].length, 1, "leaf has one neighbor");
  // a disconnected forest still lays every node out (no NaN)
  var forest = S.radialLayout([{ id: "x" }, { id: "y" }], [], { cx: 0, cy: 0, ringStep: 80 });
  ok(forest.every(function (p) { return isFinite(p.x) && isFinite(p.y); }), "forest nodes all placed");
});

group("ringLayout — single circle placement", function () {
  var pos = S.ringLayout([{ id: "a" }, { id: "b" }, { id: "c" }, { id: "d" }],
    { cx: 0, cy: 0, radius: 50 });
  eq(pos.length, 4, "one position per node");
  ok(pos.every(function (p) { return Math.abs(Math.hypot(p.x, p.y) - 50) < 1e-6; }),
     "all nodes equidistant from center");
  eq(S.ringLayout([{ id: "solo" }], { cx: 5, cy: 7 })[0], { x: 5, y: 7 }, "single node at center");
});

group("forceStep — Fruchterman-Reingold iteration stays finite + separates", function () {
  var nodes = [{ id: "a" }, { id: "b" }, { id: "c" }];
  var edges = [["a", "b"]];
  var g = S.buildAdjacency(nodes, edges);
  // two coincident nodes must be pushed apart by repulsion (no NaN from /0).
  var pos = [{ x: 0, y: 0 }, { x: 0, y: 0 }, { x: 100, y: 100 }];
  var before = Math.hypot(pos[0].x - pos[1].x, pos[0].y - pos[1].y);
  for (var i = 0; i < 20; i++) S.forceStep(pos, edges, g.index, { area: 300 * 300, temp: 10 });
  ok(pos.every(function (p) { return isFinite(p.x) && isFinite(p.y); }), "positions stay finite");
  var after = Math.hypot(pos[0].x - pos[1].x, pos[0].y - pos[1].y);
  ok(after > before, "coincident nodes are separated by repulsion");
  // returns the same array it mutated
  var same = S.forceStep(pos, edges, g.index, { temp: 1 });
  ok(same === pos, "forceStep mutates & returns the position array");
});

group("zoomAt — cursor-anchored zoom keeps the world point fixed", function () {
  var tf = { tx: 20, ty: 10, s: 1 };
  var mx = 100, my = 60;
  // world point under the cursor before/after must be identical.
  var worldBefore = { x: (mx - tf.tx) / tf.s, y: (my - tf.ty) / tf.s };
  var z = S.zoomAt(tf, 2, mx, my, 0.2, 8);
  eq(z.s, 2, "scale multiplied by the factor");
  var worldAfter = { x: (mx - z.tx) / z.s, y: (my - z.ty) / z.s };
  ok(Math.abs(worldAfter.x - worldBefore.x) < 1e-6 &&
     Math.abs(worldAfter.y - worldBefore.y) < 1e-6, "world point under cursor unchanged");
  // clamps to [minS,maxS]
  eq(S.zoomAt({ tx: 0, ty: 0, s: 6 }, 4, 0, 0, 0.2, 8).s, 8, "zoom clamps to maxS");
  eq(S.zoomAt({ tx: 0, ty: 0, s: 0.3 }, 0.1, 0, 0, 0.2, 8).s, 0.2, "zoom clamps to minS");
});

// ================== monitoring tier: renderer structural ==================

// SVG elements set their class via setAttribute("class",...) (not .className), so the fake
// DOM stores it in attributes; match on the class attribute for SVG nodes.
function svgHasClass(n, cls) {
  var c = n.getAttribute ? n.getAttribute("class") : null;
  return !!c && (" " + c + " ").indexOf(" " + cls + " ") >= 0;
}
function svgByClass(root, cls) {
  return root.findAll(function (n) { return svgHasClass(n, cls); });
}

group("renderTree — gauge is an SVG arc with centered value/label", function () {
  var g = Mene.renderTree(["gauge", { value: 0.62, min: 0, max: 1, label: "sync",
    unit: "%", thresholds: [[0.5, "warn"], [0.85, "ok"]], size: 140 }]);
  ok(g.classList.contains("mene-gauge"), "gauge root class");
  // 0.62 has crossed the 0.5(warn) threshold but not 0.85(ok) -> warn tone.
  ok(g.classList.contains("mene-gauge-tone-warn"), "threshold picks the warn tone at 0.62");
  var svgEl = g.findAll(function (n) { return n.tagName === "SVG"; })[0];
  ok(svgEl && svgEl.ns === "http://www.w3.org/2000/svg", "arc is inline SVG");
  var circles = g.findAll(function (n) { return n.tagName === "CIRCLE"; });
  eq(circles.length, 2, "track + value arc (two circles)");
  var arc = svgByClass(g, "mene-gauge-arc")[0];
  ok(arc && arc.getAttribute("stroke-dasharray") != null, "value arc uses stroke-dasharray");
  ok(arc.getAttribute("stroke-dashoffset") != null, "value arc sets a dashoffset (the sweep)");
  ok(/sync/.test(g.textDump()), "gauge shows its label");
  ok(/62|0\.62/.test(g.textDump()) || /%/.test(g.textDump()), "gauge shows value + unit");
  // crossing the top threshold -> ok tone
  var g2 = Mene.renderTree(["gauge", { value: 0.9, thresholds: [[0.5, "warn"], [0.85, "ok"]] }]);
  ok(g2.classList.contains("mene-gauge-tone-ok"), "value past the top threshold picks ok");
  // no thresholds -> no tone class, still renders
  var g3 = Mene.renderTree(["gauge", { value: 5, min: 0, max: 10 }]);
  ok(g3.findAll(function (n) { return n.tagName === "CIRCLE"; }).length === 2, "gauge renders without thresholds");
  // a bogus threshold tone never becomes a raw class (SECURITY)
  var gEvil = Mene.renderTree(["gauge", { value: 1, thresholds: [[0.1, "'; DROP"]] }]);
  ok(!/DROP/.test(gEvil.className), "non-whitelisted threshold tone dropped");
  ok(gEvil.findAll(function (n) { return svgHasClass(n, "DROP"); }).length === 0,
     "bogus tone never becomes an svg class either");
});

group("renderTree — metric is a stat panel (value + unit + delta + sparkline)", function () {
  var m = Mene.renderTree(["metric", { label: "Throughput", value: 1428, unit: "tps",
    delta: "+4.2%", trend: "up", spark: [10, 12, 11, 14, 13, 18, 20], tone: "ok" }]);
  ok(m.classList.contains("mene-metric"), "metric root class");
  ok(m.classList.contains("mene-metric-ok"), "tone maps to class");
  ok(/Throughput/.test(m.textDump()), "shows the label");
  var val = m.findAll(function (n) { return n.classList.contains("mene-metric-value"); })[0];
  ok(val && /1\.43k|1428|1\.4k/.test(val.textDump()), "shows the (compacted) value");
  ok(/tps/.test(m.textDump()), "shows the unit");
  var delta = m.findAll(function (n) { return n.classList.contains("mene-metric-delta"); })[0];
  ok(delta && delta.classList.contains("mene-metric-delta-up"), "delta chip tinted up");
  ok(/▲/.test(delta.textDump()) && /4\.2%/.test(delta.textDump()), "delta shows arrow + text");
  // embedded sparkline is inline SVG with a line
  var spark = svgByClass(m, "mene-metric-spark")[0];
  ok(spark && spark.tagName === "SVG", "sparkline is inline SVG");
  ok(svgByClass(m, "mene-metric-spark-line").length === 1, "sparkline draws a polyline");
  // value renders immediately, no count-up (under full re-render every push is a
  // re-mount, so a 0->N count-up would restart every tick; also it mangled string values)
  ok(!val.getAttribute("data-mene-countup"), "no count-up target (final value rendered directly)");

  // trend inferred from a negative delta when `trend` is omitted
  var down = Mene.renderTree(["metric", { label: "Errors", value: 3, delta: "-12%" }]);
  var dchip = down.findAll(function (n) { return n.classList.contains("mene-metric-delta"); })[0];
  ok(dchip.classList.contains("mene-metric-delta-down"), "negative delta infers a down trend");
  ok(/▼/.test(dchip.textDump()), "down trend shows a down arrow");

  // no spark -> no sparkline element, still renders
  var plain = Mene.renderTree(["metric", { label: "Peers", value: 8 }]);
  eq(svgByClass(plain, "mene-metric-spark").length, 0, "metric without spark omits the sparkline");
  ok(/Peers/.test(plain.textDump()) && /8/.test(plain.textDump()), "metric renders without spark/delta");
});

group("renderTree — enhanced chart (grid / axis / area gradient)", function () {
  // axis+grid line chart: draws gridlines, y tick labels, an area polygon (gradient)
  var c = Mene.renderTree(["chart", { kind: "line", data: [4, 8, 6, 10, 7, 12],
    grid: true, axis: true, area: true, height: 120, width: 260 }]);
  eq(c.tagName, "SVG", "chart root is svg");
  ok(svgByClass(c, "mene-chart-grid").length >= 2, "grid draws gridlines");
  ok(svgByClass(c, "mene-chart-axis-label").length >= 2, "axis draws y tick labels");
  var area = svgByClass(c, "mene-chart-area")[0];
  ok(area, "area polygon present");
  ok(/^url\(#/.test(area.getAttribute("fill") || ""), "area fill references a gradient def");
  ok(c.findAll(function (n) { return n.tagName === "LINEARGRADIENT"; }).length >= 1,
     "a linearGradient def is emitted for the area");
  ok(c.findAll(function (n) { return n.tagName === "POLYLINE"; }).length === 1, "line polyline drawn");

  // sparkline stays minimal: no grid/axis even if requested (kind gate)
  var sp = Mene.renderTree(["chart", { kind: "sparkline", data: [1, 2, 3], grid: true, axis: true }]);
  eq(svgByClass(sp, "mene-chart-grid").length, 0, "sparkline ignores grid");
  eq(svgByClass(sp, "mene-chart-axis-label").length, 0, "sparkline ignores axis");

  // area:false suppresses the fill on a line chart
  var noArea = Mene.renderTree(["chart", { kind: "line", data: [1, 5, 2], area: false }]);
  eq(svgByClass(noArea, "mene-chart-area").length, 0, "area:false removes the fill");

  // bars still render one rect per datum (regression guard)
  var bar = Mene.renderTree(["chart", { kind: "bar", data: [3, 1, 4, 1, 5], axis: true }]);
  eq(bar.findAll(function (n) { return n.tagName === "RECT"; }).length, 5, "bar draws one rect per datum");
});

group("renderTree — table right-aligns numeric columns (tabular)", function () {
  // col 0 is text, col 1 is numeric -> only col 1 (header + cells) gets mene-num.
  var t = Mene.renderTree(["table", { cols: ["peer", "height"],
    rows: [["hyle-0", 41], ["peer-a", 39], ["peer-b", 40]] }]);
  var ths = t.findAll(function (n) { return n.tagName === "TH"; });
  ok(!ths[0].classList.contains("mene-num"), "text column header not right-aligned");
  ok(ths[1].classList.contains("mene-num"), "numeric column header right-aligned");
  var tds = t.findAll(function (n) { return n.tagName === "TD"; });
  // 3 rows x 2 cols = 6 cells; the numeric (odd-index) cells carry mene-num.
  var numCells = tds.filter(function (n) { return n.classList.contains("mene-num"); });
  eq(numCells.length, 3, "every cell in the numeric column is right-aligned");
  // a fully non-numeric column is never right-aligned
  var t2 = Mene.renderTree(["table", { cols: ["a", "b"], rows: [["x", "y"], ["p", "q"]] }]);
  eq(t2.findAll(function (n) { return n.classList.contains("mene-num"); }).length, 0,
     "text-only table has no numeric columns");
});

group("renderTree — breakdown (stacked composition bar + legend)", function () {
  var b = Mene.renderTree(["breakdown", { label: "registry",
    parts: [["alive", 30, "ok"], ["dark", 10, "err"], ["heard", 0]] }]);
  ok(b.classList.contains("mene-breakdown"), "root is a breakdown");
  eq(b.findAll(function (n) { return n.classList.contains("mene-breakdown-label"); })[0].textContent,
     "registry", "label rendered");
  var segs = b.findAll(function (n) { return n.classList.contains("mene-breakdown-seg"); });
  eq(segs.length, 2, "zero-value part draws no segment");
  eq(segs[0].style.width, "75.00%", "segment width = share of the sum");
  eq(segs[1].style.width, "25.00%", "second segment width");
  eq(segs[0].style.backgroundColor, "var(--ok)", "toned part uses the tone color");
  var items = b.findAll(function (n) { return n.classList.contains("mene-breakdown-item"); });
  eq(items.length, 3, "every part appears in the legend, incl. zero-value");
  ok(items[0].textContent.indexOf("alive") >= 0, "legend carries the label");
  ok(items[0].textContent.indexOf("30 (75%)") >= 0, "legend carries value and percentage");
  ok(items[2].textContent.indexOf("0 (0%)") >= 0, "zero part shows 0 (0%)");
  var bar = b.findAll(function (n) { return n.classList.contains("mene-breakdown-bar"); })[0];
  eq(bar.getAttribute("aria-hidden"), "true", "bar is decoration; the legend is the content");

  // all-zero parts: empty track, no segments, legend intact.
  var z = Mene.renderTree(["breakdown", { parts: [["a", 0], ["b", 0]] }]);
  var zbar = z.findAll(function (n) { return n.classList.contains("mene-breakdown-bar"); })[0];
  ok(zbar.classList.contains("is-empty"), "all-zero sum -> empty track");
  eq(z.findAll(function (n) { return n.classList.contains("mene-breakdown-seg"); }).length, 0,
     "all-zero sum -> no segments");
  eq(z.findAll(function (n) { return n.classList.contains("mene-breakdown-item"); }).length, 2,
     "legend still lists the parts");

  // untoned parts cycle the series palette by index.
  var c = Mene.renderTree(["breakdown", { parts: [["x", 1], ["y", 1]] }]);
  var cdots = c.findAll(function (n) { return n.classList.contains("mene-breakdown-dot"); });
  eq(cdots[0].style.backgroundColor, "var(--s1)", "untoned part 0 -> palette color 1");
  eq(cdots[1].style.backgroundColor, "var(--s2)", "untoned part 1 -> palette color 2");
});

group("renderTree + mountPanel — copy attr (text/code copy-to-clipboard)", function () {
  // text copy=true wraps span + button; plain text does not.
  var plain = Mene.renderTree(["text", "hi"]);
  eq(plain.className, "mene-text", "copy-less text is a bare span");
  var wrapped = Mene.renderTree(["text", { copy: true }, "deadbeef"]);
  ok(wrapped.classList.contains("mene-copy-wrap"), "copy text -> wrapped");
  var btns = wrapped.findAll(function (n) { return n.getAttribute("data-mene-copy") != null; });
  eq(btns.length, 1, "one copy button");
  eq(btns[0].getAttribute("aria-label"), "Copy to clipboard", "button labeled for a11y");

  // code copy=true keeps the pre as root and floats the button inside it.
  var codeW = Mene.renderTree(["code", { copy: true }, "aa55"]);
  ok(codeW.classList.contains("mene-code"), "code root is still the pre");
  ok(codeW.classList.contains("has-copy"), "pre marked has-copy");
  eq(codeW.findAll(function (n) { return n.getAttribute("data-mene-copy") != null; }).length, 1,
     "one copy button inside the pre");

  // click copies the WIDGET text (not the button label) via navigator.clipboard.
  var copied = [];
  loadRenderer.sandbox.navigator = {
    clipboard: { writeText: function (s) { copied.push(s); } }
  };
  var root = fake.document.createElement("div");
  Mene.mountPanel(root, ["text", { copy: true }, "00aabbcc"], function () {});
  var cbtn = root.findAll(function (n) { return n.getAttribute && n.getAttribute("data-mene-copy") != null; })[0];
  var events = [];
  root.__meneEmit = function (ev) { events.push(ev); };
  root.dispatch("click", cbtn);
  eq(copied, ["00aabbcc"], "click copies the text content");
  eq(events, [], "copy never emits a server event");
  ok(cbtn.classList.contains("is-copied"), "button flips to copied feedback");
  eq(cbtn.textContent, "copied", "button label flips");

  // code block: copies the code child's textContent.
  var root2 = fake.document.createElement("div");
  Mene.mountPanel(root2, ["code", { copy: true }, "line1"], function () {});
  var cbtn2 = root2.findAll(function (n) { return n.getAttribute && n.getAttribute("data-mene-copy") != null; })[0];
  root2.dispatch("click", cbtn2);
  eq(copied[copied.length - 1], "line1", "code copy takes the code text, not the button label");
  delete loadRenderer.sandbox.navigator;
});

group("mountPanel — table sort (client-side view state)", function () {
  var TREE = ["table", { sortable: true, on: "pick", cols: ["peer", "height"],
    rows: [["b-peer", 20], ["a-peer", 30], ["c-peer", 10]] }];
  function colText(root, col) {
    // visible first-column text per row, in DOM order
    return root.findAll(function (n) { return n.tagName === "TR" && n.getAttribute("data-mene-idx") != null; })
      .map(function (tr) {
        return tr.childNodes[col].textContent;
      });
  }
  var root = fake.document.createElement("div");
  var events = [];
  Mene.mountPanel(root, TREE, function (ev) { events.push(ev); });
  var ths = root.findAll(function (n) { return n.tagName === "TH"; });
  ok(ths[0].getAttribute("data-mene-sort-col") === "0", "sortable header tagged");
  eq(ths[0].getAttribute("role"), "button", "header focusable as a button");
  eq(colText(root, 0), ["b-peer", "a-peer", "c-peer"], "unsorted = model order");

  // 1st click: ascending by text column.
  root.dispatch("click", ths[0]);
  eq(colText(root, 0), ["a-peer", "b-peer", "c-peer"], "click 1 -> ascending");
  ok(ths[0].classList.contains("is-sorted-asc"), "asc indicator");
  eq(ths[0].getAttribute("aria-sort"), "ascending", "aria-sort asc");
  eq(events, [], "sorting never emits a server event");

  // 2nd click: descending. 3rd: back to model order.
  root.dispatch("click", ths[0]);
  eq(colText(root, 0), ["c-peer", "b-peer", "a-peer"], "click 2 -> descending");
  eq(ths[0].getAttribute("aria-sort"), "descending", "aria-sort desc");
  root.dispatch("click", ths[0]);
  eq(colText(root, 0), ["b-peer", "a-peer", "c-peer"], "click 3 -> model order restored");
  ok(!ths[0].classList.contains("is-sorted-asc") && !ths[0].classList.contains("is-sorted-desc"),
     "indicator cleared");

  // numeric column sorts numerically (10 < 20 < 30, not "10" < "20" < "30" alphabetic
  // — same here, so use values that differ: 9 vs 10 catches string sorting).
  var root2 = fake.document.createElement("div");
  Mene.mountPanel(root2, ["table", { sortable: true, cols: ["n", "v"],
    rows: [["x", 10], ["y", 9], ["z", 100]] }], function () {});
  var ths2 = root2.findAll(function (n) { return n.tagName === "TH"; });
  root2.dispatch("click", ths2[1]);
  eq(colText(root2, 1), ["9", "10", "100"], "numeric column sorts as numbers");

  // sorted row click still reports the MODEL index.
  root.dispatch("click", ths[0]);              // asc: a-peer(idx1), b-peer(0), c-peer(2)
  var firstRow = root.findAll(function (n) { return n.tagName === "TR" && n.getAttribute("data-mene-row") != null; })[0];
  root.dispatch("click", firstRow);
  eq(events, [{ on: "pick", value: { row: 1 } }], "row event carries the model index, not the visual one");

  // view state survives a re-render (same tree, fresh push): still ascending.
  Mene.mountPanel(root, TREE, function (ev) { events.push(ev); });
  eq(colText(root, 0), ["a-peer", "b-peer", "c-peer"], "sort re-applied after re-render");
});

group("mountPanel — table pagination (client-side view state)", function () {
  function tree(rows) {
    return ["table", { page_size: 2, cols: ["n"], rows: rows }];
  }
  var ROWS = [["r0"], ["r1"], ["r2"], ["r3"], ["r4"]];
  function visible(root) {
    return root.findAll(function (n) {
      return n.tagName === "TR" && n.getAttribute("data-mene-idx") != null &&
             !n.classList.contains("is-page-hidden");
    }).map(function (tr) { return tr.textContent; });
  }
  var root = fake.document.createElement("div");
  Mene.mountPanel(root, tree(ROWS), function () {});
  ok(root.firstChild.classList.contains("mene-table-box"), "paged table wrapped in a box");
  eq(visible(root), ["r0", "r1"], "page 0 shows the first window");
  var info = root.findAll(function (n) { return n.classList.contains("mene-table-pageinfo"); })[0];
  eq(info.textContent, "1-2 of 5", "page info shows the window");
  var btns = root.findAll(function (n) { return n.getAttribute && n.getAttribute("data-mene-page") != null; });
  var prev = btns[0], next = btns[1];
  ok(prev.disabled, "prev disabled on the first page");
  ok(!next.disabled, "next enabled");

  root.dispatch("click", next);
  eq(visible(root), ["r2", "r3"], "next -> second window");
  root.dispatch("click", next);
  eq(visible(root), ["r4"], "last window is the remainder");
  eq(info.textContent, "5-5 of 5", "info clamps to the total");
  ok(next.disabled, "next disabled on the last page");

  // page survives a re-render; a shrunk row set clamps the page.
  Mene.mountPanel(root, tree(ROWS), function () {});
  eq(visible(root), ["r4"], "page re-applied after re-render");
  Mene.mountPanel(root, tree([["s0"], ["s1"], ["s2"]]), function () {});
  eq(visible(root), ["s2"], "shrunk rows clamp the page to the last window");
  root.dispatch("click", prev);
  eq(visible(root), ["s0", "s1"], "prev pages back");
});

group("renderTree — timeseries/netgraph render live placeholders (id-keyed)", function () {
  var ts = Mene.renderTree(["timeseries", { id: "tps", series: [{ name: "tps", data: [1, 2, 3] }],
    window: 60, interval: 250 }]);
  ok(ts.classList.contains("mene-live"), "timeseries -> a live placeholder");
  eq(ts.getAttribute("data-mene-live"), "timeseries", "placeholder tagged with its type");
  eq(ts.getAttribute("data-mene-id"), "tps", "placeholder carries the author id");
  ok(ts.__meneAttrs && Array.isArray(ts.__meneAttrs.series), "placeholder stashes parsed attrs");

  var ng = Mene.renderTree(["netgraph", { id: "topo", nodes: [{ id: "n0" }], edges: [] }]);
  eq(ng.getAttribute("data-mene-live"), "netgraph", "netgraph placeholder type");
  eq(ng.getAttribute("data-mene-id"), "topo", "netgraph placeholder id");

  // no id -> the placeholder is marked auto-keyed (data-mene-auto) at render time; the
  // stable positional id (__auto-<type>-<ordinal>) is assigned later by the reconciler so
  // the widget persists across renders rather than getting a fresh uid each frame.
  var auto = Mene.renderTree(["timeseries", { series: [] }]);
  eq(auto.getAttribute("data-mene-auto"), "timeseries", "id-less live widget marked auto-keyed");
  ok(auto.getAttribute("data-mene-id") == null, "id-less placeholder has no id until reconcile");
});

group("eventNode — netgraph node click shape", function () {
  eq(S.eventNode("pick", "n3"), { on: "pick", value: { node: "n3" } }, "node click -> {node:id}");
  eq(S.eventNode("pick", 7), { on: "pick", value: { node: "7" } }, "node id coerced to string");
});

group("mountPanel — live-widget reconciliation (persistent controllers)", function () {
  // Same id across two renders reuses the controller's live element; a vanished id destroys
  // its controller. Under the fake DOM the controllers use their no-canvas static fallback,
  // but the reconciliation bookkeeping is identical.
  var root = fake.document.createElement("div");

  // render 1: one timeseries (id "a")
  Mene.mountPanel(root, ["stack", {},
    ["timeseries", { id: "a", series: [{ name: "x", data: [1, 2, 3] }] }]], function () {});
  var reg = root.__meneControllers;
  ok(reg && reg["a"], "a controller was created for id 'a'");
  var elA1 = reg["a"].el;
  ok(root.contains(elA1), "controller element is mounted in the tree");
  var destroyed = { a: false };
  var origDestroy = reg["a"].destroy;
  reg["a"].destroy = function () { destroyed.a = true; return origDestroy.call(this); };

  // render 2: SAME id "a" (data changed) + a NEW id "b". 'a' must be REUSED (same el,
  // not destroyed); 'b' created.
  Mene.mountPanel(root, ["stack", {},
    ["timeseries", { id: "a", series: [{ name: "x", data: [2, 3, 4] }] }],
    ["netgraph", { id: "b", nodes: [{ id: "n0" }, { id: "n1" }], edges: [["n0", "n1"]] }]],
    function () {});
  ok(root.__meneControllers["a"] === reg["a"], "same id reuses the SAME controller object");
  ok(root.__meneControllers["a"].el === elA1, "the SAME live element is reused across renders");
  ok(root.contains(elA1), "reused element is re-attached into the new tree");
  ok(!destroyed.a, "persisting id's controller is NOT destroyed");
  ok(root.__meneControllers["b"], "the new id 'b' created its own controller");

  // render 3: id "a" VANISHES (only "b" remains). 'a' must be destroyed + dropped.
  Mene.mountPanel(root, ["stack", {},
    ["netgraph", { id: "b", nodes: [{ id: "n0" }], edges: [] }]], function () {});
  ok(destroyed.a, "vanished id's controller is destroyed (rAF cancelled)");
  ok(!root.__meneControllers["a"], "vanished id dropped from the registry");
  ok(root.__meneControllers["b"], "surviving id 'b' still registered");

  // the reused controller's element stays attached (not orphaned) after reconcile
  ok(root.contains(root.__meneControllers["b"].el), "surviving controller element still mounted");
});

// -------- id-less live widget persists (stable positional key) -------------
group("② — an id-less live widget reuses ONE controller across renders", function () {
  // A no-id widget derives a stable positional key, so N renders reuse one controller
  // (ring buffer / rAF / pan-zoom preserved) instead of rebuilding it each frame.
  var root = fake.document.createElement("div");
  function renderOnce(tag, data) {
    Mene.mountPanel(root, ["stack", {},
      [tag, { series: [{ name: "x", data: data }] }]], function () {});
  }
  var firstEl = null, firstCtrl = null;
  for (var i = 0; i < 6; i++) {
    renderOnce("timeseries", [i, i + 1, i + 2]);
    var keys = Object.keys(root.__meneControllers);
    eq(keys.length, 1, "render " + (i + 1) + ": exactly one controller (not " + keys.length + ")");
    var ctrl = root.__meneControllers[keys[0]];
    if (i === 0) { firstEl = ctrl.el; firstCtrl = ctrl; }
    else {
      ok(ctrl === firstCtrl, "render " + (i + 1) + ": SAME controller object reused");
      ok(ctrl.el === firstEl, "render " + (i + 1) + ": SAME live element reused");
    }
  }
  // the derived key is the positional one (ordinal 0 for the sole same-type widget).
  ok(root.__meneControllers["__auto-timeseries-0"], "stable positional key __auto-timeseries-0");

  // two id-less widgets of the same type get distinct positional keys (0 and 1), and both
  // persist independently across a re-render.
  var root2 = fake.document.createElement("div");
  function renderTwo() {
    Mene.mountPanel(root2, ["stack", {},
      ["timeseries", { series: [{ name: "a", data: [1, 2] }] }],
      ["timeseries", { series: [{ name: "b", data: [3, 4] }] }]], function () {});
  }
  renderTwo();
  var c0 = root2.__meneControllers["__auto-timeseries-0"];
  var c1 = root2.__meneControllers["__auto-timeseries-1"];
  ok(c0 && c1 && c0 !== c1, "two id-less siblings get distinct positional controllers");
  renderTwo();
  ok(root2.__meneControllers["__auto-timeseries-0"] === c0, "sibling 0 persists across re-render");
  ok(root2.__meneControllers["__auto-timeseries-1"] === c1, "sibling 1 persists across re-render");
  eq(Object.keys(root2.__meneControllers).length, 2, "still exactly two controllers");

  // an EXPLICIT id and an id-less widget of the same type do not collide.
  var root3 = fake.document.createElement("div");
  Mene.mountPanel(root3, ["stack", {},
    ["timeseries", { id: "named", series: [] }],
    ["timeseries", { series: [] }]], function () {});
  ok(root3.__meneControllers["named"], "explicit id keyed as-is");
  ok(root3.__meneControllers["__auto-timeseries-0"], "id-less sibling keyed positionally");
  eq(Object.keys(root3.__meneControllers).length, 2, "explicit + auto keys coexist");
});

// -------- netgraph nodes are keyboard + screen-reader accessible -----------
group("③ — netgraph node has aria-label + Enter/Space emits eventNode", function () {
  // aria-label = node label, or the id when there is no label (screen-reader name).
  var root = fake.document.createElement("div");
  var events = [];
  Mene.mountPanel(root, ["netgraph", { id: "g", on: "pick",
    nodes: [{ id: "n0", label: "Node Zero" }, { id: "n1" }], edges: [["n0", "n1"]] }],
    function (ev) { events.push(ev); });

  var nodes = svgByClass(root, "mene-net-node");
  eq(nodes.length, 2, "two node <g> elements rendered");
  eq(nodes[0].getAttribute("aria-label"), "Node Zero", "node aria-label = its label");
  eq(nodes[1].getAttribute("aria-label"), "n1", "node aria-label falls back to id when unlabeled");
  // still keyboard-focusable with a button role (established affordances)
  eq(nodes[0].getAttribute("tabindex"), "0", "node is focusable");
  eq(nodes[0].getAttribute("role"), "button", "node has button role");

  // the keydown listener lives on the netgraph's own SVG element (delegated there).
  var svgEl = svgByClass(root, "mene-netgraph-svg")[0];
  ok(svgEl, "netgraph svg present");

  // Enter on a focused node emits the SAME shape as a click: {on, value:{node:id}}.
  svgEl.dispatch("keydown", nodes[0], { key: "Enter" });
  eq(events, [{ on: "pick", value: { node: "n0" } }], "Enter on a node emits eventNode");
  // Space likewise (and the key is consumed so the page doesn't scroll).
  var ev2 = svgEl.dispatch("keydown", nodes[1], { key: " " });
  eq(events[events.length - 1], { on: "pick", value: { node: "n1" } }, "Space on a node emits eventNode");
  ok(ev2.defaultPrevented, "Space is preventDefault'd (no page scroll)");
  // a keydown that isn't Enter/Space does nothing.
  events.length = 0;
  svgEl.dispatch("keydown", nodes[0], { key: "a" });
  eq(events, [], "a non-activating key on a node emits nothing");

  // a netgraph WITHOUT `on` is inert on keyboard activation (no emit, no throw).
  var root2 = fake.document.createElement("div");
  var ev2s = [];
  Mene.mountPanel(root2, ["netgraph", { id: "h", nodes: [{ id: "x" }], edges: [] }],
    function (ev) { ev2s.push(ev); });
  var svg2 = svgByClass(root2, "mene-netgraph-svg")[0];
  var n = svgByClass(root2, "mene-net-node")[0];
  svg2.dispatch("keydown", n, { key: "Enter" });
  eq(ev2s, [], "netgraph without `on` emits nothing on Enter");
});

// -------- gauge / metric carry ARIA framing --------------------------------
group("④ — gauge is an ARIA meter; metric has a summarizing aria-label", function () {
  var g = Mene.renderTree(["gauge", { value: 62, min: 0, max: 100, label: "sync", unit: "%" }]);
  eq(g.getAttribute("role"), "meter", "gauge role=meter");
  eq(g.getAttribute("aria-valuenow"), "62", "gauge aria-valuenow = value");
  eq(g.getAttribute("aria-valuemin"), "0", "gauge aria-valuemin = min");
  eq(g.getAttribute("aria-valuemax"), "100", "gauge aria-valuemax = max");
  eq(g.getAttribute("aria-label"), "sync 62%", "gauge aria-label summarizes label+value+unit");
  // defaults when min/max omitted (0..1) still produce valid numeric range attrs.
  var g2 = Mene.renderTree(["gauge", { value: 0.5 }]);
  eq(g2.getAttribute("aria-valuemin"), "0", "gauge default min 0");
  eq(g2.getAttribute("aria-valuemax"), "1", "gauge default max 1");
  ok(g2.getAttribute("role") === "meter", "gauge without label still a meter");

  // metric: aria-label = label + value + unit (value uses the same fmtMetric the tile
  // shows; unit is glued exactly as the visible text glues it). visible text stays real.
  var m = Mene.renderTree(["metric", { label: "Throughput", value: 1428, unit: "tps" }]);
  eq(m.getAttribute("aria-label"), "Throughput 1428tps", "metric aria-label summarizes label+value+unit");
  // a large value IS compacted (same fmtMetric as the tile): 1_500_000 -> 1.5M.
  var mBig = Mene.renderTree(["metric", { label: "Rows", value: 1500000, unit: "" }]);
  ok(/^Rows 1\.5M/.test(mBig.getAttribute("aria-label")), "metric aria-label uses compact value for big numbers");
  // a string value passes through verbatim in the label.
  var m2 = Mene.renderTree(["metric", { label: "Peer", value: "online" }]);
  eq(m2.getAttribute("aria-label"), "Peer online", "metric string value verbatim in label");
  // SECURITY: an evil label never becomes markup — it's a plain attribute string, and
  // the visible text node is still escaped (no IMG/SCRIPT elements created).
  var evil = Mene.renderTree(["metric", { label: "<img src=x onerror=1>", value: 1 }]);
  eq(evil.findAll(function (n) { return n.tagName === "IMG" || n.tagName === "SCRIPT"; }).length, 0,
     "metric label never becomes an element (aria-label is a plain string)");
});

// -------- timeseries rAF parks when settled + pauses when hidden -----------
// The fake DOM has no rAF/observers, so the renderer loads into a separate sandbox with a
// controllable requestAnimationFrame queue, IntersectionObserver / ResizeObserver stubs, a
// fake performance clock, and canvas getContext (so the controller takes the animated path,
// not the static fallback). This lets the test count frames and assert the loop
// parks/pauses instead of running forever.
group("① — timeseries parks when settled, pauses when hidden, cleans up on destroy", function () {
  var env = loadRendererWithRaf();
  var M = env.Mene, doc = env.doc, clock = env.clock, raf = env.raf;

  var root = doc.createElement("div");
  root.__offsetParent = {};   // visible: offsetParent !== null
  M.mountPanel(root, ["timeseries", { id: "ts", interval: 250,
    series: [{ name: "x", data: [1, 2, 3, 4] }] }], function () {});

  var ctrl = root.__meneControllers["ts"];
  ok(ctrl, "timeseries controller created");
  ok(env.io.instances.length >= 1, "an IntersectionObserver was created on the host");
  ok(env.ro.instances.length >= 1, "a ResizeObserver was created on the host");

  // update() kicked the loop: a frame is scheduled.
  ok(raf.pending() > 0, "update() schedules a rAF frame");

  // Drive frames while the scroll tween is catching up (t<1). The loop keeps scheduling
  // for ~interval, then PARKS once t>=1 and the y-scale has settled and no hover.
  var frames = 0, guard = 0;
  while (raf.pending() > 0 && guard < 2000) {
    clock.advance(20);      // < interval, so several frames animate the scroll
    raf.flush();            // run exactly the frames scheduled so far
    frames++; guard++;
    if (clock.t > 400) { /* well past interval (250ms) — should have parked by now */ }
    if (frames > 60) break; // safety: it must not run forever
  }
  ok(frames > 1, "the loop animated several frames while scrolling (" + frames + ")");
  ok(frames < 60, "the loop PARKED after settling instead of running forever (" + frames + " frames)");
  eq(raf.pending(), 0, "no frame is scheduled once settled (loop parked)");

  // Re-kick on new data: update() must restart the parked loop.
  ctrl.update({ id: "ts", interval: 250, series: [{ name: "x", data: [2, 3, 4, 5, 6] }] });
  ok(raf.pending() > 0, "new data re-kicks the parked loop");
  // let it settle again
  for (var s = 0; s < 60 && raf.pending() > 0; s++) { clock.advance(30); raf.flush(); }
  eq(raf.pending(), 0, "loop re-parks after the new data settles");

  // Hidden host (inactive tab): the IntersectionObserver fires isIntersecting:false and
  // offsetParent goes null. A tick then draws/schedules nothing, and update() with new
  // data does NOT wake a hidden loop.
  env.io.instances[0].trigger([{ isIntersecting: false }]);
  root.__offsetParent = null;
  ctrl.update({ id: "ts", interval: 250, series: [{ name: "x", data: [9, 8, 7] }] });
  eq(raf.pending(), 0, "hidden host: update() does NOT schedule a frame");
  // even a stray scheduled frame (if any) is inert while hidden — flushing does nothing.
  clock.advance(30); raf.flush();
  eq(raf.pending(), 0, "hidden host: a flushed tick neither draws nor reschedules");

  // Reveal via the IntersectionObserver -> resume (re-measure + re-arm the loop).
  root.__offsetParent = {};                   // visible again
  env.io.instances[0].trigger([{ isIntersecting: true }]);
  ok(raf.pending() > 0, "becoming visible again re-kicks the loop");
  for (var v = 0; v < 60 && raf.pending() > 0; v++) { clock.advance(30); raf.flush(); }
  eq(raf.pending(), 0, "loop parks again after the resumed data settles");

  // destroy() cancels the rAF AND disconnects both observers.
  ctrl.update({ id: "ts", interval: 250, series: [{ name: "x", data: [1, 2, 3, 4, 5] }] });
  var pendingBefore = raf.pending();
  ctrl.destroy();
  ok(env.io.instances[0].disconnected, "destroy() disconnects the IntersectionObserver");
  ok(env.ro.instances[0].disconnected, "destroy() disconnects the ResizeObserver");
  // after destroy, flushing any still-queued frame must be inert (no reschedule).
  clock.advance(30); raf.flush();
  eq(raf.pending(), 0, "destroyed controller schedules no further frames (rAF cancelled)");
  ok(pendingBefore >= 0, "sanity: destroy path exercised");
});

// ==================== in-place DOM reconciliation =========================
// mountPanel diffs the freshly-rendered target against the existing DOM and patches in
// place. These groups assert the interactivity guarantees: stable elements keep their
// identity across renders, so in-flight clicks are not eaten and focus/caret/scroll survive;
// attribute/text changes patch the same node; a structural change replaces the node; SVG
// patches correctly; and live-widget controllers persist (element reused, controller.update
// called).

group("reconcile — stable elements keep identity across re-renders", function () {
  var root = fake.document.createElement("div");
  function tree(v) {
    return ["card", { title: "Node" },
      ["stack", {},
        ["metric", { label: "Height", value: v }],
        ["button", { on: "start" }, "Start"]]];
  }
  Mene.mountPanel(root, tree(41), function () {});
  var card1 = root.findAll(function (n) { return n.classList.contains("mene-card"); })[0];
  var stack1 = root.findAll(function (n) { return n.classList.contains("mene-stack"); })[0];
  var btn1 = root.findAll(function (n) { return n.tagName === "BUTTON"; })[0];
  var metric1 = root.findAll(function (n) { return n.classList.contains("mene-metric"); })[0];

  // re-render with a structurally identical tree (only the metric value changed).
  Mene.mountPanel(root, tree(42), function () {});
  var card2 = root.findAll(function (n) { return n.classList.contains("mene-card"); })[0];
  var stack2 = root.findAll(function (n) { return n.classList.contains("mene-stack"); })[0];
  var btn2 = root.findAll(function (n) { return n.tagName === "BUTTON"; })[0];
  var metric2 = root.findAll(function (n) { return n.classList.contains("mene-metric"); })[0];

  ok(card2 === card1, "card element is the SAME object across renders (===)");
  ok(stack2 === stack1, "stack element is the SAME object across renders");
  ok(btn2 === btn1, "button element is the SAME object across renders");
  ok(metric2 === metric1, "metric element is the SAME object across renders");
  // and the panel root child itself persists (reconciled, not replaced).
  ok(root.childNodes.length === 1, "root still has exactly one panel child");
});

group("reconcile — a click still emits after an intervening re-render", function () {
  var root = fake.document.createElement("div");
  var events = [];
  Mene.mountPanel(root, ["stack", {}, ["button", { on: "go" }, "Go"]],
    function (ev) { events.push(ev); });
  var btn = root.findAll(function (n) { return n.tagName === "BUTTON"; })[0];

  // a live push re-renders the panel (identical structure) — the button must survive.
  Mene.mountPanel(root, ["stack", {}, ["button", { on: "go" }, "Go"]],
    function (ev) { events.push(ev); });
  var btnAfter = root.findAll(function (n) { return n.tagName === "BUTTON"; })[0];
  ok(btnAfter === btn, "the button is the SAME node after the re-render (not eaten)");

  // dispatching on the originally captured node still emits (delegation + node identity):
  // the node the operator pressed persists across the re-render.
  root.dispatch("click", btn);
  eq(events, [{ on: "go", value: null }], "click on the persisted button still emits");
});

group("reconcile — tab element keeps identity + click is never eaten/reverted", function () {
  var root = fake.document.createElement("div");
  var events = [];
  // active is threaded through the model (follows the last tab event), so the target's
  // `active` matches after a click round-trips.
  var activeTab = "a";
  function render() {
    Mene.mountPanel(root, ["tabs", { active: activeTab, on: "nav" },
      ["tab", { id: "a", label: "A" }, ["text", "pa"]],
      ["tab", { id: "b", label: "B" }, ["text", "pb"]]],
      function (ev) { events.push(ev); if (ev.on === "nav") { activeTab = ev.value.tab; render(); } });
  }
  render();
  var btnB1 = root.querySelectorAll(".mene-tab-btn[data-mene-tab]").filter(function (n) {
    return n.getAttribute("data-mene-tab") === "b"; })[0];

  // a live tick re-renders before the click on tab B.
  render();
  var btnB2 = root.querySelectorAll(".mene-tab-btn[data-mene-tab]").filter(function (n) {
    return n.getAttribute("data-mene-tab") === "b"; })[0];
  ok(btnB2 === btnB1, "tab button keeps identity across a live re-render");

  // click tab B: switches immediately, emits once, and does not revert (active is threaded
  // through the model and re-rendered): panel B stays shown, B active.
  root.dispatch("click", btnB1);
  eq(events.filter(function (e) { return e.on === "nav"; }),
     [{ on: "nav", value: { tab: "b" } }], "tab click emits exactly once (not eaten)");
  var panelB = root.querySelectorAll("[data-mene-tab-panel]").filter(function (n) {
    return n.getAttribute("data-mene-tab-panel") === "b"; })[0];
  var panelA = root.querySelectorAll("[data-mene-tab-panel]").filter(function (n) {
    return n.getAttribute("data-mene-tab-panel") === "a"; })[0];
  eq(panelB.style.display, "", "selected panel B is shown after the click round-trip");
  eq(panelA.style.display, "none", "panel A hidden (did not revert under the re-render)");
  var btnBNow = root.querySelectorAll(".mene-tab-btn[data-mene-tab]").filter(function (n) {
    return n.getAttribute("data-mene-tab") === "b"; })[0];
  ok(btnBNow.classList.contains("is-active"), "tab B stays active (server target agrees)");
});

group("reconcile — attribute / text / prop changes patch in place (identity kept)", function () {
  var root = fake.document.createElement("div");
  // metric value text
  Mene.mountPanel(root, ["metric", { label: "Peers", value: 8 }], function () {});
  var metric = root.findAll(function (n) { return n.classList.contains("mene-metric"); })[0];
  var valEl = root.findAll(function (n) { return n.classList.contains("mene-metric-value"); })[0];
  ok(/8/.test(valEl.textDump()), "precondition: value shows 8");
  Mene.mountPanel(root, ["metric", { label: "Peers", value: 12 }], function () {});
  var metric2 = root.findAll(function (n) { return n.classList.contains("mene-metric"); })[0];
  var valEl2 = root.findAll(function (n) { return n.classList.contains("mene-metric-value"); })[0];
  ok(metric2 === metric, "metric node identity preserved on a value change");
  ok(valEl2 === valEl, "value element identity preserved");
  ok(/12/.test(valEl2.textDump()) && !/(^|\D)8(\D|$)/.test(valEl2.textDump()),
     "value text patched in place to 12 (not a fresh node)");

  // button label (text) + disabled (DOM property) patch in place
  var root2 = fake.document.createElement("div");
  Mene.mountPanel(root2, ["button", { on: "x" }, "Save"], function () {});
  var b = root2.findAll(function (n) { return n.tagName === "BUTTON"; })[0];
  eq(b.textDump(), "Save", "precondition: label Save");
  ok(!b.disabled, "precondition: enabled");
  Mene.mountPanel(root2, ["button", { on: "x", disabled: true }, "Saving…"], function () {});
  var b2 = root2.findAll(function (n) { return n.tagName === "BUTTON"; })[0];
  ok(b2 === b, "button identity preserved across label + disabled change");
  eq(b2.textDump(), "Saving…", "label text patched in place");
  ok(b2.disabled === true, "disabled property patched in place");
  // disabled -> enabled clears the flag (the target does not set .disabled).
  Mene.mountPanel(root2, ["button", { on: "x" }, "Save"], function () {});
  var b3 = root2.findAll(function (n) { return n.tagName === "BUTTON"; })[0];
  ok(b3 === b, "button identity preserved across disabled -> enabled");
  ok(!b3.disabled, "disabled cleared when the target no longer disables the button");

  // checkbox checked -> unchecked patches the .checked prop in place on the same node.
  var rootC = fake.document.createElement("div");
  Mene.mountPanel(rootC, ["checkbox", { name: "f", on: "t", checked: true }], function () {});
  var cbox = rootC.findAll(function (n) { return n.tagName === "INPUT"; })[0];
  ok(cbox.checked === true, "precondition: checkbox checked");
  Mene.mountPanel(rootC, ["checkbox", { name: "f", on: "t" }], function () {});
  var cbox2 = rootC.findAll(function (n) { return n.tagName === "INPUT"; })[0];
  ok(cbox2 === cbox, "checkbox identity preserved across checked -> unchecked");
  ok(cbox2.checked === false, "checked cleared in place when target unchecks");

  // an attribute REMOVED from the target is removed from the node (confirm -> gone)
  var root3 = fake.document.createElement("div");
  Mene.mountPanel(root3, ["button", { on: "wipe", confirm: "sure?" }, "Wipe"], function () {});
  var wb = root3.findAll(function (n) { return n.tagName === "BUTTON"; })[0];
  eq(wb.getAttribute("data-mene-confirm"), "sure?", "precondition: confirm attr present");
  Mene.mountPanel(root3, ["button", { on: "wipe" }, "Wipe"], function () {});
  var wb2 = root3.findAll(function (n) { return n.tagName === "BUTTON"; })[0];
  ok(wb2 === wb, "button identity preserved when an attribute is dropped");
  eq(wb2.getAttribute("data-mene-confirm"), null, "removed attribute is gone from the node");

  // select: model value change re-selects the right option (prop reflected) on same node
  var root4 = fake.document.createElement("div");
  Mene.mountPanel(root4, ["select", { name: "m", value: "a",
    options: [["a", "A"], ["b", "B"]] }], function () {});
  var sel = root4.findAll(function (n) { return n.tagName === "SELECT"; })[0];
  eq(sel.value, "a", "precondition: select value a");
  Mene.mountPanel(root4, ["select", { name: "m", value: "b",
    options: [["a", "A"], ["b", "B"]] }], function () {});
  var sel2 = root4.findAll(function (n) { return n.tagName === "SELECT"; })[0];
  ok(sel2 === sel, "select identity preserved across a value change");
  eq(sel2.value, "b", "select value patched in place to b (option.selected reflected)");
});

group("reconcile — a different widget at the same slot REPLACES the node", function () {
  var root = fake.document.createElement("div");
  Mene.mountPanel(root, ["stack", {}, ["metric", { label: "X", value: 1 }]], function () {});
  var first = root.findAll(function (n) { return n.classList.contains("mene-metric"); })[0];
  ok(first, "precondition: a metric is present");

  // swap the metric for a gauge at the same position -> structurally different -> replace.
  Mene.mountPanel(root, ["stack", {}, ["gauge", { value: 0.5 }]], function () {});
  var gauge = root.findAll(function (n) { return n.classList.contains("mene-gauge"); })[0];
  var metricGone = root.findAll(function (n) { return n.classList.contains("mene-metric"); });
  ok(gauge, "the gauge now occupies the slot");
  eq(metricGone.length, 0, "the metric element was removed (replaced, not patched into a gauge)");
  ok(gauge !== first, "the slot holds a NEW element (structural replace)");
  // the stack container itself persisted (only its child was swapped).
  var stack = root.findAll(function (n) { return n.classList.contains("mene-stack"); })[0];
  ok(stack.contains(gauge), "gauge is a child of the persisted stack");
});

group("reconcile — SVG nodes patch by nodeName + namespace", function () {
  var root = fake.document.createElement("div");
  Mene.mountPanel(root, ["chart", { kind: "bar", data: [1, 2, 3] }], function () {});
  var svgEl = root.findAll(function (n) { return n.tagName === "SVG"; })[0];
  ok(svgEl && svgEl.namespaceURI === "http://www.w3.org/2000/svg", "chart root is SVG-namespaced");
  eq(root.findAll(function (n) { return n.tagName === "RECT"; }).length, 3, "3 bars initially");

  // more data -> same <svg> element, bar count patched (SVG children reconciled).
  Mene.mountPanel(root, ["chart", { kind: "bar", data: [1, 2, 3, 4, 5] }], function () {});
  var svgEl2 = root.findAll(function (n) { return n.tagName === "SVG"; })[0];
  ok(svgEl2 === svgEl, "the <svg> element identity is preserved across a data change");
  eq(root.findAll(function (n) { return n.tagName === "RECT"; }).length, 5,
     "bars patched to 5 (SVG children reconciled by nodeName)");
  // the reconciled rects are still in the SVG namespace (not HTML-namespaced).
  var rect0 = root.findAll(function (n) { return n.tagName === "RECT"; })[0];
  eq(rect0.namespaceURI, "http://www.w3.org/2000/svg", "reconciled rect stays SVG-namespaced");
});

group("reconcile — focused input: uncommitted value wins, identity + caret kept", function () {
  var root = fake.document.createElement("div");
  Mene.mountPanel(root, ["field", { name: "q", kind: "text", value: "server-1" }],
    function () {});
  var input = root.findAll(function (n) { return n.tagName === "INPUT"; })[0];

  // operator focuses and edits (uncommitted), caret mid-string.
  input.focus();
  input.value = "server-XYZ";
  input.setSelectionRange(3, 3);

  // a live re-render arrives with a DIFFERENT model value for the same field.
  Mene.mountPanel(root, ["field", { name: "q", kind: "text", value: "server-9" }],
    function () {});
  var input2 = root.findAll(function (n) { return n.tagName === "INPUT"; })[0];
  ok(input2 === input, "focused input keeps its identity across the re-render");
  ok(fake.document.activeElement === input2, "focus is retained (element never torn down)");
  eq(input2.value, "server-XYZ", "uncommitted edit wins over the model value while focused");
  eq(input2.selectionStart, 3, "caret start preserved");
  eq(input2.selectionEnd, 3, "caret end preserved");

  // once blurred, the next re-render's model value shows through.
  input2.blur();
  Mene.mountPanel(root, ["field", { name: "q", kind: "text", value: "server-9" }],
    function () {});
  var input3 = root.findAll(function (n) { return n.tagName === "INPUT"; })[0];
  ok(input3 === input, "input identity still preserved after blur");
  eq(input3.value, "server-9", "after blur, the committed model value is applied");
});

group("reconcile — live widget persists (same element + controller.update, not recreated)", function () {
  var root = fake.document.createElement("div");
  Mene.mountPanel(root, ["stack", {},
    ["metric", { label: "TPS", value: 100 }],
    ["timeseries", { id: "tps", series: [{ name: "x", data: [1, 2, 3] }] }]],
    function () {});
  var ctrl = root.__meneControllers["tps"];
  ok(ctrl, "timeseries controller created");
  var liveEl = ctrl.el;
  ok(root.contains(liveEl), "live element mounted");
  // count controller.update() calls across the next render.
  var updates = 0;
  var realUpdate = ctrl.update;
  ctrl.update = function (a) { updates++; return realUpdate.call(this, a); };

  // a live push: new series data + a changed sibling metric.
  Mene.mountPanel(root, ["stack", {},
    ["metric", { label: "TPS", value: 140 }],
    ["timeseries", { id: "tps", series: [{ name: "x", data: [2, 3, 4, 5] }] }]],
    function () {});

  ok(root.__meneControllers["tps"] === ctrl, "SAME controller object reused (not recreated)");
  ok(root.__meneControllers["tps"].el === liveEl, "SAME live element reused (canvas not torn down)");
  ok(root.contains(liveEl), "reused live element still mounted after reconcile");
  ok(updates >= 1, "controller.update(attrs) called with the new data (" + updates + ")");
  // the sibling metric reconciled in place around the live element.
  var val = root.findAll(function (n) { return n.classList.contains("mene-metric-value"); })[0];
  ok(/140/.test(val.textDump()), "sibling metric patched in place alongside the live widget");
});

group("reconcile — a form keeps each unsent edit across live re-renders", function () {
  var root = fake.document.createElement("div"), events = [];
  function emit(e) { events.push(e); }
  function tree(height, a, b, c, d) {
    return ["stack", {},
      ["metric", { label: "height", value: height }],
      ["form", { on: "cfg" },
        ["field", { name: "a", kind: "text", value: a }],
        ["field", { name: "b", kind: "text", value: b }],
        ["checkbox", { name: "c", label: "c", checked: c }],
        ["select", { name: "d", value: d, options: [["x", "X"], ["y", "Y"], ["z", "Z"]] }],
        ["submit", {}, "Apply"]]];
  }
  function input(name) {
    return root.querySelectorAll("[data-mene-input][name]").filter(function (n) {
      return n.getAttribute("name") === name; })[0];
  }
  function chosen() {
    return input("d").querySelectorAll("option").filter(function (o) { return o.selected; })
      .map(function (o) { return o.value; }).join();
  }
  function choose(v) {
    input("d").querySelectorAll("option").forEach(function (o) { o.selected = o.value === v; });
  }
  Mene.mountPanel(root, tree(1, "10", "10", false, "x"), emit);

  // The operator edits a, goes to b, ticks the box and picks y. Then the height changes.
  input("a").focus(); input("a").value = "20";
  input("b").focus(); input("b").value = "30";
  input("c").focus(); input("c").checked = true;
  input("d").focus(); choose("y");
  Mene.mountPanel(root, tree(2, "10", "10", false, "x"), emit);
  eq(input("a").value, "20", "the first edit stays when the focus moves on");
  eq(input("b").value, "30", "the second edit stays too");
  eq(!!input("c").checked, true, "a ticked box stays ticked");
  eq(chosen(), "y", "a picked option stays picked");

  // A value that the model changes still shows through.
  fake.document.activeElement = null;
  Mene.mountPanel(root, tree(3, "11", "10", false, "x"), emit);
  eq(input("a").value, "11", "a new model value wins");
  eq(input("b").value, "30", "the other edit stays");

  // The form sends the edits. After that, a value that the program refused goes back.
  root.dispatch("submit", root.querySelectorAll("form[data-mene-on]")[0]);
  eq(events[0] && events[0].on, "cfg", "the form sends its event");
  eq(events[0].value.b, "30", "the form sends the edits");
  eq(events[0].value.c, true, "the form sends the box");
  Mene.mountPanel(root, tree(4, "11", "10", false, "x"), emit);
  eq(input("b").value, "10", "a refused value goes back to the model value");
  eq(!!input("c").checked, false, "a refused box goes back too");
  eq(chosen(), "x", "a refused option goes back too");

  // Another input that comes to the same place takes nothing of the edit.
  var place = fake.document.createElement("div");
  Mene.mountPanel(place, ["field", { name: "old", value: "1" }], emit);
  place.querySelectorAll("[data-mene-input]")[0].value = "typed";
  Mene.mountPanel(place, ["field", { name: "new", value: "1" }], emit);
  eq(place.querySelectorAll("[data-mene-input]")[0].value, "1", "a new field starts with its model value");
});

// ================================ summary =================================
console.log("");
if (failed === 0) {
  console.log("PASS — " + passed + " assertions, 0 failures.");
  process.exit(0);
} else {
  console.log("FAIL — " + passed + " passed, " + failed + " failed:");
  failures.forEach(function (f) { console.log("  - " + f); });
  process.exit(1);
}
