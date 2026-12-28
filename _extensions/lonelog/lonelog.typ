// Lonelog for Quarto — Typst library.  Colours (llpaper, llink, llt_PC, ...) are defined
// just before this file by the filter, so themes can override them.

// Fonts: only families Typst ships with are used by default, so no "unknown font family" warnings
// on any machine.  Set `lonelog: {sans-font: Arial}` (and/or `mono-font`) to use others.
// llsans / llmono are defined by the filter just before this file.
#let lltxt(..a) = {
  let named = a.named()
  if "font" not in named and llsans != none { named.insert("font", llsans) }
  text(..named, ..a.pos())
}

// n% of colour c over the paper colour
#let llx(c, n) = color.mix((c, n * 1%), (llpaper, 100% - n * 1%))

// sizes
#let llsans-t(sz, body) = lltxt(size: sz, body)

// --- chips, badges, pills ------------------------------------------------------
// A decorated inline box.  (highlight() draws one rectangle per text run, so a compound chip
// would be chopped into pieces; a box is a single unbreakable unit.)
#let llbx(fill, stroke, radius, x, body) = box(
  fill: fill, stroke: stroke, radius: radius, inset: (x: x, y: 0pt), outset: (y: 1.5pt),
  text(top-edge: "ascender", bottom-edge: "descender", body))
#let llchip(c, body) = llbx(llx(c, 9), .35pt + llx(c, 55), 2.5pt, 2.5pt,
  lltxt(size: .8em, fill: llink, body))
#let llbox(body) = llbx(llx(llink, 3), .3pt + llx(llink, 35), 1.5pt, 2pt, body)
#let llpill(c, body) = llbx(c, none, 4pt, 4.5pt,
  lltxt(..if llpillhead { (font: llhead) } else { (:) }, size: .7em, weight: "bold", fill: llpilltext, body))
#let llctx(c, body) = llbx(llx(c, 14), none, 3pt, 3pt,
  lltxt(size: .7em, fill: color.mix((c, 80%), (llink, 20%)), body))
#let llopt(body) = llbx(llpaper, .3pt + llx(llink, 30), 3pt, 3pt,
  lltxt(size: .7em, fill: llink, body))
#let llpick(body) = llbx(llgood, none, 3pt, 3pt,
  lltxt(size: .7em, weight: "bold", fill: llpilltext, body))
#let llnotepill(c, body) = llbx(llx(c, 14), none, 2pt, 3pt,
  lltxt(size: 6pt, weight: "bold", fill: color.mix((c, 85%), (llink, 15%), ), body))
#let llcardbox(ink, bg, body) = box(
  fill: bg, stroke: .4pt + llx(llink, 55), radius: 1.5pt, inset: (x: 2pt, y: 1pt), baseline: 1pt,
  lltxt(size: .7em, weight: "bold", fill: ink, body))
#let llcardlab(box-content, label) = box(stack(dir: ttb, spacing: 1pt, box-content,
  align(center, lltxt(size: 5.5pt, weight: "bold", upper(label)))))
#let llbadge(c, body) = box(
  width: 1.1em, height: 1.1em, fill: c, radius: 50%, baseline: .22em,
  align(center + horizon, lltxt(size: .7em, weight: "bold", fill: white, body)))
#let llbadgeo(body) = box(
  stroke: .4pt + llx(llink, 40), radius: 1.2pt, inset: (x: 1.5pt), height: 1.1em, baseline: .22em,
  align(center + horizon, text(font: llmono, size: 6pt, weight: "bold", fill: llx(llink, 55), body)))
#let llnum(c, body) = box(
  stroke: .4pt + c, radius: .8pt, inset: (x: 1.2pt, y: 1pt), baseline: 1pt,
  lltxt(size: .7em, weight: "bold", fill: c, body))
#let llstrike(body) = strike(stroke: .6pt, body)
#let llmuted-t(body) = text(fill: llmuted, body)

