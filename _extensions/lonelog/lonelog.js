/* Lonelog for Quarto — interactivity.
   Reads the JSON blob #ll-data (tag snapshots + element index) and adds:
   reader toolbar (mechanics / tags / notes toggles, codex), tag popovers showing
   the element's state at that point of the story, mention highlighting with
   prev/next navigation, a codex drawer (filters, per-entity timeline, full-text
   search of the log), a stats drawer (dice, tables and oracle answers, with
   expected distributions), collapsible rounds. */
(function () {
  "use strict";
  var doc = document;
  var blobEl = doc.getElementById("ll-data");
  if (!blobEl) return;
  var data;
  try { data = JSON.parse(blobEl.textContent); } catch (e) { return; }
  var snaps = data.snaps || [], elems = data.elems || [], types = data.types || {};
  var opt = data.options || {};
  var DARK_THEMES = { scifi: 1, terminal: 1 };   // always dark
  var ADAPTIVE_THEMES = { fantasy: 1 };          // follow the site's light / dark mode
  var THEMES = [["none", "Default"], ["fantasy", "Fantasy"], ["scifi", "Sci-fi"], ["noir", "Noir"], ["terminal", "Terminal"]];
  var byKey = {};
  elems.forEach(function (e) { byKey[e.key] = e; });

  /* ---------- tiny helpers ---------- */
  function el(tag, cls, text) {
    var n = doc.createElement(tag);
    if (cls) n.className = cls;
    if (text != null) n.textContent = text;
    return n;
  }
  function store(k, v) { try { if (v === undefined) return localStorage.getItem("ll:" + k); localStorage.setItem("ll:" + k, v); } catch (e) { return null; } }
  function typeClass(t) { return "ll-t-" + String(t).replace(/[^A-Za-z0-9]/g, ""); }
  function snapById(id) { return snaps[Number(id) - 1] || null; }
  function icon(type) {
    // reuse a chip's icon of the same type if one exists on the page
    var src = doc.querySelector(".ll-tag." + typeClass(type) + " > svg.ll-ic");
    return src ? src.cloneNode(true) : null;
  }
  function currentTheme() { return doc.documentElement.getAttribute("data-ll-theme") || "none"; }
  function siteDark() {
    var b = doc.body.classList;
    if (b.contains("quarto-dark")) return true;
    if (b.contains("quarto-light")) return false;
    // no Quarto toggle: look at the first opaque background up the tree, else the OS preference
    for (var n = doc.body; n; n = n.parentElement) {
      var m = getComputedStyle(n).backgroundColor.match(/[\d.]+/g);
      if (m && m.length >= 3 && (m.length < 4 || parseFloat(m[3]) > 0.5)) return (0.299 * m[0] + 0.587 * m[1] + 0.114 * m[2]) < 110;
    }
    return !!(window.matchMedia && matchMedia("(prefers-color-scheme: dark)").matches);
  }
  function isDark() {
    var th = currentTheme();
    if (th === "none" || ADAPTIVE_THEMES[th]) return siteDark();
    return !!DARK_THEMES[th];
  }
  // toggle(name, force) leaves the attribute alone when nothing changes, so the observers below cannot loop
  function syncTheme() {
    var root = doc.documentElement.classList;
    root.toggle("ll-site-dark", siteDark());
    root.toggle("ll-dark", isDark());
  }
  syncTheme();
  new MutationObserver(syncTheme).observe(doc.documentElement, { attributes: true, attributeFilter: ["data-ll-theme", "class"] });
  new MutationObserver(syncTheme).observe(doc.body, { attributes: true, attributeFilter: ["class"] });

  /* ---------- snapshot -> DOM ---------- */
  function row(label) {
    var r = el("div", "ll-pop-row");
    r.appendChild(el("em", null, label));
    return r;
  }
  function vchip(label, val) {
    var s = el("span", "ll-v");
    if (label) s.appendChild(el("em", null, label));
    s.appendChild(el("b", null, val));
    return s;
  }
  function renderSnap(s, into) {
    if (!s) return;
    if (s.plain && s.plain.length) {
      var r = row("State");
      s.plain.forEach(function (p) { r.appendChild(el("span", "ll-v", p)); });
      into.appendChild(r);
    }
    (s.cats || []).forEach(function (c) {
      var r2 = row(c.name || "");
      (c.items || []).forEach(function (p) { r2.appendChild(el("span", "ll-v", p)); });
      into.appendChild(r2);
    });
    if (s.stats && s.stats.length) {
      var r3 = row("Stats");
      s.stats.forEach(function (st) {
        if (st.die) { r3.appendChild(vchip(st.label, st.die)); return; }
        var v = st.v == null ? "" : String(st.v);
        if (st.rel && typeof st.v === "number") v = (st.v > 0 ? "+" : "\u2212") + Math.abs(st.v) + " net";
        if (st.max != null) v += "/" + st.max;
        var chip = vchip(st.label, v);
        var max = st.max != null ? st.max : st.peak;
        if (typeof st.v === "number" && max && !st.rel) {
          var hp = el("span", "ll-hp"), f = el("span");
          var pct = Math.max(0, Math.min(1, st.v / max));
          f.style.width = (pct * 100).toFixed(0) + "%";
          hp.appendChild(f);
          hp.classList.add(pct <= 0.34 ? "low" : pct <= 0.67 ? "mid" : "ok");
          chip.appendChild(hp);
        }
        r3.appendChild(chip);
      });
      into.appendChild(r3);
    }
    if (s.count != null) { var r4 = row("Count"); r4.appendChild(vchip("", "×" + s.count)); into.appendChild(r4); }
    if (s.counter) {
      var r5 = row("Progress");
      r5.appendChild(vchip("", s.counter.v + (s.counter.max != null ? "/" + s.counter.max : "")));
      into.appendChild(r5);
    }
    if (s.armor && s.armor.length) {
      var r6 = row("Armor");
      s.armor.forEach(function (a) { r6.appendChild(vchip(a.code, a.v + (a.max != null ? "/" + a.max : ""))); });
      into.appendChild(r6);
    }
  }

  /* ---------- popover and hover peek share a header and placement ---------- */
  function popHead(box, e, anchor, cls) {
    box.textContent = "";
    box.className = cls + " " + typeClass(e.type);
    box.style.setProperty("--c", getComputedStyle(anchor).getPropertyValue("--c") || "#888");
    var h = el("div", "ll-pop-h");
    var ic = icon(e.type); if (ic) h.appendChild(ic);
    h.appendChild(el("span", "ll-pop-name", e.name));
    h.appendChild(el("span", "ll-pop-type", (types[e.type] && types[e.type].label) || e.type));
    box.appendChild(h);
  }
  function place(box, anchor, gap) {
    box.hidden = false;
    var r = anchor.getBoundingClientRect(), pw = box.offsetWidth, ph = box.offsetHeight;
    var left = Math.max(8, Math.min(window.innerWidth - pw - 8, r.left));
    var top = r.bottom + gap;
    if (top + ph > window.innerHeight - 8 && r.top - ph - gap > 8) top = r.top - ph - gap;
    box.style.left = left + window.scrollX + "px";
    box.style.top = top + window.scrollY + "px";
  }
  function mentions(e) { return e.n + " mention" + (e.n === 1 ? "" : "s"); }

  var pop = el("div", "ll-pop"); pop.hidden = true; pop.setAttribute("role", "dialog");
  doc.body.appendChild(pop);
  var popAnchor = null;
  function closePop() { pop.hidden = true; popAnchor = null; }
  function openPop(anchor) {
    hideTip();
    var key = anchor.getAttribute("data-key"), e = byKey[key];
    if (!e) return;
    popAnchor = anchor;
    popHead(pop, e, anchor, "ll-pop");

    var id = anchor.getAttribute("data-snap");
    var s = id ? snapById(id) : null;
    var cur = e.state;
    var body = el("div", "ll-pop-body");
    var differs = s && cur && JSON.stringify(cur) !== JSON.stringify(s);
    // The latest state comes first: that is what the reader usually wants.
    if (cur) {
      var t1 = el("div", "ll-pop-row"); t1.appendChild(el("em", null, differs || !s ? "Now" : "Now (unchanged)"));
      t1.lastChild.style.fontWeight = "800";
      body.appendChild(t1);
      renderSnap(cur, body);
    }
    if (differs) {
      var t2 = el("div", "ll-pop-row"); t2.appendChild(el("em", null, "At this point in the story"));
      t2.style.marginTop = ".6rem"; t2.style.opacity = ".75";
      body.appendChild(t2);
      var wrap = el("div"); wrap.style.opacity = ".75";
      renderSnap(s, wrap);
      body.appendChild(wrap);
    }
    pop.appendChild(body);

    var foot = el("div", "ll-pop-foot");
    foot.appendChild(el("span", null, mentions(e) + (e.first ? " · first in " + e.first : "")));
    foot.appendChild(el("span", "sp"));
    if (codexEl) {
      var tlb = el("button", null, "Timeline"); tlb.type = "button";
      tlb.addEventListener("click", function () { closePop(); openDetail(key); });
      foot.appendChild(tlb);
    }
    var hb = el("button", null, "Highlight"); hb.type = "button";
    hb.addEventListener("click", function () { highlight(key); closePop(); });
    foot.appendChild(hb);
    pop.appendChild(foot);
    place(pop, anchor, 8);
  }
  /* ---------- hover peek: summary of any tracked element (actors and speakers are chips too) ---------- */
  var PEEK = ".ll-tag[data-key], .ll-item[data-key], .ll-room[data-key], .ll-rs[data-key], .ll-map-room[data-key]";
  // Drawn rooms carry an SVG <title> for readers without scripts; here the peek replaces it.
  doc.querySelectorAll(".ll-map-room[data-key] > title").forEach(function (t) { t.remove(); });
  function peekTarget(n) {
    var t = n.closest && n.closest(PEEK);
    return t ? { node: t, key: t.getAttribute("data-key"), snap: t.getAttribute("data-snap") } : null;
  }
  function textSummary(e) {
    var st = e.state || {}, bits = [];
    (st.plain || []).forEach(function (x) { bits.push(x); });
    (st.cats || []).forEach(function (c) { bits.push((c.name ? c.name + " " : "") + (c.items || []).join(", ")); });
    (st.stats || []).forEach(function (x) { bits.push(x.die ? x.label + " " + x.die : x.label + " " + (x.v == null ? "" : x.v) + (x.max != null ? "/" + x.max : "")); });
    if (st.count != null) bits.push("\u00d7" + st.count);
    if (st.counter) bits.push(st.counter.v + (st.counter.max != null ? "/" + st.counter.max : ""));
    return e.name + (bits.length ? " \u2014 " + bits.join("; ") : "");
  }
  doc.querySelectorAll(PEEK).forEach(function (n) {
    var tg = peekTarget(n);
    if (tg && byKey[tg.key]) n.setAttribute("title", textSummary(byKey[tg.key]));
  });
  var tip = el("div", "ll-pop ll-tip"); tip.hidden = true; tip.style.pointerEvents = "none";
  doc.body.appendChild(tip);
  var tipTimer = null;
  function hideTip() { clearTimeout(tipTimer); tip.hidden = true; }
  function showTip(tg) {
    var e = byKey[tg.key];
    if (!e) return;
    popHead(tip, e, tg.node, "ll-pop ll-tip");
    var body = el("div", "ll-pop-body");
    var s = tg.snap ? snapById(tg.snap) : null, cur = e.state;
    var differs = s && cur && JSON.stringify(cur) !== JSON.stringify(s);
    if (differs) {
      var a = el("div", "ll-pop-row"); a.appendChild(el("em", null, "Here")); body.appendChild(a);
      renderSnap(s, body);
      var b = el("div", "ll-pop-row"); b.appendChild(el("em", null, "Now")); b.style.marginTop = ".5rem"; b.lastChild.style.fontWeight = "800"; body.appendChild(b);
    }
    renderSnap(cur || s, body);
    tip.appendChild(body);
    tip.appendChild(el("div", "ll-pop-foot", mentions(e) + " · click for details"));
    place(tip, tg.node, 6);
  }
  // Pointer tracking via mousemove: more uniform across browsers than over/out pairs.
  var lastNode = null;
  doc.addEventListener("mousemove", function (ev) {
    if (!pop.hidden) return;
    var tg = peekTarget(ev.target);
    var node = tg ? tg.node : null;
    if (node === lastNode) return;
    lastNode = node;
    clearTimeout(tipTimer);
    if (!tg) { tip.hidden = true; return; }
    tipTimer = setTimeout(function () { if (lastNode === tg.node) showTip(tg); }, 120);
  }, { passive: true });
  doc.addEventListener("mouseleave", function () { lastNode = null; hideTip(); });
  // keyboard users: show on focus
  doc.addEventListener("focusin", function (ev) {
    var tg = peekTarget(ev.target);
    if (tg) { lastNode = tg.node; showTip(tg); }
  });
  doc.addEventListener("focusout", function () { lastNode = null; hideTip(); });
  doc.addEventListener("scroll", hideTip, true);

  doc.addEventListener("click", function (ev) {
    var t = ev.target.closest && ev.target.closest(PEEK);
    if (t) {
      if (t === popAnchor && !pop.hidden) closePop(); else openPop(t);
      ev.stopPropagation();
      return;
    }
    if (!ev.target.closest(".ll-pop")) closePop();
  });
  doc.addEventListener("keydown", function (ev) {
    if (ev.key === "Escape") {
      if (!pop.hidden) closePop();
      else if (statsEl && statsEl.classList.contains("open")) { if (stView) { stView = null; buildStats(); } else closeStats(); }
      else if (detailKey) { detailKey = null; buildCodex(); } else closeCodex();
    }
    if ((ev.key === "Enter" || ev.key === " ") && ev.target.matches && ev.target.matches(".ll-tag, .ll-item, .ll-room, .ll-map-room[data-key]")) {
      // SVG elements have no click(): dispatch one
      ev.preventDefault(); ev.target.dispatchEvent(new MouseEvent("click", { bubbles: true }));
    }
    if (ev.key === "/" && !/^(INPUT|TEXTAREA)$/.test((ev.target.tagName || "")) && codexEl) {
      ev.preventDefault(); openCodex(); search.focus();
    }
  });

  /* ---------- highlighting ---------- */
  var hlKey = null, hlList = [], hlPos = -1;
  function clearHl() {
    doc.querySelectorAll(".ll-hl").forEach(function (n) { n.classList.remove("ll-hl"); });
    doc.body.classList.remove("ll-dimming");
    hlKey = null; hlList = []; hlPos = -1;
    if (nav) nav.hidden = true;
  }
  function visible(n) { return n.offsetParent !== null; }
  function highlight(key) {
    if (hlKey === key) { clearHl(); return; }
    clearHl();
    hlKey = key;
    var sel = 'main [data-key="' + (window.CSS && CSS.escape ? CSS.escape(key) : key) + '"]';
    hlList = Array.prototype.filter.call(doc.querySelectorAll(sel), function (n) { return !n.closest(".ll-codex"); });
    hlList.forEach(function (n) { n.classList.add("ll-hl"); });
    doc.body.classList.add("ll-dimming");
    hlPos = -1;
    if (nav) { navLabel.textContent = (byKey[key] ? byKey[key].name : key) + " — " + hlList.length; nav.hidden = false; }
    step(1);
  }
  function step(d) {
    var n = hlList.length, i = hlPos;
    for (var k = 0; k < n; k++) {
      i = i < 0 ? (d > 0 ? 0 : n - 1) : (i + d + n) % n;
      reveal(hlList[i]);
      if (!visible(hlList[i])) continue;     // hidden by a reader toggle
      hlPos = i;
      hlList[i].scrollIntoView({ block: "center", behavior: "smooth" });
      return;
    }
  }

  /* ---------- foldable sessions and scenes (option split-sessions) ---------- */
  var folds = [], foldAllBtn = null;
  function setFold(sec, folded) {
    sec.classList.toggle("ll-folded", folded);
    sec.querySelector(".ll-fold").setAttribute("aria-expanded", folded ? "false" : "true");
    if (foldAllBtn) foldAllBtn.textContent = anyFolded() ? "Unfold all" : "Fold all";
  }
  function anyFolded() { return folds.some(function (s) { return s.classList.contains("ll-folded"); }); }
  // open every folded section around a node, so it can be scrolled to
  function reveal(n) {
    folds.forEach(function (s) { if (s.classList.contains("ll-folded") && s.contains(n)) setFold(s, false); });
  }
  if (opt.split && !doc.querySelector(".reveal")) (function () {
    var sessions = Array.prototype.slice.call(doc.querySelectorAll("section.ll-session, section.ll-interlude"));
    var scenes = opt.split === "scenes" ? Array.prototype.slice.call(doc.querySelectorAll("section.ll-scene")) : [];
    sessions.concat(scenes).forEach(function (sec) {
      var h = sec.firstElementChild;
      if (!h || !/^H[1-6]$/.test(h.tagName)) return;
      var b = el("button", "ll-fold"); b.type = "button";
      b.setAttribute("aria-label", "Show or hide: " + h.textContent.trim());
      h.insertBefore(b, h.firstChild);
      h.classList.add("ll-foldable");
      h.addEventListener("click", function (ev) {
        if (ev.target.closest("a, .ll-tag")) return;
        setFold(sec, !sec.classList.contains("ll-folded"));
      });
      folds.push(sec);
    });
    if (!folds.length) return;

    // start on the latest session (and its latest scene); whatever follows it stays open too
    // (any "##" heading counts as a session: skip an index or appendix, which holds no play)
    var all = sessions.filter(function (s) { return s.classList.contains("ll-session"); });
    var last = all.filter(function (s) { return s.querySelector(".ll-beat, .ll-scene, .ll-sceneline, .ll-sessionmeta"); }).pop() || all.pop();
    var lastScene = scenes.filter(function (s) { return last && last.contains(s); }).pop();
    folds.forEach(function (s) {
      var keep = scenes.indexOf(s) >= 0 ? s === lastScene : !last || sessions.indexOf(s) >= sessions.indexOf(last);
      setFold(s, !keep);
    });

    // Quarto's table of contents marks the last section whose offsetTop is above the viewport; a hidden
    // section reports 0 and would always win, so report it as out of reach instead
    var top = Object.getOwnPropertyDescriptor(HTMLElement.prototype, "offsetTop");
    if (top && top.get) doc.querySelectorAll("main section").forEach(function (s) {
      Object.defineProperty(s, "offsetTop", { configurable: true, get: function () { return s.getClientRects().length ? top.get.call(s) : Infinity; } });
    });

    // links into a folded section (table of contents, cross-references, the page's own #address) open it
    function target(hash) {
      var id = (hash || "").slice(1);
      if (!id) return null;
      try { id = decodeURIComponent(id); } catch (e) {}
      return doc.getElementById(id);
    }
    doc.addEventListener("click", function (ev) {
      var a = ev.target.closest && ev.target.closest("a[href*='#']");
      if (a && a.pathname === location.pathname && a.host === location.host) reveal(target(a.hash));
    }, true);
    function goToHash() {
      var t = target(location.hash);
      if (t) { reveal(t); t.scrollIntoView(); }
    }
    window.addEventListener("hashchange", goToHash);
    goToHash();
  })();

  /* ---------- map: one level at a time when a dungeon has several ---------- */
  doc.querySelectorAll("figure.ll-mapfig").forEach(function (fig) {
    var maps = Array.prototype.slice.call(fig.querySelectorAll("svg.ll-map"));
    if (maps.length < 2) return;
    var bar = el("div", "ll-map-levels"); bar.setAttribute("role", "group"); bar.setAttribute("aria-label", "Map levels");
    function show(i) {
      maps.forEach(function (m, j) { m.style.display = i < 0 || i === j ? "" : "none"; });
      Array.prototype.forEach.call(bar.children, function (b, j) { b.setAttribute("aria-pressed", String(j === i + 1)); });
    }
    [null].concat(maps).forEach(function (m, j) {
      var name = m ? (m.getAttribute("aria-label") || "").replace(/^Map of level\s*/, "") : "";
      var b = el("button", null, m ? "Level " + (name || j) : "All levels"); b.type = "button";
      b.addEventListener("click", function () { show(j - 1); });
      bar.appendChild(b);
    });
    fig.insertBefore(bar, fig.firstChild);
    show(-1);
  });

  /* ---------- toolbar ---------- */
  var tb = el("div", "ll-toolbar"); tb.setAttribute("role", "toolbar"); tb.setAttribute("aria-label", "Lonelog reader options");
  var toggles = [["mech", "Mechanics", "ll-hide-mech"], ["tags", "Tags", "ll-hide-tags"], ["notes", "Notes", "ll-hide-notes"]];
  var present = {
    mech: !!doc.querySelector(".ll-roll, .ll-tbl, .ll-roster"),
    tags: !!doc.querySelector(".ll-tag"),
    notes: !!doc.querySelector(".ll-note"),
  };
  toggles.forEach(function (o) {
    if (!present[o[0]]) return;
    var b = el("button", null, o[1]); b.type = "button";
    var on = store(o[0]) !== "0";
    function apply() {
      doc.body.classList.toggle(o[2], !on);
      b.setAttribute("aria-pressed", on ? "true" : "false");
    }
    apply();
    b.addEventListener("click", function () { on = !on; store(o[0], on ? "1" : "0"); apply(); });
    tb.appendChild(b);
  });
  if (folds.length) {
    foldAllBtn = el("button", null, anyFolded() ? "Unfold all" : "Fold all"); foldAllBtn.type = "button";
    foldAllBtn.title = "Open or close every session";
    foldAllBtn.addEventListener("click", function () {
      var folded = !anyFolded();
      // the section being read, to stay there once the page changes height
      var here = folds.filter(function (s) { var r = s.getBoundingClientRect(); return r.height && r.top < window.innerHeight / 2 && r.bottom > 0; })[0];
      folds.forEach(function (s) { setFold(s, folded); });
      if (here) here.scrollIntoView();
    });
    tb.appendChild(foldAllBtn);
  }
  if (opt.picker !== false) {
    var sel = el("select"); sel.setAttribute("aria-label", "Theme"); sel.title = "Theme";
    THEMES.forEach(function (t) { var o = el("option", null, t[1]); o.value = t[0]; sel.appendChild(o); });
    sel.value = currentTheme();
    sel.addEventListener("change", function () {
      if (sel.value === "none") doc.documentElement.removeAttribute("data-ll-theme");
      else doc.documentElement.setAttribute("data-ll-theme", sel.value);
      store("theme", sel.value);
    });
    tb.appendChild(sel);
  }
  var codexBtn = null;
  if (opt.codex !== false && elems.length && doc.querySelector(".ll-tag")) {
    codexBtn = el("button", null, "Codex"); codexBtn.type = "button";
    codexBtn.addEventListener("click", function () { codexEl.classList.contains("open") ? closeCodex() : openCodex(); });
    tb.appendChild(codexBtn);
  }
  var statsBtn = null;
  if (opt.stats !== false && (data.rolls || []).length) {
    statsBtn = el("button", null, "Stats"); statsBtn.type = "button";
    statsBtn.addEventListener("click", function () { statsEl && statsEl.classList.contains("open") ? closeStats() : openStats(); });
    tb.appendChild(statsBtn);
  }
  var nav = el("span", "ll-hlnav"); nav.hidden = true;
  nav.style.cssText = "display:inline-flex;gap:.25rem;align-items:center;font:600 .74rem system-ui;padding:0 .3rem";
  var navLabel = el("span", null, "");
  var prev = el("button", null, "↑"), next = el("button", null, "↓"), off = el("button", null, "✕");
  [prev, next, off].forEach(function (b) { b.type = "button"; });
  prev.addEventListener("click", function () { step(-1); });
  next.addEventListener("click", function () { step(1); });
  off.addEventListener("click", clearHl);
  nav.appendChild(navLabel); nav.appendChild(prev); nav.appendChild(next); nav.appendChild(off);
  tb.appendChild(nav);
  if (opt.toolbar !== false && (tb.children.length > 1 || codexBtn || statsBtn)) doc.body.appendChild(tb);

  /* ---------- codex drawer ---------- */
  var codexEl = null, search = null, listEl = null;
  var fTypes = {}, fSession = "", fStatus = "", detailKey = null;
  function txt(n) { return (n.textContent || "").replace(/\s+/g, " ").trim(); }
  // readable text of a log block: pieces of separate elements get a space, row symbols and SVG are skipped
  function readText(n) {
    var out = [], w = doc.createTreeWalker(n, NodeFilter.SHOW_TEXT, {
      acceptNode: function (t) { return t.parentElement && t.parentElement.closest(".ll-sym, svg, .ll-ic") ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT; }
    });
    while (w.nextNode()) out.push(w.currentNode.nodeValue);
    return out.join(" ").replace(/\s+/g, " ").replace(/\s+([,.;:!?)\]])/g, "$1").replace(/([(\[])\s+/g, "$1").trim();
  }
  function esc(s) { return String(s).replace(/[&<>"]/g, function (c) { return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]; }); }
  function markHtml(text, q) {
    if (!q) return esc(text);
    var lo = text.toLowerCase(), out = "", i = 0, j;
    while ((j = lo.indexOf(q, i)) >= 0) { out += esc(text.slice(i, j)) + "<mark>" + esc(text.slice(j, j + q.length)) + "</mark>"; i = j + q.length; }
    return out + esc(text.slice(i));
  }
  function typeLabel(t) { return (types[t] && types[t].label) || t; }
  function typePlural(t) { return (types[t] && types[t].plural) || t; }
  function typeOrder(t) { return (types[t] || {}).order || 99; }
  function flashTo(n) {
    if (!n) return;
    closeCodex(); closeStats();
    reveal(n);
    n.scrollIntoView({ block: "center", behavior: "smooth" });
    n.classList.remove("ll-flash"); void n.offsetWidth; n.classList.add("ll-flash");
    setTimeout(function () { n.classList.remove("ll-flash"); }, 1700);
  }
  function mentionNode(key, snap) {
    var k = window.CSS && CSS.escape ? CSS.escape(key) : key;
    return doc.querySelector('main [data-key="' + k + '"][data-snap="' + snap + '"]') ||
           doc.querySelector('[data-key="' + k + '"][data-snap="' + snap + '"]');
  }

  /* full-text index of the log: every row, dialogue line, note and paragraph, with the heading above it */
  var BLOCKS = ".ll-row, .ll-line, .ll-note, .ll-tagrow, .ll-room, .ll-item, p, li, td";
  var textIndex = null;
  function buildTextIndex() {
    textIndex = [];
    var root = doc.querySelector("main") || doc.body;
    var h2 = "", h3 = "";
    root.querySelectorAll("h2, h3, " + BLOCKS).forEach(function (n) {
      if (n.closest("#TOC, nav, .ll-codex, .ll-pop, .ll-toolbar, .ll-index, .ll-cover, figcaption")) return;
      if (n.tagName === "H2") { h2 = txt(n); h3 = ""; return; }
      if (n.tagName === "H3") { h3 = txt(n); return; }
      var outer = n.parentElement && n.parentElement.closest(BLOCKS);
      if (outer && root.contains(outer)) return;     // counted with its container
      var t = readText(n);
      if (t) textIndex.push({ node: n, text: t, lo: t.toLowerCase(), where: h3 ? (h2 ? h2 + " › " + h3 : h3) : h2 });
    });
  }

  if (elems.length) {
    codexEl = el("aside", "ll-codex"); codexEl.setAttribute("aria-label", "Codex");
    var ch = el("div", "ll-codex-h");
    ch.appendChild(el("h2", null, "Codex"));
    search = el("input"); search.type = "search"; search.placeholder = "Search the log (press /)";
    ch.appendChild(search);
    var x = el("button", null, "✕"); x.type = "button"; x.title = "Close"; x.addEventListener("click", closeCodex);
    ch.appendChild(x);
    codexEl.appendChild(ch);

    // filters: type chips, session, status
    var fl = el("div", "ll-cx-filters"), tl = el("div", "ll-cx-types");
    var typeCount = {}; elems.forEach(function (e) { typeCount[e.type] = (typeCount[e.type] || 0) + 1; });
    Object.keys(typeCount).sort(function (a, b) { return typeOrder(a) - typeOrder(b); }).forEach(function (t) {
      var b = el("button", typeClass(t)); b.type = "button"; b.setAttribute("aria-pressed", "false");
      var ic = icon(t); if (ic) b.appendChild(ic);
      b.appendChild(doc.createTextNode(typePlural(t) + " " + typeCount[t]));
      b.addEventListener("click", function () {
        if (fTypes[t]) delete fTypes[t]; else fTypes[t] = 1;
        b.setAttribute("aria-pressed", fTypes[t] ? "true" : "false");
        detailKey = null; buildCodex();
      });
      tl.appendChild(b);
    });
    fl.appendChild(tl);
    var sels = el("div", "ll-cx-sel");
    var sesSel = el("select"); sesSel.setAttribute("aria-label", "Session");
    sesSel.appendChild(el("option", null, "All sessions")).value = "";
    (data.sessions || []).forEach(function (sn) { sesSel.appendChild(el("option", null, sn)).value = sn; });
    var stSel = el("select"); stSel.setAttribute("aria-label", "Status");
    stSel.appendChild(el("option", null, "Any status")).value = "";
    var stSeen = {};
    elems.forEach(function (e) { if (e.st && !stSeen[e.st]) { stSeen[e.st] = e.status; } });
    Object.keys(stSeen).sort().forEach(function (k) { stSel.appendChild(el("option", null, stSeen[k])).value = k; });
    sesSel.addEventListener("change", function () { fSession = sesSel.value; buildCodex(); });
    stSel.addEventListener("change", function () { fStatus = stSel.value; detailKey = null; buildCodex(); });
    if ((data.sessions || []).length > 1) sels.appendChild(sesSel);
    if (Object.keys(stSeen).length > 1) sels.appendChild(stSel);
    if (sels.children.length) fl.appendChild(sels);
    codexEl.appendChild(fl);

    listEl = el("div", "ll-codex-b");
    codexEl.appendChild(listEl);
    doc.body.appendChild(codexEl);
    buildCodex();
    search.addEventListener("input", function () { detailKey = null; buildCodex(); });
  }

  function query() { return search ? search.value.trim().toLowerCase() : ""; }
  function passes(e, q) {
    if (Object.keys(fTypes).length && !fTypes[e.type]) return false;
    if (fSession && (e.ses || []).indexOf(fSession) < 0) return false;
    if (fStatus && e.st !== fStatus) return false;
    if (q) {
      var hay = (e.name + " " + e.type + " " + typeLabel(e.type) + " " + (e.status || "") + " " + JSON.stringify(e.state || {})).toLowerCase();
      if (hay.indexOf(q) < 0) return false;
    }
    return true;
  }
  function buildCodex() {
    if (!listEl) return;
    listEl.textContent = "";
    listEl.scrollTop = 0;
    if (detailKey && byKey[detailKey]) return buildDetail(byKey[detailKey]);
    var q = query();
    var groups = {}, order = [];
    elems.forEach(function (e) {
      if (!passes(e, q)) return;
      if (!groups[e.type]) { groups[e.type] = []; order.push(e.type); }
      groups[e.type].push(e);
    });
    order.sort(function (a, b) { return typeOrder(a) - typeOrder(b); });
    if (q) listEl.appendChild(el("h3", null, "Elements"));
    if (!order.length) listEl.appendChild(el("p", "ll-cx-empty", "No element matches."));
    order.forEach(function (t) {
      var h = el("h3", null, typePlural(t));
      var ic = icon(t); if (ic) h.insertBefore(ic, h.firstChild);
      listEl.appendChild(h);
      groups[t].forEach(function (e) {
        var b = el("button", "ll-cx " + typeClass(t)); b.type = "button";
        var n = el("span", "ll-cx-n"); n.appendChild(el("span", null, e.name));
        if (e.status) n.appendChild(el("span", "ll-cx-badge ll-status st-" + e.st, e.status));
        n.appendChild(el("span", "cnt", "×" + e.n));
        b.appendChild(n);
        var sum = el("div", "ll-cx-s"); renderSnapInline(e.state, sum, e.status); b.appendChild(sum);
        if (e.first) b.appendChild(el("div", "ll-cx-w", "First: " + e.first));
        b.addEventListener("click", function () { openDetail(e.key); });
        listEl.appendChild(b);
      });
    });
    if (q.length >= 2) buildLogResults(q);
  }
  function buildLogResults(q) {
    if (!textIndex) buildTextIndex();
    var hits = textIndex.filter(function (r) { return r.lo.indexOf(q) >= 0; });
    var h = el("h3", null, "In the log · " + hits.length);
    listEl.appendChild(h);
    if (!hits.length) { listEl.appendChild(el("p", "ll-cx-empty", "No passage mentions it.")); return; }
    hits.slice(0, 80).forEach(function (r) {
      var b = el("button", "ll-sr"); b.type = "button";
      b.appendChild(el("span", "w", r.where || "—"));
      var i = r.lo.indexOf(q), a = Math.max(0, i - 60), z = Math.min(r.text.length, i + q.length + 90);
      var sn = el("span"); sn.innerHTML = (a > 0 ? "… " : "") + markHtml(r.text.slice(a, z), q) + (z < r.text.length ? " …" : "");
      b.appendChild(sn);
      b.addEventListener("click", function () { flashTo(r.node); });
      listEl.appendChild(b);
    });
    if (hits.length > 80) listEl.appendChild(el("p", "ll-cx-empty", (hits.length - 80) + " more: refine the search."));
  }

  /* entity detail: state now, how numbers moved, and every mention in order */
  function series(e) {
    var out = {}, order = [];
    function push(label, v) {
      if (typeof v !== "number" || !isFinite(v)) return;
      if (!out[label]) { out[label] = []; order.push(label); }
      var arr = out[label];
      if (!arr.length || arr[arr.length - 1] !== v) arr.push(v);
    }
    (e.m || []).forEach(function (mn) {
      var s = snapById(mn[0]); if (!s) return;
      (s.stats || []).forEach(function (st) { if (!st.die && !st.rel) push(st.label, st.v); });
      if (s.count != null) push("Count", s.count);
      if (s.counter) push("Progress", s.counter.v);
    });
    return order.filter(function (l) { return out[l].length >= 2; }).map(function (l) { return [l, out[l]]; });
  }
  function sparkline(vals) {
    var NS = "http://www.w3.org/2000/svg";
    var svg = doc.createElementNS(NS, "svg");
    svg.setAttribute("viewBox", "0 0 100 26"); svg.setAttribute("preserveAspectRatio", "none");
    var lo = Math.min.apply(null, vals), hi = Math.max.apply(null, vals), span = hi - lo || 1;
    var pts = vals.map(function (v, i) {
      return (vals.length === 1 ? 50 : (i / (vals.length - 1)) * 100).toFixed(1) + "," + (23 - ((v - lo) / span) * 20).toFixed(1);
    });
    var pl = doc.createElementNS(NS, "polyline"); pl.setAttribute("points", pts.join(" "));
    svg.appendChild(pl);
    return svg;
  }
  function buildDetail(e) {
    var d = el("div", "ll-cx-detail " + typeClass(e.type));
    var back = el("button", null, "← All elements"); back.type = "button";
    back.addEventListener("click", function () { detailKey = null; buildCodex(); });
    d.appendChild(back);
    var h = el("div", "ll-cx-dh"); var ic = icon(e.type); if (ic) h.appendChild(ic);
    h.appendChild(el("span", null, e.name));
    if (e.status) h.appendChild(el("span", "ll-cx-badge ll-status st-" + e.st, e.status));
    d.appendChild(h);
    d.appendChild(el("div", "ll-cx-dt", typeLabel(e.type) + " · " + mentions(e) + (e.first ? " · first in " + e.first : "")));
    var act = el("div", "ll-cx-actions");
    var hb = el("button", null, "Highlight in the log"); hb.type = "button";
    hb.addEventListener("click", function () { closeCodex(); highlight(e.key); });
    act.appendChild(hb);
    d.appendChild(act);
    if (e.state) { var now = el("div", "ll-pop-body"); renderSnap(e.state, now); d.appendChild(now); }

    var sr = series(e);
    if (sr.length) {
      var sh = el("h3", null, "Over time"); d.appendChild(sh);
      sr.forEach(function (p) {
        var r = el("div", "ll-spark");
        r.appendChild(el("em", null, p[0]));
        r.appendChild(sparkline(p[1]));
        var v = p[1];
        r.appendChild(el("b", null, v.length <= 5 ? v.join(" → ") : v[0] + " → … → " + v.slice(-3).join(" → ")));
        r.title = v.join(" → ");
        d.appendChild(r);
      });
    }

    var list = (e.m || []).filter(function (mn) { return !fSession || mn[4] === fSession; });
    d.appendChild(el("h3", null, "Timeline" + (fSession ? " · " + fSession : "") + " · " + list.length));
    var ul = el("ul", "ll-tl"), lastSes = null;
    list.forEach(function (mn) {
      if (mn[4] && mn[4] !== lastSes && !fSession) { lastSes = mn[4]; ul.appendChild(el("li", "ses", mn[4])); }
      var li = el("li", mn[3] ? "ref" : null);
      var b = el("button"); b.type = "button";
      b.appendChild(el("span", "w", mn[1] || ""));
      b.appendChild(el("span", mn[2] ? "ch" : null, mn[2] || (mn[3] ? "mentioned" : "appears")));
      b.addEventListener("click", function () { flashTo(mentionNode(e.key, mn[0])); });
      li.appendChild(b); ul.appendChild(li);
    });
    d.appendChild(ul);
    listEl.appendChild(d);
  }
  function openDetail(key) { detailKey = key; openCodex(); buildCodex(); }
  function renderSnapInline(s, into, status) {
    if (!s) return;
    var dup = String(status || "").toLowerCase();   // the badge already says it
    (s.plain || []).forEach(function (p) { if (p.toLowerCase() !== dup) into.appendChild(el("span", "ll-v", p)); });
    (s.cats || []).forEach(function (c) {
      (c.items || []).forEach(function (p) {
        if (String(c.name).toLowerCase() === "status" && p.toLowerCase() === dup) return;
        into.appendChild(el("span", "ll-v", (c.name ? c.name + ": " : "") + p));
      });
    });
    (s.stats || []).forEach(function (st) {
      into.appendChild(el("span", "ll-v", st.die ? st.label + " " + st.die : st.label + " " + (st.v == null ? "" : st.v) + (st.max != null ? "/" + st.max : "")));
    });
    if (s.count != null) into.appendChild(el("span", "ll-v", "×" + s.count));
    if (s.counter) into.appendChild(el("span", "ll-v", s.counter.v + (s.counter.max != null ? "/" + s.counter.max : "")));
  }
  function openCodex() { if (codexEl) { closeStats(); codexEl.classList.add("open"); } }
  function closeCodex() { if (codexEl) codexEl.classList.remove("open"); }

  /* ---------- stats drawer: dice, tables and oracle answers ----------
     Records come from the filter (data.rolls); expected distributions are computed here from the
     notation: sums, keep/drop, best/worst of several dice for advantage, success pools, Fate. */
  var rolls = data.rolls || [];
  var statsEl = null, stBody = null, stView = null, stF = {};
  var TONES = ["great", "good", "mixed", "bad", "worse"];
  function openStats() { if (statsEl) { closeCodex(); statsEl.classList.add("open"); } }
  function closeStats() { if (statsEl) statsEl.classList.remove("open"); }

  // distributions: { lo: lowest value, p: [probabilities] }
  var distCache = {};
  function uni(s, lo) { var p = []; for (var i = 0; i < s; i++) p.push(1 / s); return { lo: lo == null ? 1 : lo, p: p }; }
  function conv(a, b) {
    var p = []; for (var i = 0; i < a.p.length + b.p.length - 1; i++) p.push(0);
    for (i = 0; i < a.p.length; i++) for (var j = 0; j < b.p.length; j++) p[i + j] += a.p[i] * b.p[j];
    return { lo: a.lo + b.lo, p: p };
  }
  function shift(d, m) { return d ? { lo: d.lo + (m || 0), p: d.p } : null; }
  function repeat(base, n) { if (n < 1 || n > 40) return null; var d = base; for (var i = 1; i < n; i++) d = conv(d, base); return d; }
  function bestOf(m, s, high) {
    var p = [];
    for (var x = 1; x <= s; x++) p.push(high ? Math.pow(x / s, m) - Math.pow((x - 1) / s, m) : Math.pow((s - x + 1) / s, m) - Math.pow((s - x) / s, m));
    return { lo: 1, p: p };
  }
  function keepDist(n, s, mode, k) {
    if (Math.pow(s, n) > 300000) return null;
    var keepN = mode === "kh" || mode === "kl" ? k : n - k, high = mode === "kh" || mode === "dl";
    if (keepN < 1 || keepN > n) return null;
    var counts = {}, dice = [], total = Math.pow(s, n), i;
    for (i = 0; i < n; i++) dice.push(1);
    for (var c = 0; c < total; c++) {
      var srt = dice.slice().sort(function (a, b) { return high ? b - a : a - b; }), sum = 0;
      for (i = 0; i < keepN; i++) sum += srt[i];
      counts[sum] = (counts[sum] || 0) + 1;
      for (i = 0; i < n; i++) { if (dice[i] < s) { dice[i]++; break; } dice[i] = 1; }
    }
    var lo = keepN, p = [];
    for (var v = lo; v <= keepN * s; v++) p.push((counts[v] || 0) / total);
    return { lo: lo, p: p };
  }
  function hits(d) {
    var good = 0;
    for (var f = 1; f <= d.s; f++) if ((d.cmp === ">=" && f >= d.t) || (d.cmp === ">" && f > d.t) || (d.cmp === "<=" && f <= d.t) || (d.cmp === "<" && f < d.t)) good++;
    return good / d.s;
  }
  function edgeMult(r) { return r.edge ? (parseInt(r.edge.slice(3), 10) || 1) + 1 : 1; }
  function distFor(r) {
    var d = r.d; if (!d || d.v == null) return null;
    var key = [d.m, d.n, d.s, d.mode, d.kk, d.mod, d.cmp, d.t, d.m === "sum" && d.n === 1 ? r.edge : ""].join("|");
    if (key in distCache) return distCache[key];
    var out = null;
    if (d.m === "sum" && d.s) out = d.n === 1 && r.edge ? shift(bestOf(edgeMult(r), d.s, r.edge.indexOf("adv") === 0), d.mod) : shift(repeat(uni(d.s), d.n), d.mod);
    else if (d.m === "keep" && d.s) out = shift(keepDist(d.n, d.s, d.mode, d.kk || 1), d.mod);
    else if (d.m === "fate") out = shift(repeat(uni(3, -1), d.n), d.mod);
    else if (d.m === "pool" && d.s) {
      var q = hits(d), b = { lo: 0, p: [1 - q, q] };
      out = repeat(b, d.n);
    }
    distCache[key] = out;
    return out;
  }
  function mean(d) { var m = 0; d.p.forEach(function (x, i) { m += (d.lo + i) * x; }); return m; }
  function prob(d, lo, hi) { var t = 0; d.p.forEach(function (x, i) { var v = d.lo + i; if (v >= lo && v <= hi) t += x; }); return t; }
  // where a result falls in its expected spread: 0 lowest, .5 average, 1 highest
  function luck(r) { var d = distFor(r); return d ? prob(d, -1e9, r.d.v - 1) + prob(d, r.d.v, r.d.v) / 2 : null; }

  // filters
  var F_DEFS = [
    ["ses", "All sessions", function (r) { return r.ses ? [r.ses] : []; }],
    ["die", "Any die", function (r) { return r.d ? [r.d.m === "fate" ? "dF" : r.d.s ? "d" + r.d.s : null].filter(Boolean) : []; }],
    ["who", "Anyone", function (r) { return r.who || []; }],
    ["edge", "Any advantage", function (r) { return r.k === "q" ? [] : [r.edge ? r.edge.slice(0, 3) : "normal"]; }],
    ["tone", "Any outcome", function (r) { return r.tone && r.tone !== "neutral" ? [r.tone] : []; }],
  ];
  var EDGE_LABEL = { adv: "Advantage", dis: "Disadvantage", normal: "Normal" };
  // the free-text search: every word must appear in the line as written (label or table name, or the question)
  var stQ = [];
  function searchText(r) { return ((r.k === "t" ? "tbl: " : "") + (r.raw || "") + " " + (r.q || "") + " " + (r.like || "")).toLowerCase(); }
  function passF(r, skip) {
    if (stQ.length) { var t = searchText(r); for (var w = 0; w < stQ.length; w++) if (t.indexOf(stQ[w]) < 0) return false; }
    for (var i = 0; i < F_DEFS.length; i++) {
      var f = F_DEFS[i], v = stF[f[0]];
      if (!v || f[0] === skip) continue;
      if (f[1] === "Any advantage" && r.k === "q") return false;
      if (f[2](r).indexOf(v) < 0) return false;
    }
    return true;
  }
  function filtered() { return rolls.filter(function (r) { return passF(r); }); }
  function verdict(k) { var l = k.replace(/ (and|but)$/, ", $1"); return l.charAt(0).toUpperCase() + l.slice(1); }
  function pctTxt(x) { return Math.round(x * 100) + "%"; }
  function fix1(x) { return (Math.round(x * 10) / 10).toFixed(1); }

  // small building blocks
  function card(title, sub) {
    var c = el("section", "ll-st-card"); var h = el("h3", null, title);
    if (sub) h.appendChild(el("small", null, sub));
    c.appendChild(h); stBody.appendChild(c); return c;
  }
  function showList(title, recs) { stView = { title: title, recs: recs }; buildStats(); }
  function clickable(node, title, recs) {
    if (!recs.length) return node;
    node.classList.add("ll-st-click"); node.tabIndex = 0; node.setAttribute("role", "button");
    node.title = (node.title ? node.title + " · " : "") + "show these " + recs.length;
    node.addEventListener("click", function (ev) { ev.stopPropagation(); showList(title, recs); });
    return node;
  }
  function toneBar(recs, title) {
    var bar = el("div", "ll-st-tone"), by = {};
    recs.forEach(function (r) { if (TONES.indexOf(r.tone) >= 0) (by[r.tone] = by[r.tone] || []).push(r); });
    var n = 0; TONES.forEach(function (t) { n += (by[t] || []).length; });
    TONES.forEach(function (t) {
      if (!by[t]) return;
      var seg = el("span", "ll-st-seg t-" + t, by[t].length);
      seg.style.flexGrow = by[t].length; seg.title = t + ": " + by[t].length + " (" + pctTxt(by[t].length / n) + ")";
      bar.appendChild(clickable(seg, title + " · " + t, by[t]));
    });
    return n ? bar : el("span");
  }
  // bars: [{label, n, exp, recs}]
  function bars(items, title, fixedMax) {
    var wrap = el("div", "ll-st-bars"), max = fixedMax || 0;
    if (!fixedMax) items.forEach(function (it) { max = Math.max(max, it.n, it.exp || 0); });
    items.forEach(function (it) {
      var col = el("div", "ll-st-col");
      var b = el("div", "ll-st-bar"); b.style.height = (max ? it.n / max * 100 : 0) + "%";
      col.title = it.label + ": " + it.n + (it.exp != null ? " (expected " + fix1(it.exp) + ")" : "");
      var area = el("div", "ll-st-area"); area.appendChild(b);
      if (it.exp != null) { var e = el("div", "ll-st-exp"); e.style.bottom = (max ? it.exp / max * 100 : 0) + "%"; area.appendChild(e); }
      col.appendChild(area); col.appendChild(el("span", "ll-st-x", it.label));
      wrap.appendChild(clickable(col, title + " · " + it.label, it.recs || []));
    });
    return wrap;
  }
  function hrow(label, n, exp, max, recs, title, note) {
    var row = el("div", "ll-st-hrow");
    row.appendChild(el("span", "ll-st-hl", label));
    var tr = el("span", "ll-st-ht"), b = el("span", "ll-st-hb"); b.style.width = (max ? n / max * 100 : 0) + "%"; tr.appendChild(b);
    if (exp != null) { var e = el("span", "ll-st-he"); e.style.left = (max ? Math.min(exp / max, 1) * 100 : 0) + "%"; e.title = "expected " + fix1(exp); tr.appendChild(e); }
    row.appendChild(tr);
    row.appendChild(el("span", "ll-st-hn", n + (exp != null ? " / " + fix1(exp) : "") + (note ? " " + note : "")));
    return clickable(row, title + " · " + label, recs || []);
  }
  function groupBy(recs, fn) {
    var m = {}, order = [];
    recs.forEach(function (r) { var k = fn(r); if (k == null) return; if (!m[k]) { m[k] = []; order.push(k); } m[k].push(r); });
    return { m: m, order: order };
  }

  function buildFilters(fl) {
    fl.textContent = "";
    F_DEFS.forEach(function (f) {
      var seen = {}, order = [];
      rolls.forEach(function (r) { f[2](r).forEach(function (v) { if (!(v in seen)) { seen[v] = 1; order.push(v); } }); });
      if (order.length < 2) return;
      if (f[0] === "die") order.sort(function (a, b) { return (parseInt(a.slice(1), 10) || 0) - (parseInt(b.slice(1), 10) || 0); });
      if (f[0] === "tone") order = TONES.filter(function (t) { return t in seen; });
      var sel = el("select"); sel.setAttribute("aria-label", f[1]);
      sel.appendChild(el("option", null, f[1])).value = "";
      order.forEach(function (v) {
        var lab = v;
        if (f[0] === "edge") lab = EDGE_LABEL[v] || v;
        sel.appendChild(el("option", null, lab)).value = v;
      });
      sel.value = stF[f[0]] || "";
      sel.addEventListener("change", function () { stF[f[0]] = sel.value; stView = null; buildStats(); });
      fl.appendChild(sel);
    });
  }

  function recLine(r) {
    var b = el("button", "ll-sr"); b.type = "button";
    b.appendChild(el("div", "ll-sr-w", [r.sc, r.ses].filter(Boolean).join(" · ")));
    var t = r.k === "q" ? (r.q || "?") + (r.like ? " (" + r.like + ")" : "") : (r.k === "t" ? "tbl: " : "") + (r.raw || "");
    var m = (r.expr ? " " + r.expr : "") + (r.d && r.d.f && r.d.f.length > 1 ? " [" + r.d.f.join(", ") + "]" : "") + (r.d && r.d.v != null ? " = " + r.d.v : "") + (r.target ? " vs " + r.target : "");
    b.appendChild(el("div", null, t + m + (r.out ? " → " + r.out : "")));
    var lk = luck(r);
    if (lk != null) b.appendChild(el("div", "ll-sr-w", "luck " + Math.round(lk * 100) + " (50 = average)"));
    b.addEventListener("click", function () { flashTo(doc.querySelector('[data-roll="' + r.i + '"]')); });
    return b;
  }

  function buildStats() {
    if (!stBody) return;
    stBody.textContent = ""; stBody.scrollTop = 0;
    if (stView) {
      var back = el("button", "ll-cx-back", "← Back"); back.type = "button";
      back.addEventListener("click", function () { stView = null; buildStats(); });
      stBody.appendChild(back);
      stBody.appendChild(el("h3", null, stView.title + " · " + stView.recs.length));
      stView.recs.forEach(function (r) { stBody.appendChild(recLine(r)); });
      return;
    }
    var recs = filtered();
    if (!recs.length) { stBody.appendChild(el("p", "ll-cx-empty", "No roll matches these filters.")); return; }
    var R_ = recs.filter(function (r) { return r.k === "r"; }), T_ = recs.filter(function (r) { return r.k === "t"; }), Q_ = recs.filter(function (r) { return r.k === "q"; });

    // overview
    var ov = card("Overview");
    ov.appendChild(el("p", null, [R_.length && R_.length + " rolls", T_.length && T_.length + " table rolls", Q_.length && Q_.length + " oracle questions"].filter(Boolean).join(" · ")));
    var toned = recs.filter(function (r) { return r.k !== "q" && TONES.indexOf(r.tone) >= 0; });
    if (toned.length) { ov.appendChild(el("div", "ll-st-lab", "Outcomes")); ov.appendChild(toneBar(toned, "Outcomes")); }
    var lucky = recs.filter(function (r) { return r.k !== "q" && luck(r) != null; });
    if (lucky.length) {
      var avg = 0; lucky.forEach(function (r) { avg += luck(r); }); avg /= lucky.length;
      ov.appendChild(el("div", "ll-st-lab", "Luck: results land at " + Math.round(avg * 100) + " on average (50 = what the dice should give)"));
      var bySes = groupBy(lucky, function (r) { return r.ses || "–"; });
      if (bySes.order.length > 1) {
        // bars grow up (luckier) or down (unluckier) from the 50 line; ±25 fills the half height
        var lw = el("div", "ll-st-bars ll-st-luck");
        bySes.order.forEach(function (sn) {
          var l = 0; bySes.m[sn].forEach(function (r) { l += luck(r); });
          var v = Math.round(l / bySes.m[sn].length * 100), lab = sn.replace(/^Session\s+/i, "S");
          var col = el("div", "ll-st-col"), area = el("div", "ll-st-area"), b = el("div", "ll-st-bar " + (v >= 50 ? "up" : "down"));
          b.style.height = Math.min(Math.abs(v - 50) / 25, 1) * 50 + "%";
          area.appendChild(b); area.appendChild(el("div", "ll-st-mid"));
          col.title = sn + ": luck " + v + " over " + bySes.m[sn].length + " rolls";
          col.appendChild(area); col.appendChild(el("span", "ll-st-x", lab + " · " + v));
          lw.appendChild(clickable(col, "Luck · " + sn, bySes.m[sn]));
        });
        ov.appendChild(lw);
      }
    }

    // dice faces per die size, dice rolls and table rolls apart
    function diceCards(list0, what) {
      var bySide = groupBy(list0.filter(function (r) { return r.d && r.d.s && r.d.f; }), function (r) { return r.d.s; });
      if (!bySide.order.length) return;
      stBody.appendChild(el("h3", "ll-st-sec", what));
      bySide.order.sort(function (a, b) { return a - b; }).forEach(function (s) {
        var list = bySide.m[s], faces = [], hi = 0, lo = 0, sum = 0;
        list.forEach(function (r) { r.d.f.forEach(function (f) { faces.push([f, r]); sum += f; if (f === s) hi++; if (f === 1) lo++; }); });
        function pl(n, one, many) { return n + " " + (n === 1 ? one : many); }
        var c = card("d" + s, pl(faces.length, "die", "dice") + " in " + pl(list.length, "roll", "rolls"));
        if (faces.length < 5) {
          c.appendChild(clickable(el("p", "ll-st-note", "Rolled: " + faces.map(function (fr) { return fr[0]; }).join(", ")), what + " · d" + s, list));
          return;
        }
        var nb = s > 20 ? 10 : s, w = s / nb, items = [];
        for (var i = 0; i < nb; i++) {
          var a = Math.floor(i * w) + 1, z = Math.floor((i + 1) * w), inb = faces.filter(function (fr) { return fr[0] >= a && fr[0] <= z; });
          var rs = []; inb.forEach(function (fr) { if (rs.indexOf(fr[1]) < 0) rs.push(fr[1]); });
          items.push({ label: a === z ? String(a) : a + "–" + z, n: inb.length, exp: faces.length * (z - a + 1) / s, recs: rs });
        }
        c.appendChild(bars(items, what + " · d" + s));
        c.appendChild(el("p", "ll-st-note", "Average face " + fix1(sum / faces.length) + " (expected " + fix1((s + 1) / 2) + ") · highest face " + pctTxt(hi / faces.length) +
          ", lowest " + pctTxt(lo / faces.length) + " (expected " + pctTxt(1 / s) + " each)"));
        var res = list.filter(function (r) { return distFor(r); });
        if (res.length) {
          var diff = 0; res.forEach(function (r) { diff += r.d.v - mean(distFor(r)); }); diff /= res.length;
          c.appendChild(el("p", "ll-st-note", "Results, with each roll's dice, modifiers and advantage: " + (diff >= 0 ? "+" : "−") + fix1(Math.abs(diff)) + " against expected on average"));
        }
      });
    }
    diceCards(R_, "Dice rolls");
    var fateRecs = R_.filter(function (r) { return r.d && r.d.m === "fate" && r.d.v != null; });
    if (fateRecs.length) {
      var fc = card("Fate dice", fateRecs.length + " rolls"), fi = [];
      var fd = groupBy(fateRecs, function (r) { return r.d.v - (r.d.mod || 0); });
      for (var v = -4; v <= 4; v++) fi.push({ label: (v > 0 ? "+" : "") + v, n: (fd.m[v] || []).length, exp: fateRecs.length * prob(repeat(uni(3, -1), 4), v, v), recs: fd.m[v] || [] });
      fc.appendChild(bars(fi, "Fate dice"));
    }

    // checks: rolls that end in a verdict, by who rolled, advantage and session (never by label: labels are free text)
    var checks = R_.filter(function (r) { return TONES.indexOf(r.tone) >= 0; });
    if (checks.length) {
      function ok(l) { return l.filter(function (r) { return r.tone === "great" || r.tone === "good"; }).length; }
      var cc = card("Checks", "success = great or good");
      function crow(label, list, title) {
        var row = el("div", "ll-st-check");
        row.appendChild(clickable(el("span", "ll-st-hl", label), title, list));
        row.appendChild(toneBar(list, title));
        row.appendChild(el("span", "ll-st-hn", ok(list) + "/" + list.length));
        cc.appendChild(row);
      }
      crow("All", checks, "Checks");
      var splits = [
        ["Who rolled", function (r) { return r.who && r.who.length ? r.who : null; }, null],
        ["Advantage", function (r) { return [r.edge ? r.edge.slice(0, 3) : "normal"]; }, EDGE_LABEL],
        ["Session", function (r) { return r.ses ? [r.ses] : null; }, null],
      ];
      splits.forEach(function (sp) {
        var m = {}, order = [];
        checks.forEach(function (r) { (sp[1](r) || []).forEach(function (k) { if (!m[k]) { m[k] = []; order.push(k); } m[k].push(r); }); });
        if (order.length < 2) return;
        cc.appendChild(el("div", "ll-st-lab", sp[0]));
        order.forEach(function (k) { var lab = sp[2] ? sp[2][k] || k : k; crow(lab, m[k], "Checks · " + lab); });
      });
    }

    // success pools, by pool size
    var pools = groupBy(R_.filter(function (r) { return r.d && r.d.m === "pool" && r.d.v != null; }), function (r) { return r.d.n + "d" + r.d.s + r.d.cmp + r.d.t; });
    if (pools.order.length) {
      var pc = card("Dice pools", "successes per roll");
      pools.order.forEach(function (k) {
        var list = pools.m[k], got = 0, zero = 0;
        list.forEach(function (r) { got += r.d.v; if (r.d.v === 0) zero++; });
        var expd = list[0].d.n * hits(list[0].d);
        pc.appendChild(hrow(k, Math.round(got / list.length * 10) / 10, expd, Math.max(list[0].d.n, 1), list, "Pool " + k,
          "· " + list.length + (list.length === 1 ? " roll" : " rolls") + " · no success " + pctTxt(zero / list.length)));
      });
    }

    diceCards(T_, "Table rolls");

    // oracle answers
    if (Q_.length) {
      var ORDER = ["exceptional yes", "yes and", "yes", "yes but", "no but", "no", "no and", "exceptional no"];
      var qa = groupBy(Q_, function (r) { return r.a; }), mq = 0;
      qa.order.sort(function (a, b) {
        var ia = ORDER.indexOf(a), ib = ORDER.indexOf(b);
        return (ia < 0 ? 99 : ia) - (ib < 0 ? 99 : ib) || qa.m[b].length - qa.m[a].length;
      });
      qa.order.forEach(function (k) { mq = Math.max(mq, qa.m[k].length); });
      var oc = card("Oracle answers", Q_.length + " questions");
      qa.order.forEach(function (k) {
        var lab = verdict(k);
        oc.appendChild(hrow(lab, qa.m[k].length, null, mq, qa.m[k], "Oracle · " + lab));
      });
      var bl = groupBy(Q_.filter(function (r) { return r.lk; }), function (r) { return r.lk; });
      if (bl.order.length) {
        oc.appendChild(el("div", "ll-st-lab", "By likelihood"));
        bl.order.forEach(function (k) {
          var list = bl.m[k], row = el("div", "ll-st-check");
          row.appendChild(clickable(el("span", "ll-st-hl", list[0].like), "Oracle · " + list[0].like, list));
          row.appendChild(toneBar(list, "Oracle · " + list[0].like));
          row.appendChild(el("span", "ll-st-hn", String(list.length)));
          oc.appendChild(row);
        });
      }
    }
  }

  if (opt.stats !== false && rolls.length) {
    statsEl = el("aside", "ll-codex ll-stats"); statsEl.setAttribute("aria-label", "Stats");
    var sh = el("div", "ll-codex-h"); sh.appendChild(el("h2", null, "Stats"));
    var sq = el("input"); sq.type = "search"; sq.placeholder = "Narrow by words: spear, save, tbl: room themes";
    sq.addEventListener("input", function () { stQ = sq.value.toLowerCase().split(/\s+/).filter(Boolean); stView = null; buildStats(); });
    sh.appendChild(sq);
    var sx = el("button", null, "✕"); sx.type = "button"; sx.title = "Close"; sx.addEventListener("click", closeStats);
    sh.appendChild(sx); statsEl.appendChild(sh);
    var sfl = el("div", "ll-cx-filters ll-st-filters"); buildFilters(sfl); statsEl.appendChild(sfl);
    stBody = el("div", "ll-codex-b"); statsEl.appendChild(stBody);
    doc.body.appendChild(statsEl);
    buildStats();
  }

  /* ---------- table of contents: drop highlights on sections that are no longer in view ---------- */
  (function () {
    var tocs = doc.querySelectorAll("#TOC, nav[role='doc-toc']");
    if (!tocs.length) return;
    var pending = false;
    function fix() {
      pending = false;
      doc.querySelectorAll("#TOC a.active, nav[role='doc-toc'] a.active").forEach(function (a) {
        var id = (a.getAttribute("data-scroll-target") || a.getAttribute("href") || "").replace(/^#/, "");
        var t = id && doc.getElementById(id);
        if (!t) return;
        var r = t.getBoundingClientRect();
        if (r.bottom < 40 || r.top > window.innerHeight * 0.7) a.classList.remove("active");
      });
    }
    function queue() { if (!pending) { pending = true; setTimeout(fix, 80); } }
    window.addEventListener("scroll", queue, { passive: true });
    tocs.forEach(function (toc) { new MutationObserver(queue).observe(toc, { attributes: true, subtree: true, attributeFilter: ["class"] }); });
    queue();
  })();

  /* ---------- collapsible rounds ---------- */
  doc.querySelectorAll(".ll-round-h").forEach(function (h) {
    h.style.cursor = "pointer"; h.title = "Click to collapse / expand";
    h.addEventListener("click", function (ev) {
      if (ev.target.closest(".ll-tag")) return;
      var sec = h.parentElement, hidden = sec.classList.toggle("ll-collapsed");
      Array.prototype.forEach.call(sec.children, function (c) { if (c !== h) c.style.display = hidden ? "none" : ""; });
    });
  });

})();
