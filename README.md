# Lonelog for Quarto

A Quarto filter extension that turns [Lonelog](https://lonelog.org) solo-RPG session logs into a styled, interactive **HTML** page and a typeset **PDF** (via Quarto's built-in Typst).

Write your log as you always do, in a fenced block or as plain Lonelog text in the document, and the extension recognises the notation and renders it.

See the Demo Showcase in [HTML format](https://marcodallavecchia.github.io/quarto-lonelog/) or [PDF format](https://marcodallavecchia.github.io/quarto-lonelog/showcase.pdf).

## Getting Started
### Install Quarto

Follow [Quarto official documentation](https://quarto.org/docs/get-started/).

### Start from this template

Use this command, and follow Quarto prompts.

```bash
quarto use template marcodallavecchia/quarto-lonelog
```

### Or add to an existing Quarto project

In existing Quarto project, add the extension:

```bash
quarto add marcodallavecchia/quarto-lonelog
```

### Or use local template

Or manually create a template with a local copy of the extension.

```bash
git clone https://github.com/marcodallavecchia/quarto-lonelog.git /path/to/lonelog 
quarto use template /path/to/lonelog
```

### Update to the latest version

From the root of a project that uses the extension (each project has its own copy, so update each one):

```bash
quarto update extension marcodallavecchia/quarto-lonelog
```

PDF output uses Typst (only fonts bundled with Typst are used by default, so there are no font warnings; set `lonelog: {sans-font: Arial, mono-font: Menlo}` to use your own), which ships with Quarto, so there is nothing else to install (no LaTeX, no TinyTeX). Use `format: typst`; the older `format: pdf` (LaTeX) is not supported and the filter will say so. Requires Quarto 1.7 or newer; tested on 1.11.

## What gets rendered

| Notation | Rendering |
|---|---|
| `@` action, `?` question, `d:` roll, `tbl:` table, `->` result, `=>` consequence (standard and compact one-line forms) | Beats grouped by exchange, symbol badges, a left rail coloured by outcome (great, good, mixed, bad, worse), dice faces, outcome pills |
| Tags `[N:Name\|...]`, `[#N:Name]` references, accumulation rules (`-x`, `old>new`, `HP-2`, `HP 6`, `×3` (or `x3`), `cat:value`) | Typed chips; HTML popovers show the element's state *at that moment*. Actors (`@`), speakers in dialogue, POV and initiative entries use the same chips. Gone or finished elements (dead, fled, closed, abandoned, used up) are struck through |
| `[Clock:X 3/6]`, `[Track:]`, `[Timer:]` | Segmented clocks, progress bars, pip timers |
| Scenes `S#`, `S#a` (flashback), `S#.#` (montage), `T#-S#` (storylines), POV | Scene badges and headings |
| `(note: ...)`, dialogue, `\---` documents, `=== header ===` blocks | Notes, chat-style dialogue, "found text" cards |
| **Combat** `[COMBAT]`, `Rd#`, `[F:]`, roster, initiative | Boxed combat with round headers and an auto-generated roster with HP bars |
| **Dungeon crawling** `[R:]`, `exits:`, `[DUNGEON STATUS]` | Room cards plus an auto-generated map of the rooms explored so far (dashed stub = exit not yet taken, filled door = locked, S = secret, triangle = trap, stairs with destination); the campaign index map shows every room. A room's first plain value is its name, written in the box; later ones (`Cockatrice`, `Floor collapsing`) are listed in a key under the map. The route is traced from the order rooms become `active`, `explored` or `cleared` (not counting `[DUNGEON STATUS]` summaries): arrows through the doorways, step numbers in each room. In HTML a drawn room works like a tag chip: hover for its state, click for the popover with Timeline and Highlight; a dungeon on several levels gets *All levels · Level 1 · Level 2 …* buttons to show one level at a time |
| **Resource tracking** `[Inv:]`, `[Wealth:]`, usage dice, `[RESOURCES]` | Character, wealth and inventory sheet |
| **Dice notation** (keep/drop `kh`/`kl`/`dh`/`dl`, pools and compare points with the space-before-`=` rule, groups `{…}`, faces, `//` description) | Dice faces with kept and dropped dice |
| **Card notation** (standard, tarot major and minor, reversed, jokers, spreads, oracle decks, `[Deck:]`, `hand:`) | Card tiles and labelled spreads |
| **Solo wargaming** `[BATTLE]`, `Tn#`, `[Unit:]`, `[Force:]`, `[Scenario:]`, `[CAMPAIGN]` | Boxed battle and campaign sections, turn and phase headers |
| **Partylog** `!` GM events, `d(A > B):`, `[Goal/Quest/Loot/Party/Faction/Advance/OOC]`, `(hook:)` | Event bars, multi-actor chips |

HTML extras:

- **Reader toolbar.** *Mechanics* off is story mode: every result stays (the text after `->`, a table's answer, an oracle's verdict), and how it was decided (dice, targets, table rolls) is hidden. *Tags* off turns chips into plain names, so sentences still read. *Notes* off hides meta notes.
- **Codex** (press `/`):
  - filter elements by type, session and status
  - open an element for its state, sparklines of its numbers over time (HP, XP, clock progress, counts) and a timeline of every mention with what it changed; click a mention to jump to it
  - typing in the search box also searches the full text of the log, with each hit's session and scene
- **Stats**: dice, table and oracle statistics for the whole log (see [Statistics](#statistics)).
- Click-to-highlight mentions with prev/next; tag popovers have a *Timeline* button.
- Collapsible rounds; light and dark themes that follow your Quarto theme.

## Themes

Besides light and dark (which follow your Quarto theme), there are four built-in looks, for both HTML and Typst PDF. In HTML, `fantasy` follows the site's light/dark switch (parchment by day, candlelit vellum by night); `scifi` and `terminal` are always dark.

| Theme | Look |
|---|---|
| `fantasy` | Illuminated manuscript: parchment, oxblood and gold, small caps, ornamental rules |
| `scifi` | Dark console: navy glass, cyan and magenta neon, chamfered panels |
| `noir` | Typewriter on newsprint, black and white with one red accent |
| `terminal` | Phosphor green on black, all monospace |

```yaml
lonelog:
  theme: fantasy        # none (default) | fantasy | scifi | noir | terminal
  theme-picker: true    # HTML: show the theme dropdown in the toolbar
```

In HTML, readers can switch themes from the toolbar; the choice is remembered in their browser. In PDF the theme sets the page colour, palette and box colours.

### Theme fonts (HTML and PDF match)

Each theme has its own typefaces: Fantasy uses EB Garamond and Cinzel, Sci-fi uses Inter, Orbitron and JetBrains Mono, Noir uses Special Elite, Terminal uses IBM Plex Mono. They are bundled with the extension (`_extensions/lonelog/fonts`, SIL Open Font License, Latin subsets), so nothing has to be installed.

- **HTML**: loaded automatically (and embedded when you use `embed-resources`).
- **Typst PDF**: Typst has to be told where the fonts are, so add one line to your document:

```yaml
format:
  typst:
    font-paths: [_extensions/lonelog/fonts]
```

Without that line the PDF still renders (no warnings) but falls back to Typst's built-in fonts. `sans-font` and `mono-font` under `lonelog:` override the theme's choice.

## Which blocks are treated as Lonelog

- ` ```lonelog ` or ` ```log ` : always
- ` ```nolonelog ` : never
- plain or ` ```text ` blocks: auto-detected (turn off with `auto: false`)
- Anything else (python, etc.) is left alone.

## Options

```yaml
lonelog:
  auto: true          # auto-detect unlabeled blocks
  cover: true         # campaign cover from front matter (ruleset, genre, player, pcs, start_date, ...)
  toolbar: true       # HTML reader toolbar
  codex: true         # HTML codex drawer
  index: false        # append a campaign index (all tracked elements)
  index-types: "N,L"  # limit the index to these tag types
  index-title: "Campaign index"
  map: true           # generate dungeon maps from [R:] tags
  auto-roster: true   # per-round state roster in combat
  session-summary: true  # "what changed this session" box at the end of each session
  split-sessions: false  # HTML: fold sessions: true, or scenes to fold scenes too
  checks: true        # warn about likely mistakes in the log when rendering
  stats: true         # Stats drawer (HTML) and the dice and tables summary in the PDF index
  stats-edge-words: "boon=adv, bane=dis"   # extra words meaning advantage / disadvantage
```

Placeholders: put `::: {.lonelog-index types="N,L"}\n:::`, `::: {.lonelog-map}\n:::` or `::: {.lonelog-stats}\n:::` anywhere to place the index or map yourself (a placed index replaces the one `index: true` appends). A map shows the rooms explored up to that point of the log; `::: {.lonelog-map all="true"}` shows every room known so far, explored or not.

## Session summaries

At the end of every `## Session` heading's section, a box lists what changed in that session: elements that first appeared, then for each one that changed its status (open → closed, alive → dead), clocks, tracks and timers, stats and usage dice (HP 6 → 3, Supply d8 → d6), counts, and values added or removed. Interludes (`## Interlude …`) are not summarised. Turn it off with `session-summary: false`.

## Long logs: foldable sessions

With `split-sessions: true`, every `##` section of the HTML page (sessions, interludes) can be folded by clicking its heading. The page opens on the latest session, with the earlier ones folded. `split-sessions: scenes` also folds the scenes written as headings (`### S1 …`) and opens on the latest one.

Folded sections open by themselves when something leads into them: the table of contents, a link to a heading, the codex and its text search, the stats, highlighted mentions. *Unfold all* in the toolbar opens everything, for example to use the browser's own search. Printing always includes the whole log, and the PDF is not affected.

## Campaign dates

The cover's `start_date` and `last_update` are filled from the sessions' `Date:` lines (`*Date: 2026-12-28 | …*` under a session heading, or `[Date]` in an analog `=== Session ===` header) when the front matter leaves them out, empty or set to `auto`. A written `last_update` older than the latest session date is moved forward, so it never goes stale.

## Log checks

While rendering, the filter warns (in Quarto's output, with the session and scene) about things that are probably mistakes:

- a `[#Type:Name]` reference to an element no tag (or the front matter) defines
- a clock or track written past its maximum (`[Clock:Alarm 5/4]`)
- a change with nothing to change from (`HP-2` before any `HP 6`, `×-1` before any count)
- dice results a plain roll cannot produce: a face too high (`3d6[2,9,1]`), the wrong number of results, faces that don't add up to the total (`2d6[3,4]=9`), or an impossible total (`d20=23`)
- unbalanced brackets (`[N:Ann|friendly`)
- the same scene number twice in one session
- a table or tag name one or two letters off one used more often (`tbl: Activites` next to `Activities`, `[N:Osian Crane]` next to `[N:Ossian Crane]`); names shorter than five letters are not compared
- a roll whose words and dice disagree (`DEX with ADV 2d20kl1`: advantage, but keeps the lowest die)

Nothing in the output changes; turn the warnings off with `checks: false`.

## Statistics

The **Stats** button in the HTML toolbar opens a drawer with statistics for every roll, table roll and oracle question in the log. Nothing in it is tied to a game: it reads the notation.

- **Search**: narrow every card by words in the line as written, a roll's label or a table's name (or an oracle question). `dex` gathers `DEX` and `DEX save half-level`, `spear adv` the spear rolls made with advantage, `tbl: room themes` that table's rolls. Every word has to match.
- **Filters**, each built from what the log contains: session, die, who rolled, advantage and outcome.
- **Overview**: counts, the spread of outcomes (great, good, mixed, bad, worse, as the log colours them) and *luck*: where each result falls in the spread its dice should give (50 = average), per session.
- **Dice rolls** and **table rolls**, kept apart, each grouped by die size (all d100 tables together, all d6 tables together, ...): how often each face came up against an even spread, the average face, and how often the highest and lowest faces came up. Results are compared with what each roll's dice, modifiers and advantage should give.
- **Checks** (rolls that end in a verdict): success rate overall, by who rolled, by advantage and by session. Rolls are never grouped by label, which is free text; use the search for that.
- **Dice pools** (`6d6>=5 =2`): successes per roll against the expected number, and how often a roll got none.
- **Fate dice** (`4dF`): the −4…+4 spread.
- **Oracle answers**, and how they split by likelihood (`(Likely)`). These come from `?` questions, whatever answers them: an answer line (`-> Yes, but`), a roll (`d: d100=31 vs 65 -> Yes`, Mythic style), a table (`tbl: Oracle d6=4 -> Yes, but`) or an oracle card (`d: draw // Mythic Fate=Exceptional Yes`). No oracle table is needed. Only verdicts count (yes / no / and / but / exceptional, success / fail); a question answered by a generator (`? Which item -> Book`) does not.

Click any bar or number to list the rolls behind it, and click a roll to jump to it in the log.

**What is read from a label.** Names of tracked characters (`Felix DEX` is Felix rolling), advantage words (`ADV`, `DIS`, `advantage`, `disadvantage`, `double ADV`, plus your own with `stats-edge-words`) and a reason in brackets (`(due to foliage)`, shown as a note). Nothing assumes a game's attributes.

Advantage comes from the words, not from keep/drop notation alone: `4d6dl1` for ability scores or a `4d6kh1` pool would otherwise read as advantage. When the words and the notation disagree, the log check says so.

**What the expected values know.** Sums (`3d6+2`), keep/drop (`2d20kh1`, `4d6dl1`), the best or worst of two or three dice for advantage when only the kept die is written (`d: STR ADV 1d20+5 = 17`), a total that equals one of the dice (`2d6[5,1] = 1` is a kept die, not a sum), success pools and Fate dice. Exploding and rerolled dice, dice written only as free text and custom symbol dice count towards outcomes, but get no expected values. With the few dozen rolls of a campaign, the expected lines are a guide, not a fairness test.

In the PDF, the campaign index ends with a static summary (dice rolls and table rolls by die, checks by character and advantage, oracle answers); put `::: {.lonelog-stats}\n:::` anywhere to place it yourself, in HTML or PDF. Turn all of it off with `stats: false`.

## Table of contents

Quarto's HTML table of contents only expands the section you are reading. To list every scene of every session at all times, add `toc-expand: true` next to `toc: true`:

```yaml
format:
  html:
    toc: true
    toc-depth: 3
    toc-expand: true
```

## Sharing the HTML

By default Quarto writes CSS and scripts to a `<name>_files/` folder next to the HTML, so move that folder along with the file, or use a single self-contained file:

```yaml
format:
  html:
    embed-resources: true
```

If you render offline, a theme that pulls a Google web font (flatly, for example) can make the embedded stylesheet invalid; use a theme that does not import web fonts in that case.

## Layout

```
_extensions/lonelog/   filter, parser, HTML and Typst renderers, CSS, JS, Typst library (lonelog.typ)
template.qmd           empty starting log for `quarto use template`
showcase.qmd           a short fictional log that exercises every feature
```

## Versioning

The version is set in `_extensions/lonelog/_extension.yml`, and every change is listed in [CHANGELOG.md](CHANGELOG.md).

The extension follows [Semantic Versioning](https://semver.org/). Since what you depend on is how your log renders, versions are bumped like this:

- **Patch** (0.1.0 → 0.1.1): bug fixes that do not change the output for logs that already rendered correctly.
- **Minor** (0.1.0 → 0.2.0): new notation support, new options or themes, or changes to what the stats count or the log checks warn about. While the version is 0.x, changes that can alter how existing logs render also go in a minor release, and the changelog says so.
- **Major** (from 1.0.0 on): removing or renaming an option, or changing how existing valid logs render.

To see which version a project uses, look at `version:` in its `_extensions/lonelog/_extension.yml`.

## Contributing

Bug reports, notation that renders wrongly and pull requests are welcome on [GitHub](https://github.com/marcodallavecchia/quarto-lonelog). New ideas or feature suggestions are also welcome via [New Issues](https://github.com/marcodallavecchia/quarto-lonelog/issues/new/).

## Credits and license

Code: MIT (see LICENSE). The Lonelog notation is by Roberto Bisceglie and its documentation is CC BY-SA; this project is an independent renderer and not affiliated with it.

### Author
Marco Dalla Vecchia

### Disclaimer
Parts of this codebase were drafted or refactored with assistance from Claude Code (Opus 5.5). All changes were reviewed, tested, and approved by the author, who retains responsibility for the final code.