// dice faces, clocks, bars ---------------------------------------------------------------
#let lldie(n, c) = {
  let g = (.22em, .45em, .68em)
  let pips = (
    (), ((2, 2),), ((1, 3), (3, 1)), ((1, 3), (2, 2), (3, 1)),
    ((1, 1), (3, 1), (1, 3), (3, 3)), ((1, 1), (3, 1), (2, 2), (1, 3), (3, 3)),
    ((1, 1), (3, 1), (1, 2), (3, 2), (1, 3), (3, 3)),
  )
  box(width: .9em, height: .9em, stroke: .45pt + c, radius: .12em, fill: llx(llink, 4), baseline: .12em, {
    for p in pips.at(n) {
      place(top + left, dx: g.at(p.at(0) - 1) - .07em, dy: g.at(p.at(1) - 1) - .07em, circle(radius: .075em, fill: c, stroke: none))
    }
  })
}
#let llclock(cur, mx, c) = {
  if mx <= 12 {
    for i in range(mx) {
      box(width: .5em, height: .7em, baseline: .05em, fill: if i < cur { c } else { none }, stroke: if i < cur { none } else { .35pt + llx(c, 55) })
      h(.1em)
    }
    h(.15em)
    text(fill: c, weight: "bold")[#cur\/#mx]
  } else {
    let pct = calc.max(0, calc.min(1, cur / mx))
    box(width: 3em, height: .55em, baseline: .02em, stroke: .35pt + c, fill: none, place(top + left, rect(width: 3em * pct, height: .55em, fill: c, stroke: none)))
    h(.15em)
    text(fill: c, weight: "bold")[#cur\/#mx]
  }
}
#let lltimer(cur, c) = {
  if cur > 0 and cur <= 12 {
    for i in range(cur) { box(width: .45em, height: .45em, fill: c, radius: 50%, baseline: .02em); h(.1em) }
    h(.1em)
  }
  text(fill: c, weight: "bold", str(cur))
}
#let llhp(pct, c) = box(width: 2em, height: .42em, baseline: .02em, radius: .5pt, stroke: .3pt + llx(llink, 35),
  place(top + left, rect(width: 2em * pct, height: .42em, fill: c, stroke: none, radius: .5pt)))

// --- beats and rows ------------------------------------------------------------------------
#let llrow(sym, body) = block(above: .35em, below: .35em, { set par(justify: false); grid(columns: (1.7em, 1fr), column-gutter: 0pt, sym, body) })
#let llbeat(c, dashed, body) = block(
  width: 100%, breakable: true, above: 7pt, below: 7pt, fill: llx(llink, 3.5),
  inset: (left: 9pt, right: 5pt, y: 3pt),
  stroke: (left: (paint: c, thickness: 2.6pt, dash: if dashed { "dashed" } else { none })),
  body)
#let llprose(body) = block(above: 1em, below: 1em, body)
#let llnote(label, body) = block(above: .3em, below: .3em, pad(left: 1.7em, {
  llnotepill(llmuted, upper(label)); h(.3em); lltxt(size: .8em, fill: llmuted, body) }))
#let llsessionmeta(body) = block(above: .4em, below: 1em, lltxt(body))
#let llcallout(body) = block(
  width: 100%, breakable: true, above: 7pt, below: 7pt, fill: llx(llink, 3.5),
  inset: (left: 10pt, y: 4pt, right: 6pt), stroke: (left: 2.6pt + llaccent), body)

// scenes ----------------------------------------------------------------------------------------------
#let llsid(body) = llbx(llaccent, none, 2pt, 3pt,
  text(font: if llsidhead and llhead != none { llhead } else { llmono }, size: .9em, weight: "bold", fill: llpilltext, body))
// keep at least h of space below, else break the page first (defined before everything that uses it)
#let llneed(h) = { block(breakable: false, width: 100%, height: h, above: 0pt, below: 0pt); v(-h) }
#let llsummary(body) = { llneed(2.5cm); block(width: 100%, breakable: true, above: 14pt, below: 10pt,
  fill: llx(llaccent, 4), stroke: (top: .6pt + llx(llaccent, 60)), inset: (x: 8pt, y: 6pt), {
    lltxt(size: 6.5pt, weight: "bold", fill: color.mix((llaccent, 70%), (llink, 30%)), upper[What changed this session])
    block(above: 5pt, below: 0pt, { set par(leading: .75em, justify: false); body })
  }) }
#let llsceneline(body) = { llneed(2.4cm); block(above: 1.6em, below: .6em, body) }
#let llextras(body) = block(above: .2em, below: .6em, lltxt(size: .9em, body))

// dialogue, doc, headers -----------------------------------------------------------------------------
#let lldlgs(cells) = block(above: 1em, below: 1em, grid(columns: (auto, 1fr), column-gutter: .7em, row-gutter: .65em,
  align: (right + top, left + top), ..cells))
