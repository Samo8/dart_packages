// The page's inline CSS and JavaScript. No URLs: the file must open from
// file:// with no network.

/// The page's styles, light and dark.
const htmlCss = r'''
:root {
  --bg: #f6f7f9; --card: #ffffff; --head: #eef1f5; --line: #c9d1db;
  --text: #1b2430; --muted: #6b7685; --edge: #74839a; --hot: #1f6feb;
  --panel: #ffffff; --hl: rgba(31, 111, 235, .18);
  --fullScan: #d6336c; --tempBTree: #e8890c; --automaticIndex: #7048e8;
  --clean: #2f9e44; --pk: #b08800; --fk: #1f6feb; --idx: #2f9e44;
  color-scheme: light;
}
@media (prefers-color-scheme: dark) {
  :root:not([data-theme=light]) {
    --bg: #0f141a; --card: #18202a; --head: #212c38; --line: #334152;
    --text: #e6edf3; --muted: #93a1b1; --edge: #8b9bb2; --hot: #58a6ff;
    --panel: #151c24; --hl: rgba(88, 166, 255, .24);
    --fullScan: #f06595; --tempBTree: #ffa94d; --automaticIndex: #9775fa;
    --clean: #51cf66; --pk: #e3b341; --fk: #58a6ff; --idx: #51cf66;
    color-scheme: dark;
  }
}
:root[data-theme=dark] {
  --bg: #0f141a; --card: #18202a; --head: #212c38; --line: #334152;
  --text: #e6edf3; --muted: #93a1b1; --edge: #8b9bb2; --hot: #58a6ff;
  --panel: #151c24; --hl: rgba(88, 166, 255, .24);
  --fullScan: #f06595; --tempBTree: #ffa94d; --automaticIndex: #9775fa;
  --clean: #51cf66; --pk: #e3b341; --fk: #58a6ff; --idx: #51cf66;
  color-scheme: dark;
}
html, body { height: 100%; margin: 0; }
body {
  display: flex; flex-direction: column; background: var(--bg);
  color: var(--text);
  font: 13px system-ui, -apple-system, "Segoe UI", Roboto, sans-serif;
}
[hidden] { display: none !important; }
.bar {
  display: flex; gap: 8px; align-items: center; flex-wrap: wrap;
  padding: 6px 10px; border-bottom: 1px solid var(--line);
}
.bar .title { margin-right: 8px; }
.spacer { flex: 1; }
button, input[type=search] {
  font: inherit; color: inherit; background: var(--card);
  border: 1px solid var(--line); border-radius: 6px; padding: 3px 9px;
}
button { cursor: pointer; }
button:hover { border-color: var(--hot); }
.tabs button.on { background: var(--hot); border-color: var(--hot); color: #fff; }
.zoom button { min-width: 30px; }
.toggle { display: inline-flex; gap: 4px; align-items: center; }
.legend {
  padding: 4px 10px; border-bottom: 1px solid var(--line); color: var(--muted);
}
.legend summary { cursor: pointer; }
.legend ul { margin: 6px 0 4px; padding-left: 18px; line-height: 1.9; }
body.schema .r-only { display: none; }
.sw {
  display: inline-block; width: 12px; height: 10px; border-radius: 2px;
  margin: 0 4px 0 6px; vertical-align: -1px; box-sizing: border-box;
  border: 2px solid var(--line); background: var(--card);
}
.sw.k-fullScan { border-color: var(--fullScan); }
.sw.k-tempBTree { border-color: var(--tempBTree); }
.sw.k-automaticIndex { border-color: var(--automaticIndex); }
.sw.k-clean { border-color: var(--clean); }
.sw.k-writes { border: 2px dashed var(--fk); }
.sw.k-unchecked { border-color: var(--line); background: var(--head); opacity: .6; }
.sw.row { border: 0; width: 22px; background: color-mix(in srgb, var(--fullScan) 30%, transparent); }
.ln { display: inline-block; width: 24px; border-top: 2px solid var(--edge); vertical-align: 3px; margin: 0 4px; }
.ln.dashed { border-top-style: dashed; }
.bdg { font: 700 9px system-ui, sans-serif; border: 1px solid; border-radius: 3px; padding: 0 3px; }
.bdg.b-PK { color: var(--pk); } .bdg.b-FK { color: var(--fk); } .bdg.b-IDX { color: var(--idx); }
.tag {
  display: inline-block; border: 1px solid var(--muted); color: var(--muted);
  border-radius: 3px; padding: 0 4px; margin-right: 4px; font: 700 10px system-ui, sans-serif;
}
.kind.k-fullScan { background: var(--fullScan); }
.kind.k-tempBTree { background: var(--tempBTree); }
.kind.k-automaticIndex { background: var(--automaticIndex); }
.kind.k-clean { background: var(--clean); }
.kind.k-write { background: var(--fk); }
#counts { margin-left: 12px; }
#panel details.test { opacity: .75; }
main { position: relative; flex: 1; min-height: 0; display: flex; }
.view {
  display: block; flex: 1; width: 100%; height: 100%; touch-action: none;
  user-select: none; -webkit-user-select: none; cursor: grab;
}
.view:active { cursor: grabbing; }
.view text { font: 12px ui-monospace, SFMono-Regular, Menlo, Consolas, monospace; fill: var(--text); }
.card { cursor: pointer; }
.card .bg { fill: var(--card); stroke: var(--line); stroke-width: 1; }
.card .head { fill: var(--head); }
.card .tname { font-weight: 700; }
.card .count, .card .type { fill: var(--muted); }
.card .rowbg { fill: transparent; }
.badge rect { fill: none; stroke-width: 1; }
.badge text { font-size: 9px; font-weight: 700; }
.b-PK rect { stroke: var(--pk); } .b-PK text { fill: var(--pk); }
.b-FK rect { stroke: var(--fk); } .b-FK text { fill: var(--fk); }
.b-IDX rect { stroke: var(--idx); } .b-IDX text { fill: var(--idx); }
.card.k-fullScan .bg { stroke: var(--fullScan); stroke-width: 2; }
.card.k-tempBTree .bg { stroke: var(--tempBTree); stroke-width: 2; }
.card.k-automaticIndex .bg { stroke: var(--automaticIndex); stroke-width: 2; }
.card.k-clean .bg { stroke: var(--clean); }
.card.k-writes .bg { stroke: var(--fk); stroke-dasharray: 5 3; }
.card.k-unchecked { opacity: .55; }
.card.k-fullScan .head { fill: color-mix(in srgb, var(--fullScan) 22%, var(--card)); }
.card.k-tempBTree .head { fill: color-mix(in srgb, var(--tempBTree) 22%, var(--card)); }
.card.k-automaticIndex .head { fill: color-mix(in srgb, var(--automaticIndex) 22%, var(--card)); }
.rowbg.k-fullScan { fill: color-mix(in srgb, var(--fullScan) 20%, transparent); }
.rowbg.k-tempBTree { fill: color-mix(in srgb, var(--tempBTree) 20%, transparent); }
.rowbg.k-automaticIndex { fill: color-mix(in srgb, var(--automaticIndex) 20%, transparent); }
.card .rowbg.hl { fill: var(--hl); }
.card.flash .bg { stroke: var(--hot); stroke-width: 3; }
.card.sel .bg { stroke: var(--hot); stroke-width: 2; }
.edge .line { fill: none; stroke: var(--edge); stroke-width: 1.6; }
.edge.link .line { stroke-dasharray: 6 4; }
.edge .arrow, .edge .dot { fill: var(--edge); }
.edge .hit { fill: none; stroke: transparent; stroke-width: 12; cursor: help; }
.edge.hot .line { stroke: var(--hot); stroke-width: 2.4; }
.edge.hot .arrow, .edge.hot .dot { fill: var(--hot); }
.view text.label {
  font: 600 11px system-ui, sans-serif; fill: var(--muted);
  letter-spacing: .05em; text-transform: uppercase;
}
.view text.note { font: 13px system-ui, sans-serif; fill: var(--muted); }
.node { cursor: pointer; }
.node rect { fill: var(--card); stroke: var(--line); }
.node.k-fullScan rect { stroke: var(--fullScan); stroke-width: 2; }
.node.k-tempBTree rect { stroke: var(--tempBTree); stroke-width: 2; }
.node.k-automaticIndex rect { stroke: var(--automaticIndex); stroke-width: 2; }
.node.hot rect { stroke: var(--hot); stroke-width: 2; }
.cedge { fill: none; stroke: var(--edge); opacity: .7; }
.cedge.k-fullScan { stroke: var(--fullScan); }
.cedge.k-tempBTree { stroke: var(--tempBTree); }
.cedge.k-automaticIndex { stroke: var(--automaticIndex); }
.cedge.k-clean { stroke: var(--clean); }
.cedge.hot { opacity: 1; stroke-width: 4; }
.cedge.dim, .node.dim { opacity: .2; }
#panel {
  position: absolute; top: 0; right: 0; bottom: 0; width: min(560px, 92vw);
  overflow: auto; background: var(--panel); border-left: 1px solid var(--line);
  padding: 10px 16px 24px; box-shadow: -6px 0 18px rgba(0, 0, 0, .12);
  box-sizing: border-box;
}
#panel-close { position: sticky; top: 0; float: right; }
#panel h2 { margin: 4px 0 2px; font: 700 16px ui-monospace, Menlo, Consolas, monospace; }
#panel h3 { margin: 16px 0 6px; font-size: 13px; }
#panel h4 { margin: 10px 0 4px; font-size: 12px; color: var(--muted); }
#panel table { border-collapse: collapse; width: 100%; font: 12px ui-monospace, Menlo, Consolas, monospace; }
#panel td { padding: 2px 6px 2px 0; vertical-align: top; }
#panel .muted, #panel td.type { color: var(--muted); }
#panel pre {
  margin: 0; white-space: pre-wrap; word-break: break-word; background: var(--bg);
  padding: 8px; border-radius: 6px; font: 12px ui-monospace, Menlo, Consolas, monospace;
}
#panel details { border: 1px solid var(--line); border-radius: 6px; margin: 6px 0; padding: 4px 8px; }
#panel summary { cursor: pointer; font: 12px ui-monospace, Menlo, Consolas, monospace; }
#panel ul { margin: 0; padding-left: 18px; }
.kind {
  display: inline-block; color: #fff; border-radius: 3px; padding: 0 5px;
  margin-right: 4px; font: 700 10px system-ui, sans-serif;
}
.status { color: var(--muted); font-size: 11px; margin-right: 4px; }
#tip {
  position: fixed; pointer-events: none; z-index: 9; max-width: 60vw;
  background: var(--text); color: var(--bg); padding: 3px 7px; border-radius: 4px;
  font: 12px ui-monospace, Menlo, Consolas, monospace; white-space: pre;
}
''';

