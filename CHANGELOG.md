# Changelog

## Unreleased

- Settings: the tooltips of window opacity and background colour say what they change here.

## 2.1.0

- German translation: on a German client the addon speaks German.
- New: SpikeSpotter also runs on Retail (Midnight), Mists of Pandaria Classic, Burning Crusade Classic Anniversary and Classic Era. Nothing changes on Forever.
- The ranking and the figures in the addon report are easier to read: bright text instead of grey.

## 2.0.1

- Addon report: the Addon dropdown now names the addon shown when the window opens (it said "Nothing recorded yet").
- Reset now also clears an addon report that is open.
- Import settings: "Watch for spikes" from the imported text now starts or stops the watching at once, also if you do not reload.
- Addon report: an addon with a space in its folder name is now found in the log (it said "Not in the log").
- Addon report: long event names no longer run under the "Tips" heading.
- Settings window: Cancel in the colour picker no longer saves a colour, and imported looks keep working without a reload; the version shows only once.

## 2.0.0

SpikeSpotter 2.0: an addon report per addon with a chart and tips, the ranking always in view, a new look, and fixes for taint and long addon names.

### New

- Addon report: one addon at a time, opened with the Addon report tile or a click on a row of the ranking. Its spikes per day as a chart, the game events just before them, plain tips on what to try, and a button that copies a short summary for the addon's author.
- The ranking, Reset and Copy report stay in view; "Watch for spikes" sits right above the ranking. The settings below open and close.
- Share settings: Export gives your settings as one line of text; Import shows every change before anything is applied.
- What's new: after an update a window lists the changes once; the sparkle button in the settings header opens it any time.
- Report a bug: the bug button in the settings header gives the link for a new issue and a report to copy (version, client, the errors the addon caught). When the addon causes a Lua error, a small message says so once (never in combat).
- Window look: opacity, background colour (or none) and an accent colour of your own.
- Short commands: /ss, /spike menu, /spike settings.

### Look

- New window in SpikeSpotter red (styles Logo, Slate, Graphite), with tiles, icons and switches. No text is cut off any more.
- The copy window has the same look; its text stays selected, so Ctrl+C always copies the whole report.

### Fixes

- No more taint: opening SpikeSpotter from the game's options no longer closes them, and the game's popups and Escape menu stay untouched (no more blocked actions).
- Long addon names no longer run into the numbers of the ranking.
- On a client without the addon profiler the window says so instead of waiting for spikes.
- The copied summary shows "dev" instead of a placeholder for addons installed from source.

## 1.1.1

- Code cleanup, no change in behaviour: unknown events are classified once per name, the minimap setting lives only in LibDBIcon's own `minimap.hide`.

## 1.1.0

- Minimap button (LibDBIcon), so minimap button collectors pick it up. It can be turned off in the settings.
- Settings window: "More from Bencepo" button in the footer links to all Bencepo addons (BencepoUI 6).
- Code cleanup, no change in behaviour.

## 1.0.3

- Lower profiling overhead: the per-frame profiler reads metrics directly into indexed arrays without per-frame `pcall` or string hashing, `RegisterAllEvents` filters noisy events via a lookup table instead of pattern matching, and `ADDON_LOADED` appends newly loaded addons directly instead of rescanning the full addon list.
- Fixed: loading-screen frames no longer carry their huge profiler numbers into the next normal frame and skew the first post-load spike.
- The window now refreshes when new spikes arrive instead of re-sorting every second while idle, log trimming runs in batches, and the report copy dialog stays clamped to the screen.
- Shared settings window updated to BencepoUI 5.

## 1.0.2

- Addons loaded on demand (when their window opens, for example) are measured too: the list of addons is updated whenever one loads. Before, only the addons loaded at login counted.
- The shared settings window (BencepoUI) is now one version for all Bencepo addons: "Report a bug" sits in a footer of its own, and the hint in the title row no longer runs into the title.

## 1.0.1

- New icon in the addon list and in the addon menu at the minimap, part of the new Bencepo logo family.

## 1.0.0

- Detects frame-time spikes and names the addons that used those frames (client addon profiler).
- Ranking by total time, count and worst frame; spikes without a notable addon share are counted as the game's own.
- Every spike logged with the game events that fired just before it.
- Copy report: ranking and the last 100 spikes as text.
- Optional chat message per spike, adjustable threshold, one switch to turn all measuring off.
- Window of its own with a "Report a bug" button.