#let lldoc(body) = block(width: 100%, breakable: true, above: 9pt, below: 9pt, fill: llx(llsand, 60),
  stroke: .4pt + llx(llworld, 60), inset: (x: 9pt, y: 5pt), emph(body))
#let llhdr(title, cells) = block(width: 100%, breakable: true, above: 9pt, below: 9pt, stroke: .4pt + llx(llink, 15),
  radius: 3pt, clip: true, fill: llx(llink, 3), {
    block(width: 100%, fill: llx(llink, 8), inset: (x: 8pt, y: 4pt), strong(title))
    block(width: 100%, inset: (x: 8pt, y: 5pt), grid(columns: (auto, 1fr), column-gutter: 1em, row-gutter: .45em, ..cells))
  })
#let lldivider(body) = block(above: 1.4em, below: 1em, grid(columns: (1fr, auto, 1fr), column-gutter: .6em,
  align(horizon, line(length: 100%, stroke: .5pt + llx(llink, 35))),
  lltxt(size: .8em, weight: "bold", fill: llmuted, upper(body)),
  align(horizon, line(length: 100%, stroke: .5pt + llx(llink, 35)))))

// blocks and rounds -----------------------------------------------------------------------------------------
// Keep-with-next (Typst 0.11 has no sticky blocks): reserve `h` of vertical space in an unbreakable
// block, then wind back.  If the space is not there, the reservation moves to the next page and
// whatever follows goes with it.
#show heading: it => { llneed(2.6cm); if llhead != none { set text(font: llhead); it } else { it } }
#let llblock(c, title, body) = { llneed(3cm); block(width: 100%, breakable: true, above: 10pt, below: 10pt,
  stroke: (left: 3pt + c, rest: .4pt + llx(c, 45)), radius: 2pt, fill: llx(c, 5), {
    block(width: 100%, fill: llx(c, 14), inset: (x: 8pt, y: 2.5pt),
      lltxt(size: 6.5pt, weight: "bold", fill: color.mix((c, 70%), (llink, 30%)), upper(title)))
    block(width: 100%, inset: (left: 8pt, right: 5pt, y: 4pt), body)
  }) }
#let llround(label, extra) = { llneed(2cm); block(above: 1em, below: .5em, {
  llbx(llbad, none, 5pt, 5pt,
    lltxt(size: .7em, weight: "bold", fill: llpilltext, upper(label)))
  h(.6em); extra }) }
#let llroster(body) = block(above: .3em, below: .6em, inset: (x: .4em), body)
#let llsec(title, body) = block(above: .7em, below: .3em, {
  lltxt(size: 6.5pt, weight: "bold", fill: llmuted, upper(title)); linebreak(); body })
#let llroomrow(body) = block(above: .3em, below: .3em, body)

// index and cover -----------------------------------------------------------------------------------------------
#let llindexh(c, body) = { llneed(3cm); block(above: 1.6em, below: .6em,
  lltxt(size: .85em, weight: "bold", fill: c, upper(body))) }
#let llitab(cells) = {
  let hd(t) = lltxt(size: .7em, weight: "bold", fill: llmuted, t)
  block(width: 100%, { set par(justify: false); text(size: .9em, table(
    columns: (30%, 1fr, 20%, 2em), stroke: none, inset: (x: 3pt, y: 4pt),
    table.header(hd[NAME], hd[STATE], hd[FIRST SEEN], hd[\#]),
    table.hline(stroke: .5pt + llx(llink, 35)),
    ..cells)) })
}
// statistics table: first column wide, the rest numbers
#let llstab(n, head, cells) = block(width: 100%, { set par(justify: false); text(size: .85em, table(
  columns: (1fr,) + (auto,) * (n - 1), stroke: none, inset: (x: 4pt, y: 3pt), align: (left,) + (right,) * (n - 1),
  table.header(..head.map(h => lltxt(size: .75em, weight: "bold", fill: llmuted, h))),
  table.hline(stroke: .5pt + llx(llink, 35)),
  ..cells)) })
#let llcover(body) = block(width: 100%, breakable: true, above: 12pt, below: 16pt, fill: llx(llink, 3.5),
  inset: (left: 12pt, top: 8pt, bottom: 4pt, right: 8pt), stroke: (left: 4pt + llworld), body)
#let llcoverfield(label, body) = block(above: 0pt, below: 6pt, {
  lltxt(size: .7em, weight: "bold", fill: llmuted, upper(label)); linebreak(); body })