/// The page's script: drawing, edges, zoom and pan, search, the report
/// overlay, the side panel and SVG export.
const htmlJs = r'''
(function () {
  'use strict';
  var D = JSON.parse(document.getElementById('data').textContent);
  var M = D.metrics;
  var NS = document.getElementById('schema-view').namespaceURI;
  var KINDS = ['fullScan', 'automaticIndex', 'tempBTree'];
  var KIND_TEXT = {
    fullScan: 'full scan', automaticIndex: 'automatic index',
    tempBTree: 'temp B-tree', clean: 'clean', write: 'write'
  };
  var tables = new Map(D.tables.map(function (t) { return [t.name, t]; }));
  var report = D.mode === 'report';
  var includeTests = !!D.includeTests;

  function $(id) { return document.getElementById(id); }
  function svg(name, attrs, parent, text) {
    var e = document.createElementNS(NS, name);
    for (var k in attrs) e.setAttribute(k, attrs[k]);
    if (text != null) e.textContent = text;
    if (parent) parent.appendChild(e);
    return e;
  }
  function h(tag, attrs, children) {
    var e = document.createElement(tag);
    for (var k in attrs || {}) {
      if (k === 'text') e.textContent = attrs[k];
      else if (k === 'class') e.className = attrs[k];
      else e.setAttribute(k, attrs[k]);
    }
    (children || []).forEach(function (c) {
      if (c != null) e.appendChild(typeof c === 'string' ? document.createTextNode(c) : c);
    });
    return e;
  }
  function worst(kinds) {
    for (var i = 0; i < KINDS.length; i++) if (kinds.has(KINDS[i])) return KINDS[i];
    return null;
  }
  // The statements that colour tables and count: app call sites, plus
  // test ones when the toggle is on.
  function visible() {
    return D.statements.filter(function (s) { return includeTests || !s.test; });
  }
  // The new issue kinds [s] has on [table]; issues the baseline accepts
  // (known) do not colour tables. Each issue's table is resolved in Dart
  // (QueryReport.tableOf), so the page counts what the report counts.
  function kindsOn(s, table) {
    var out = new Set();
    s.issues.forEach(function (i) { if (i.table === table && !i.known) out.add(i.kind); });
    return out;
  }

  // ---- Tooltip --------------------------------------------------------------
  var tip = $('tip');
  function showTip(text, e) {
    tip.textContent = text;
    tip.hidden = false;
    moveTip(e);
  }
  // Next to the cursor, flipped left or up near the window's edges.
  function moveTip(e) {
    var w = tip.offsetWidth, ht = tip.offsetHeight, x = e.clientX + 14, y = e.clientY + 14;
    if (x + w > window.innerWidth - 4) x = Math.max(4, e.clientX - 14 - w);
    if (y + ht > window.innerHeight - 4) y = Math.max(4, e.clientY - 14 - ht);
    tip.style.left = x + 'px';
    tip.style.top = y + 'px';
  }
  function tipOn(el, text) {
    el.addEventListener('pointerenter', function (e) { showTip(text, e); });
    el.addEventListener('pointermove', moveTip);
    el.addEventListener('pointerleave', hideTip);
  }
  function hideTip() { tip.hidden = true; }

  // ---- Zoom and pan -----------------------------------------------------------
  function viewer(el, bounds) {
    var v = { el: el, g: el.querySelector('.viewport'), k: 1, x: 0, y: 0, bounds: bounds };
    function clamp(k) { return Math.max(0.05, Math.min(4, k)); }
    v.apply = function () {
      v.g.setAttribute('transform', 'translate(' + v.x + ',' + v.y + ') scale(' + v.k + ')');
    };
    v.size = function () { var r = el.getBoundingClientRect(); return [r.width, r.height]; };
    v.zoomAt = function (px, py, f) {
      var k = clamp(v.k * f);
      v.x = px - (px - v.x) * k / v.k;
      v.y = py - (py - v.y) * k / v.k;
      v.k = k;
      v.apply();
    };
    v.zoomCenter = function (f) { var s = v.size(); v.zoomAt(s[0] / 2, s[1] / 2, f); };
    v.show = function (b, k) {
      var s = v.size();
      v.k = clamp(k);
      v.x = (s[0] - b.w * v.k) / 2 - b.x * v.k;
      v.y = (s[1] - b.h * v.k) / 2 - b.y * v.k;
      v.apply();
    };
    v.fit = function () {
      var b = bounds(), s = v.size(), pad = 24;
      if (!b || !s[0] || !s[1]) return;
      v.show(b, Math.min((s[0] - 2 * pad) / b.w, (s[1] - 2 * pad) / b.h, 1.5));
    };
    v.actual = function () {
      var s = v.size();
      v.zoomAt(s[0] / 2, s[1] / 2, 1 / v.k);
    };
    v.local = function (cx, cy) {
      var r = el.getBoundingClientRect();
      return [(cx - r.left - v.x) / v.k, (cy - r.top - v.y) / v.k];
    };

    el.addEventListener('wheel', function (e) {
      e.preventDefault();
      var r = el.getBoundingClientRect();
      // Trackpad pinch arrives as a wheel event with ctrlKey.
      v.zoomAt(e.clientX - r.left, e.clientY - r.top,
        Math.exp(-e.deltaY * (e.ctrlKey ? 0.01 : 0.0015)));
    }, { passive: false });

    var pts = new Map(), act = null;
    function pinchState() {
      var p = Array.from(pts.values());
      return {
        pinch: true,
        d: Math.hypot(p[0][0] - p[1][0], p[0][1] - p[1][1]),
        m: [(p[0][0] + p[1][0]) / 2, (p[0][1] + p[1][1]) / 2]
      };
    }
    el.addEventListener('pointerdown', function (e) {
      if (e.button !== 0 && e.pointerType === 'mouse') return;
      pts.set(e.pointerId, [e.clientX, e.clientY]);
      try { el.setPointerCapture(e.pointerId); } catch (_) {}
      if (pts.size === 2) { act = pinchState(); return; }
      if (pts.size > 2) return;
      var drag = e.target.closest('[data-drag]');
      var click = e.target.closest('[data-click]');
      act = {
        sx: e.clientX, sy: e.clientY, moved: false,
        click: click && click.getAttribute('data-click'),
        drag: drag && v.onDrag ? drag.getAttribute('data-drag') : null,
        last: v.local(e.clientX, e.clientY),
        px: v.x, py: v.y
      };
    });
    el.addEventListener('pointermove', function (e) {
      if (!pts.has(e.pointerId)) return;
      pts.set(e.pointerId, [e.clientX, e.clientY]);
      if (!act) return;
      if (act.pinch) {
        if (pts.size < 2) return;
        var n = pinchState(), r = el.getBoundingClientRect();
        v.x += n.m[0] - act.m[0];
        v.y += n.m[1] - act.m[1];
        v.zoomAt(n.m[0] - r.left, n.m[1] - r.top, n.d / (act.d || 1));
        act = n;
        return;
      }
      if (Math.hypot(e.clientX - act.sx, e.clientY - act.sy) > 3) act.moved = true;
      if (!act.moved) return;
      hideTip();
      if (act.drag) {
        var p = v.local(e.clientX, e.clientY);
        v.onDrag(act.drag, p[0] - act.last[0], p[1] - act.last[1]);
        act.last = p;
      } else {
        v.x = act.px + e.clientX - act.sx;
        v.y = act.py + e.clientY - act.sy;
        v.apply();
      }
    });
    function up(e) {
      if (!pts.delete(e.pointerId)) return;
      if (act && !act.pinch && !act.moved && e.type === 'pointerup' && v.onClick) {
        v.onClick(act.click);
      }
      if (act && act.drag && act.moved && v.onDragEnd) v.onDragEnd();
      act = null;
    }
    el.addEventListener('pointerup', up);
    el.addEventListener('pointercancel', up);
    return v;
  }

  // ---- Schema view ------------------------------------------------------------
  var schemaSvg = $('schema-view');
  var schemaView = viewer(schemaSvg, schemaBounds);
  var edgeLayer = svg('g', { 'class': 'edges' }, schemaView.g);
  var cardLayer = svg('g', { 'class': 'cards' }, schemaView.g);
  var cards = new Map(), rowEls = new Map();

  function schemaBounds() {
    if (!D.tables.length) return { x: 0, y: 0, w: 480, h: 120 };
    var x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity;
    D.tables.forEach(function (t) {
      x0 = Math.min(x0, t.x); y0 = Math.min(y0, t.y);
      x1 = Math.max(x1, t.x + t.w); y1 = Math.max(y1, t.y + t.h);
    });
    // Room for edges that loop around a card.
    return { x: x0 - 24, y: y0, w: x1 - x0 + 48, h: y1 - y0 };
  }

  function rowY(t, column) {
    var i = t.rows.findIndex(function (r) { return r.name === column; });
    return t.y + (i < 0 ? M.headerHeight / 2 : M.headerHeight + i * M.rowHeight + M.rowHeight / 2);
  }

  function drawCards() {
    D.tables.forEach(function (t) {
      var g = svg('g', {
        'class': 'card', 'data-drag': t.name, 'data-click': 'table:' + t.name,
        transform: 'translate(' + t.x + ',' + t.y + ')'
      }, cardLayer);
      var hh = M.headerHeight, r = 6;
      svg('rect', { 'class': 'bg', x: 0, y: 0, width: t.w, height: t.h, rx: r }, g);
      svg('path', {
        'class': 'head',
        d: 'M0,' + r + ' a' + r + ',' + r + ' 0 0 1 ' + r + ',-' + r + ' H' + (t.w - r) +
          ' a' + r + ',' + r + ' 0 0 1 ' + r + ',' + r + ' V' + hh + ' H0 Z'
      }, g);
      var idx = t.indexes.map(function (i) { return '  ' + i.name + ' (' + i.columns.join(', ') + ')'; });
      svg('text', { 'class': 'tname', x: M.padding, y: 18 }, g, t.name);
      svg('text', { 'class': 'count', x: t.w - M.padding, y: 18, 'text-anchor': 'end' }, g,
        String(t.rows.length));
      // On top of the header text, so the whole header shows the tooltip.
      var head = svg('rect', { 'class': 'hit', x: 0, y: 0, width: t.w, height: hh, fill: 'transparent' }, g);
      tipOn(head, t.name + ', ' + t.rows.length + ' columns' +
        (idx.length ? '\nIndexes:\n' + idx.join('\n') : '\nNo indexes'));
      var rows = new Map();
      t.rows.forEach(function (row, i) {
        var y = hh + i * M.rowHeight;
        var rg = svg('g', { 'class': 'row' }, g);
        rows.set(row.name, svg('rect', {
          'class': 'rowbg', x: 1, y: y, width: t.w - 2, height: M.rowHeight
        }, rg));
        if (row.indexes.length) tipOn(rg, 'Indexes:\n' + row.indexes.map(function (n) { return '  ' + n; }).join('\n'));
        svg('text', { x: M.padding, y: y + 14 }, rg, row.name);
        svg('text', {
          'class': 'type', x: M.padding + (row.name.length + 1) * M.charWidth, y: y + 14
        }, rg, row.type);
        var bx = t.w - M.padding;
        row.badges.slice().reverse().forEach(function (b) {
          var bw = 26;
          bx -= bw;
          var bg = svg('g', { 'class': 'badge b-' + b }, rg);
          svg('rect', { x: bx, y: y + 3, width: bw, height: 14, rx: 3 }, bg);
          svg('text', { x: bx + bw / 2, y: y + 13.5, 'text-anchor': 'middle' }, bg, b);
          bx -= 4;
        });
      });
      cards.set(t.name, g);
      rowEls.set(t.name, rows);
    });
    if (!D.tables.length) {
      svg('text', { 'class': 'note', x: 0, y: 40 }, schemaView.g, report
        ? 'No schema recorded: call collector.addSchema(db) in the tests.'
        : 'No tables.');
    }
  }

  // The simple route, used when the router finds no way around the cards.
  function directRoute(a, ya, b, yb) {
    var ar = a.x + a.w, br = b.x + b.w, m;
    if (a === b) {
      var out = ar + 18;
      if (Math.abs(ya - yb) < 1) yb += 0.01;
      return [[ar, ya], [out, ya], [out, yb], [ar, yb]];
    }
    if (ar + 16 <= b.x) { m = (ar + b.x) / 2; return [[ar, ya], [m, ya], [m, yb], [b.x, yb]]; }
    if (br + 16 <= a.x) { m = (br + a.x) / 2; return [[a.x, ya], [m, ya], [m, yb], [br, yb]]; }
    var right = Math.max(ar, br) + 20, left = Math.min(a.x, b.x) - 20;
    return (right - ar) + (right - br) <= (a.x - left) + (b.x - left)
      ? [[ar, ya], [right, ya], [right, yb], [br, yb]]
      : [[a.x, ya], [left, ya], [left, yb], [b.x, yb]];
  }

  // Orthogonal routes from the child row to the parent row that go around
  // every card: shortest paths on a grid of lanes just outside the cards,
  // with a cost per bend and per lane already taken, so edges spread out
  // instead of sharing one corridor.
  var STUB = 14, MARGIN = 6, LANE = 8, LANES = 3, BEND = 30, REUSE = 120;

  // Where each join leaves and enters: the middle of its row. Joins to the
  // same column end at the same point and share one arrowhead.
  function endpoints() {
    return D.joins.map(function (j) {
      var a = tables.get(j.from), b = tables.get(j.to);
      return { j: j, a: a, b: b, ya: rowY(a, j.fromColumn), yb: rowY(b, j.toColumn) };
    });
  }

  function grid(ends) {
    var obs = D.tables.map(function (t) {
      return [t.x - MARGIN, t.y - MARGIN, t.x + t.w + MARGIN, t.y + t.h + MARGIN];
    });
    function inside(x, y) {
      return obs.some(function (o) { return x > o[0] && x < o[2] && y > o[1] && y < o[3]; });
    }
    function crosses(x1, y1, x2, y2) {
      var lx = Math.min(x1, x2), hx = Math.max(x1, x2), ly = Math.min(y1, y2), hy = Math.max(y1, y2);
      return obs.some(function (o) { return lx < o[2] && hx > o[0] && ly < o[3] && hy > o[1]; });
    }
    var xs = new Set(), ys = new Set();
    obs.forEach(function (o) {
      for (var l = 0; l < LANES; l++) {
        var d = STUB - MARGIN + l * LANE;
        xs.add(o[0] - d); xs.add(o[2] + d); ys.add(o[1] - d); ys.add(o[3] + d);
      }
    });
    ends.forEach(function (e) { ys.add(e.ya); ys.add(e.yb); });
    function sorted(set) { return Array.from(set).sort(function (p, q) { return p - q; }); }
    xs = sorted(xs); ys = sorted(ys);
    var W = xs.length, H = ys.length;
    var node = new Uint8Array(W * H), right = new Uint8Array(W * H), down = new Uint8Array(W * H);
    for (var k = 0; k < H; k++) {
      for (var i = 0; i < W; i++) {
        var n = k * W + i;
        node[n] = inside(xs[i], ys[k]) ? 1 : 0;
        right[n] = i + 1 < W && !crosses(xs[i], ys[k], xs[i + 1], ys[k]) ? 0 : 1;
        down[n] = k + 1 < H && !crosses(xs[i], ys[k], xs[i], ys[k + 1]) ? 0 : 1;
      }
    }
    return {
      xs: xs, ys: ys, W: W, H: H, node: node, right: right, down: down,
      used: new Uint8Array(W * H * 2)
    };
  }

  function route(e, g) {
    var a = e.a, b = e.b, ya = e.ya, yb = e.yb;
    if (a === b && Math.abs(ya - yb) < 1) return directRoute(a, ya, b, yb);
    var W = g.W, xs = g.xs, ys = g.ys;
    function at(x, y) { return ys.indexOf(y) * W + xs.indexOf(x); }
    var starts = [[a.x - STUB, ya, a.x], [a.x + a.w + STUB, ya, a.x + a.w]];
    var ends = [[b.x - STUB, yb, b.x], [b.x + b.w + STUB, yb, b.x + b.w]];
    // Dijkstra over (node, direction): 0 horizontal, 1 vertical.
    var dist = new Float64Array(W * g.H * 2).fill(Infinity);
    var prev = new Int32Array(W * g.H * 2).fill(-1);
    var heap = [];
    function push(c, s) {
      heap.push([c, s]);
      var n = heap.length - 1;
      while (n > 0) {
        var p = (n - 1) >> 1;
        if (heap[p][0] <= heap[n][0]) break;
        var t = heap[p]; heap[p] = heap[n]; heap[n] = t; n = p;
      }
    }
    function pop() {
      var top = heap[0], last = heap.pop();
      if (heap.length) {
        heap[0] = last;
        var n = 0;
        for (;;) {
          var l = 2 * n + 1, r = l + 1, m = n;
          if (l < heap.length && heap[l][0] < heap[m][0]) m = l;
          if (r < heap.length && heap[r][0] < heap[m][0]) m = r;
          if (m === n) break;
          var t = heap[m]; heap[m] = heap[n]; heap[n] = t; n = m;
        }
      }
      return top;
    }
    var goal = new Map();
    ends.forEach(function (p) {
      var n = at(p[0], p[1]);
      if (n >= 0 && !g.node[n]) goal.set(n, p);
    });
    starts.forEach(function (p) {
      var n = at(p[0], p[1]);
      if (n < 0 || g.node[n]) return;
      dist[n * 2] = STUB;
      push(STUB, n * 2);
    });
    var found = -1, best = Infinity;
    while (heap.length) {
      var cur = pop(), state = cur[1];
      if (cur[0] > dist[state]) continue;
      if (cur[0] >= best) break;
      var node = state >> 1, dir = state & 1;
      if (goal.has(node)) {
        // Arriving vertically costs one more bend into the side.
        var total = cur[0] + (dir ? BEND : 0);
        if (total < best) { best = total; found = state; }
      }
      var i = node % W, k = (node - i) / W;
      // [next node, step index in used, blocked, direction]
      var moves = [
        i + 1 < W ? [node + 1, node * 2, g.right[node], 0] : null,
        i > 0 ? [node - 1, (node - 1) * 2, g.right[node - 1], 0] : null,
        k + 1 < g.H ? [node + W, node * 2 + 1, g.down[node], 1] : null,
        k > 0 ? [node - W, (node - W) * 2 + 1, g.down[node - W], 1] : null
      ];
      for (var m = 0; m < 4; m++) {
        var mv = moves[m];
        if (!mv || mv[2] || g.node[mv[0]]) continue;
        var ni = mv[0] % W, nk = (mv[0] - ni) / W;
        var c = cur[0] + Math.abs(xs[ni] - xs[i]) + Math.abs(ys[nk] - ys[k]) +
          (mv[3] !== dir ? BEND : 0) + g.used[mv[1]] * REUSE;
        var ns = mv[0] * 2 + mv[3];
        if (c < dist[ns]) { dist[ns] = c; prev[ns] = state; push(c, ns); }
      }
    }
    if (found < 0) return directRoute(a, ya, b, yb);
    var nodes = [];
    for (var s = found; s >= 0; s = prev[s]) nodes.push(s >> 1);
    nodes.reverse();
    // Take the lanes, so later edges pick others.
    for (var q = 1; q < nodes.length; q++) {
      var u = Math.min(nodes[q - 1], nodes[q]), v = Math.max(nodes[q - 1], nodes[q]);
      var step = v - u === 1 ? u * 2 : u * 2 + 1;
      if (g.used[step] < 255) g.used[step]++;
    }
    var pts = nodes.map(function (n) { var x = n % W; return [xs[x], ys[(n - x) / W]]; });
    var first = starts.find(function (p) { return p[0] === pts[0][0] && p[1] === pts[0][1]; });
    var last = goal.get(found >> 1);
    pts.unshift([first[2], first[1]]);
    pts.push([last[2], last[1]]);
    // Drop points in the middle of a straight run.
    return pts.filter(function (p, n) {
      if (n === 0 || n === pts.length - 1) return true;
      var q2 = pts[n - 1], r = pts[n + 1];
      return !((q2[0] === p[0] && p[0] === r[0]) || (q2[1] === p[1] && p[1] === r[1]));
    });
  }

  function rounded(pts, r) {
    var p = pts.filter(function (q, i) {
      return i === 0 || Math.hypot(q[0] - pts[i - 1][0], q[1] - pts[i - 1][1]) > 0.5;
    });
    var d = 'M' + p[0][0] + ',' + p[0][1];
    for (var i = 1; i < p.length - 1; i++) {
      var a = p[i - 1], b = p[i], c = p[i + 1];
      var l1 = Math.hypot(b[0] - a[0], b[1] - a[1]), l2 = Math.hypot(c[0] - b[0], c[1] - b[1]);
      var rr = Math.min(r, l1 / 2, l2 / 2);
      d += ' L' + (b[0] + (a[0] - b[0]) / l1 * rr) + ',' + (b[1] + (a[1] - b[1]) / l1 * rr) +
        ' Q' + b[0] + ',' + b[1] + ' ' + (b[0] + (c[0] - b[0]) / l2 * rr) + ',' +
        (b[1] + (c[1] - b[1]) / l2 * rr);
    }
    var e = p[p.length - 1], f = p[p.length - 2];
    var l = Math.hypot(e[0] - f[0], e[1] - f[1]) || 1, back = Math.min(ARROW, l);
    return {
      d: d + ' L' + (e[0] - (e[0] - f[0]) / l * back) + ',' + (e[1] - (e[1] - f[1]) / l * back),
      start: p[0], end: e, before: f
    };
  }

  var ARROW = 9;
  function arrow(end, before) {
    var dx = end[0] - before[0], dy = end[1] - before[1], l = Math.hypot(dx, dy) || 1;
    dx /= l; dy /= l;
    var bx = end[0] - dx * ARROW, by = end[1] - dy * ARROW;
    return end[0] + ',' + end[1] + ' ' + (bx - dy * 4.5) + ',' + (by + dx * 4.5) + ' ' +
      (bx + dy * 4.5) + ',' + (by - dx * 4.5);
  }

  function highlight(j, on) {
    [[j.from, j.fromColumn], [j.to, j.toColumn]].forEach(function (c) {
      var rows = rowEls.get(c[0]), row = rows && rows.get(c[1]);
      if (row) row.classList.toggle('hl', on);
    });
  }

  var edgeEls = [];
  function drawEdges() {
    edgeLayer.textContent = '';
    edgeEls = D.joins.map(function (j) {
      var g = svg('g', { 'class': 'edge' + (j.declared ? '' : ' link') }, edgeLayer);
      var e = {
        j: j,
        line: svg('path', { 'class': 'line' }, g),
        arrow: svg('polygon', { 'class': 'arrow' }, g),
        dot: svg('circle', { 'class': 'dot', r: 2.8 }, g),
        hit: svg('path', { 'class': 'hit' }, g)
      };
      var text = j.from + '.' + j.fromColumn + ' → ' + j.to + '.' + j.toColumn +
        (j.declared ? '  (foreign key)' : '  (link)');
      e.hit.addEventListener('pointerenter', function (ev) {
        g.classList.add('hot'); highlight(j, true); showTip(text, ev);
      });
      e.hit.addEventListener('pointermove', moveTip);
      e.hit.addEventListener('pointerleave', function () {
        g.classList.remove('hot'); highlight(j, false); hideTip();
      });
      return e;
    });
    routeEdges();
  }

  // Reroutes every edge, or, while [table] is dragged, only its edges, the
  // quick way.
  function routeEdges(table) {
    var ends = endpoints(), g = table ? null : grid(ends);
    // Short edges first: they get the nearest lanes.
    var order = ends.map(function (e, n) { return n; }).sort(function (p, q) {
      function len(e) { return Math.abs(e.a.x - e.b.x) + Math.abs(e.ya - e.yb); }
      return len(ends[p]) - len(ends[q]) || p - q;
    });
    order.forEach(function (n) {
      var e = edgeEls[n], end = ends[n];
      if (table && e.j.from !== table && e.j.to !== table) return;
      var path = rounded(table ? directRoute(end.a, end.ya, end.b, end.yb) : route(end, g), 8);
      e.line.setAttribute('d', path.d);
      e.hit.setAttribute('d', path.d);
      e.arrow.setAttribute('points', arrow(path.end, path.before));
      e.dot.setAttribute('cx', path.start[0]);
      e.dot.setAttribute('cy', path.start[1]);
    });
  }

  schemaView.onDrag = function (name, dx, dy) {
    var t = tables.get(name);
    t.x += dx; t.y += dy;
    cards.get(name).setAttribute('transform', 'translate(' + t.x + ',' + t.y + ')');
    routeEdges(name);
  };
  schemaView.onDragEnd = function () { routeEdges(); };

  // ---- Report overlay ---------------------------------------------------------
  function overlay() {
    if (!report) return;
    var vis = visible();
    var tableKinds = new Map(), touched = new Set(), written = new Set(), colKinds = new Map();
    function add(map, key, kinds) {
      var s = map.get(key) || new Set();
      kinds.forEach(function (k) { s.add(k); });
      map.set(key, s);
    }
    vis.forEach(function (s) {
      s.tables.forEach(function (t) {
        (s.checked ? touched : written).add(t);
        add(tableKinds, t, kindsOn(s, t));
      });
      s.suggestions.forEach(function (sg) {
        var kinds = kindsOn(s, sg.table);
        sg.columns.forEach(function (c) { add(colKinds, sg.table + '.' + c, kinds); });
      });
    });
    cards.forEach(function (g, name) {
      KINDS.concat(['clean', 'writes', 'unchecked']).forEach(function (k) { g.classList.remove('k-' + k); });
      var k = worst(tableKinds.get(name) || new Set());
      if (k) g.classList.add('k-' + k);
      else if (touched.has(name)) g.classList.add('k-clean');
      else if (written.has(name)) g.classList.add('k-writes');
      else g.classList.add('k-unchecked');
      rowEls.get(name).forEach(function (rect, col) {
        KINDS.forEach(function (kk) { rect.classList.remove('k-' + kk); });
        var ck = worst(colKinds.get(name + '.' + col) || new Set());
        if (ck) rect.classList.add('k-' + ck);
      });
    });
    var flagged = 0;
    tableKinds.forEach(function (s) { if (s.size) flagged++; });
    var withIssues = vis.filter(function (s) { return s.status === 'new'; }).length;
    var tests = D.statements.length - vis.length;
    $('counts').textContent = flagged + ' of ' + D.tables.length + ' tables flagged, ' +
      withIssues + ' of ' + vis.length + ' statements with issues' +
      (tests ? ' (' + tests + ' from test code not counted)' : '');
  }

  // ---- Side panel -------------------------------------------------------------
  // [shown]: what the open panel lists, to draw it again when the test
  // toggle changes.
  var panel = $('panel'), body = $('panel-body'), selected = null, shown = null;
  function closePanel() {
    panel.hidden = true;
    shown = null;
    if (selected) selected.classList.remove('sel');
    selected = null;
  }
  $('panel-close').addEventListener('click', closePanel);
  document.addEventListener('keydown', function (e) { if (e.key === 'Escape') closePanel(); });

  function kindTag(k) { return h('span', { 'class': 'kind k-' + k, text: KIND_TEXT[k] }); }

  function statementBlock(s, open) {
    var kinds = new Set(s.issues.map(function (i) { return i.kind; }));
    var tags = kinds.size ? Array.from(kinds).map(kindTag)
      : [kindTag(s.checked ? 'clean' : 'write')];
    if (s.test) tags.unshift(h('span', { 'class': 'tag', text: 'test' }));
    if (s.stream) tags.unshift(h('span', { 'class': 'tag', text: 'stream' }));
    var counted = includeTests || !s.test;
    var sql = s.sql.replace(/\s+/g, ' ');
    var d = h('details', {}, [
      h('summary', {}, tags.concat([
        s.status !== 'clean' ? h('span', { 'class': 'status', text: s.status }) : null,
        sql.length > 90 ? sql.slice(0, 90) + '…' : sql
      ])),
      h('h4', { text: 'SQL' }), h('pre', { text: s.sql }),
      h('h4', { text: 'Plan' }), h('pre', { text: s.plan || '(none)' }),
      h('h4', { text: 'Call site' }), h('pre', {
        text: s.callSite ? s.callSite + (s.stream ? ' (stream)' : '')
          : s.stream ? D.streamLabel : 'unknown'
      }),
      s.suggestions.length && counted ? h('h4', { text: 'Suggested index' }) : null,
      s.suggestions.length && counted ? h('pre', {
        text: s.suggestions.map(function (x) {
          return (x.lowValue ? '-- low value: ' + x.lowValue + '\n'
            : x.candidate ? '-- candidate: check how selective the columns are\n' : '') + x.sql;
        }).join('\n')
      }) : null,
      s.test && !counted ? h('p', { 'class': 'muted',
        text: 'Run from test code: not counted, no index suggested.' }) : null
    ]);
    if (s.test) d.className = 'test';
    if (open) d.open = true;
    return d;
  }

  function statementsSection(list, title) {
    var out = [h('h3', { text: title + ' (' + list.length + ')' })];
    if (!list.length) out.push(h('p', { 'class': 'muted', text: 'None recorded.' }));
    var opened = 0;
    function rank(s) { return (includeTests || !s.test ? 0 : 100) - s.issues.length; }
    list.slice().sort(function (a, b) { return rank(a) - rank(b); })
      .forEach(function (s) {
        out.push(statementBlock(s, s.issues.length > 0 && (includeTests || !s.test) && opened++ < 2));
      });
    return out;
  }

  function openTable(name) {
    var t = tables.get(name);
    if (!t) return;
    shown = { table: name };
    if (selected) selected.classList.remove('sel');
    selected = cards.get(name);
    if (selected) selected.classList.add('sel');
    var joins = D.joins.filter(function (j) { return j.from === name || j.to === name; });
    var parts = [
      h('h2', { text: t.name }),
      h('div', { 'class': 'muted', text: t.rows.length + ' columns, ' + joins.length + ' joins' }),
      h('h3', { text: 'Columns' }),
      h('table', {}, t.rows.map(function (r) {
        return h('tr', {}, [
          h('td', { text: r.name }), h('td', { 'class': 'type', text: r.type }),
          h('td', { text: r.badges.join(' ') })
        ]);
      })),
      h('h3', { text: 'Indexes' }),
      t.indexes.length ? h('ul', {}, t.indexes.map(function (i) {
        return h('li', { text: i.name + ' (' + i.columns.join(', ') + ')' +
          (i.unique ? ', unique' : '') + (i.origin === 'pk' ? ', primary key' : '') });
      })) : h('p', { 'class': 'muted', text: 'None.' })
    ];
    if (joins.length) {
      parts.push(h('h3', { text: 'Joins' }), h('ul', {}, joins.map(function (j) {
        return h('li', { text: j.from + '.' + j.fromColumn + ' → ' + j.to + '.' + j.toColumn +
          (j.declared ? '' : ' (link)') });
      })));
    }
    if (report) {
      parts = parts.concat(statementsSection(D.statements.filter(function (s) {
        return s.tables.indexOf(name) >= 0;
      }), 'Statements'));
    }
    showPanel(parts);
  }

  function openFile(file) {
    if (selected) selected.classList.remove('sel');
    selected = null;
    shown = { file: file };
    showPanel([h('h2', { text: file })].concat(statementsSection(D.statements.filter(function (s) {
      return (s.file || '(unknown call site)') === file;
    }), 'Statements')));
  }

  function showPanel(parts) {
    body.textContent = '';
    parts.forEach(function (p) { if (p) body.appendChild(p); });
    panel.hidden = false;
    panel.scrollTop = 0;
  }

  function onClick(target) {
    if (!target) return;
    var i = target.indexOf(':');
    var kind = target.slice(0, i), id = target.slice(i + 1);
    if (kind === 'table') openTable(id);
    if (kind === 'file') openFile(id);
  }
  schemaView.onClick = onClick;

  // ---- Code -> tables view -------------------------------------------------------
  var codeSvg = $('code-view');
  var codeBox = null;
  var codeView = viewer(codeSvg, function () { return codeBox; });
  codeView.onClick = onClick;

  function drawCode() {
    var g = codeView.g;
    g.textContent = '';
    var vis = visible(), links = new Map(), files = new Set(), names = new Set();
    vis.forEach(function (s) {
      var f = s.file || (s.stream ? '(stream queries)' : '(unknown call site)');
      files.add(f);
      s.tables.forEach(function (t) {
        names.add(t);
        var key = f + '\n' + t;
        var l = links.get(key) || { file: f, table: t, n: 0, kinds: new Set() };
        l.n++;
        kindsOn(s, t).forEach(function (k) { l.kinds.add(k); });
        links.set(key, l);
      });
    });
    if (!vis.length) {
      svg('text', { 'class': 'note', x: 0, y: 20 }, g, 'No statements. Record clean ones too ' +
        'with QueryReportCollector(dir, recordAll: true).');
      codeBox = { x: -10, y: 0, w: 640, h: 40 };
      return;
    }
    var left = Array.from(files).sort(), right = Array.from(names).sort();
    function width(list) {
      return list.reduce(function (w, s) { return Math.max(w, s.length); }, 0) * M.charWidth + 2 * M.padding;
    }
    var lw = width(left), rw = width(right), gap = 260, step = 30, nh = 22;
    var lh = left.length * step, rh = right.length * step, top = Math.max(lh, rh);
    var pos = new Map(), nodes = [];
    left.forEach(function (f, i) { pos.set('file:' + f, [lw, (top - lh) / 2 + i * step + nh / 2]); });
    right.forEach(function (t, i) { pos.set('table:' + t, [lw + gap, (top - rh) / 2 + i * step + nh / 2]); });
    var edgeG = svg('g', {}, g), edges = [];
    links.forEach(function (l) {
      var a = pos.get('file:' + l.file), b = pos.get('table:' + l.table), mx = (a[0] + b[0]) / 2;
      var k = worst(l.kinds) || 'clean';
      var p = svg('path', {
        'class': 'cedge k-' + k,
        d: 'M' + a[0] + ',' + a[1] + ' C' + mx + ',' + a[1] + ' ' + mx + ',' + b[1] + ' ' + b[0] + ',' + b[1],
        'stroke-width': 1.5 + Math.min(4, Math.log2(l.n))
      }, edgeG);
      var text = l.file + ' → ' + l.table + ': ' + l.n + (l.n === 1 ? ' statement' : ' statements') +
        (l.kinds.size ? ', ' + Array.from(l.kinds).map(function (x) { return KIND_TEXT[x]; }).join(', ') : ', clean');
      p.addEventListener('pointerenter', function (e) { p.classList.add('hot'); showTip(text, e); });
      p.addEventListener('pointermove', moveTip);
      p.addEventListener('pointerleave', function () { p.classList.remove('hot'); hideTip(); });
      edges.push({ el: p, file: l.file, table: l.table });
    });
    function node(kind, id, x, y, w, k) {
      var n = svg('g', { 'class': 'node' + (k ? ' k-' + k : ''), 'data-click': kind + ':' + id }, g);
      svg('rect', { x: x, y: y - nh / 2, width: w, height: nh, rx: 5 }, n);
      svg('text', { x: x + M.padding, y: y + 4 }, n, id);
      n.addEventListener('pointerenter', function () {
        edges.forEach(function (e) {
          var on = kind === 'file' ? e.file === id : e.table === id;
          e.el.classList.toggle('hot', on);
          e.el.classList.toggle('dim', !on);
        });
      });
      n.addEventListener('pointerleave', function () {
        edges.forEach(function (e) { e.el.classList.remove('hot', 'dim'); });
      });
      nodes.push(n);
    }
    left.forEach(function (f) {
      var ks = new Set();
      links.forEach(function (l) { if (l.file === f) l.kinds.forEach(function (k) { ks.add(k); }); });
      var p = pos.get('file:' + f);
      node('file', f, 0, p[1], lw, worst(ks));
    });
    right.forEach(function (t) {
      var ks = new Set();
      links.forEach(function (l) { if (l.table === t) l.kinds.forEach(function (k) { ks.add(k); }); });
      var p = pos.get('table:' + t);
      node('table', t, p[0], p[1], rw, worst(ks));
    });
    svg('text', { 'class': 'label', x: 0, y: -10 }, g, 'Dart files');
    svg('text', { 'class': 'label', x: lw + gap, y: -10 }, g, 'Tables');
    codeBox = { x: -10, y: -28, w: lw + gap + rw + 20, h: top + 28 };
  }

  // ---- Controls ---------------------------------------------------------------
  var current = schemaView, codeDrawn = false;
  function show(view) {
    var code = view === 'code';
    // SVG elements have no .hidden property: set the attribute.
    schemaSvg.toggleAttribute('hidden', code);
    codeSvg.toggleAttribute('hidden', !code);
    document.querySelectorAll('.tabs button').forEach(function (b) {
      b.classList.toggle('on', b.getAttribute('data-view') === view);
    });
    current = code ? codeView : schemaView;
    if (code && !codeDrawn) { drawCode(); codeDrawn = true; requestAnimationFrame(codeView.fit); }
  }
  document.querySelectorAll('.tabs button').forEach(function (b) {
    b.addEventListener('click', function () { show(b.getAttribute('data-view')); });
  });
  $('zoom-in').addEventListener('click', function () { current.zoomCenter(1.25); });
  $('zoom-out').addEventListener('click', function () { current.zoomCenter(0.8); });
  $('zoom-fit').addEventListener('click', function () { current.fit(); });
  $('zoom-100').addEventListener('click', function () { current.actual(); });
  $('include-tests').checked = includeTests;
  $('include-tests').addEventListener('change', function (e) {
    includeTests = e.target.checked;
    overlay();
    if (codeDrawn) { drawCode(); }
    if (shown && shown.table != null) openTable(shown.table);
    else if (shown) openFile(shown.file);
  });

  var list = $('table-names');
  D.tables.forEach(function (t) { list.appendChild(h('option', { value: t.name })); });
  function find(q) {
    q = q.trim().toLowerCase();
    if (!q) return;
    var t = D.tables.find(function (x) { return x.name.toLowerCase() === q; }) ||
      D.tables.find(function (x) { return x.name.toLowerCase().indexOf(q) >= 0; });
    if (!t) return;
    show('schema');
    schemaView.show({ x: t.x - 40, y: t.y - 40, w: t.w + 80, h: t.h + 80 }, Math.max(1, schemaView.k));
    var g = cards.get(t.name);
    g.classList.add('flash');
    setTimeout(function () { g.classList.remove('flash'); }, 1200);
  }
  $('search').addEventListener('change', function (e) { find(e.target.value); });
  $('search').addEventListener('keydown', function (e) { if (e.key === 'Enter') find(e.target.value); });

  var root = document.documentElement;
  try { var saved = localStorage.getItem('drift_query_doctor.theme'); if (saved) root.setAttribute('data-theme', saved); } catch (_) {}
  $('theme').addEventListener('click', function () {
    var dark = getComputedStyle(root).colorScheme.indexOf('dark') >= 0;
    root.setAttribute('data-theme', dark ? 'light' : 'dark');
    try { localStorage.setItem('drift_query_doctor.theme', dark ? 'light' : 'dark'); } catch (_) {}
  });

  // ---- Save as SVG --------------------------------------------------------------
  var STYLE = ['fill', 'stroke', 'stroke-width', 'stroke-dasharray', 'opacity', 'font-family',
    'font-size', 'font-weight', 'letter-spacing', 'text-transform', 'text-anchor'];
  $('save-svg').addEventListener('click', function () {
    var v = current, b = v.bounds(), pad = 20;
    var src = v.el.querySelectorAll('*'), clone = v.el.cloneNode(true);
    var dst = clone.querySelectorAll('*');
    src.forEach(function (s, i) {
      var d = dst[i];
      if (s.classList.contains('hit')) { d.remove(); return; }
      var cs = getComputedStyle(s);
      STYLE.forEach(function (p) { d.style.setProperty(p, cs.getPropertyValue(p)); });
      d.removeAttribute('class');
      d.removeAttribute('data-drag');
      d.removeAttribute('data-click');
    });
    clone.querySelector('g').removeAttribute('transform');
    ['id', 'class', 'hidden', 'style'].forEach(function (a) { clone.removeAttribute(a); });
    var vb = [b.x - pad, b.y - pad, b.w + 2 * pad, b.h + 2 * pad];
    clone.setAttribute('viewBox', vb.join(' '));
    clone.setAttribute('width', vb[2]);
    clone.setAttribute('height', vb[3]);
    var bg = document.createElementNS(NS, 'rect');
    ['x', 'y', 'width', 'height'].forEach(function (a, i) { bg.setAttribute(a, vb[i]); });
    bg.setAttribute('fill', getComputedStyle(document.body).backgroundColor);
    clone.insertBefore(bg, clone.firstChild);
    var blob = new Blob([new XMLSerializer().serializeToString(clone)], { type: 'image/svg+xml' });
    var a = h('a', { href: URL.createObjectURL(blob), download: (current === codeView ? 'code-tables' : 'schema') + '.svg' });
    document.body.appendChild(a);
    a.click();
    setTimeout(function () { URL.revokeObjectURL(a.href); a.remove(); }, 1000);
  });

  // ---- Start ------------------------------------------------------------------
  drawCards();
  drawEdges();
  overlay();
  requestAnimationFrame(function () {
    schemaView.fit();
    // Deep links: #code opens the Code -> tables view, #table=name a panel.
    var hash = location.hash.slice(1);
    try { hash = decodeURIComponent(hash); } catch (e) { /* keep it raw */ }
    if (hash === 'code' && report) show('code');
    if (hash.indexOf('table=') === 0) openTable(hash.slice(6));
  });
})();
''';
