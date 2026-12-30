# Changelog

All notable changes to this extension are recorded here.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the extension uses [Semantic Versioning](https://semver.org/) (see [Versioning](README.md#versioning) in the README). Each release states the Lonelog notation version it supports.

## Unreleased

- The `noir` theme has a dark version in HTML and follows the site's light/dark switch, like `fantasy`. Noir pages on a site in dark mode, which used to stay light, now render dark. The PDF is unchanged ([#2](https://github.com/marcodallavecchia/quarto-lonelog/issues/2)).

## 0.2.0 - 2026-12-30

- Parse correctly all example from Lonelog 1.7, all included add-ons and deprecated forms
- Table outcomes are treated as content and not verdict both in tone highlight and statistics
- Other small enhancements on dice rolls notation parsing
- Added some analogue syntax support

[PR#1](https://github.com/marcodallavecchia/quarto-lonelog/pull/1) - Thanks @zeruhur!

## 0.1.0 - 2026-12-28

First public version. Supports Lonelog 1.7. Requires Quarto 1.7 or newer; tested on 1.11.

### Added

- Filter extension that renders Lonelog session logs to HTML and to PDF through Quarto's built-in Typst.
- Lonelog blocks: ` ```lonelog ` and ` ```log ` always, ` ```nolonelog ` never, plain and ` ```text ` blocks auto-detected (`auto: false` turns this off).
- Core notation: actions, questions, rolls, tables, results and consequences, grouped into beats coloured by outcome; tags, references and accumulation rules as typed chips with state popovers; clocks, tracks and timers; scenes, flashbacks, montages, storylines and POV; notes, dialogue, documents and analog headers.
- Add-ons: combat (rounds, roster, initiative), dungeon crawling (room cards and generated maps), resource tracking, dice notation, card notation, solo wargaming and Partylog.
- HTML reader toolbar (mechanics, tags and notes toggles), codex drawer with search, timelines and sparklines, and click-to-highlight mentions.
- Stats drawer (HTML) and static stats summary (PDF): dice and table rolls by die size, checks, dice pools, Fate dice and oracle answers.
- Campaign cover, campaign index, session summaries and campaign dates filled from session `Date:` lines.
- Log checks: warnings about likely mistakes in the log while rendering.
- Themes `fantasy`, `scifi`, `noir` and `terminal`, with bundled fonts, for HTML and Typst PDF; optional theme picker in HTML.
- `template.qmd` for `quarto use template` and `showcase.qmd` demonstrating every feature.
