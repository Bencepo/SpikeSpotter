# Changelog

## Unreleased

SpikeSpotter 2.0: a new window with the ranking always in view, the look of the Bencepo logo family with styles and a window look of your own, a themed copy report, /ss, and fixes for taint and long addon names.

### New

- Settings reorganised: "Watch for spikes" sits above the ranking, the ranking says that a click on a row opens its report, and the Minimap button moved to Appearance.
- Settings window with a compact header (logo next to the name, Report a bug and What's new as round buttons); the sections still open and close and remember it. New section "Share settings" (BencepoUI 33).
- Report a bug (round bug button in the settings header): a window with the link for a new issue and a report to copy: version, game client, language, the errors this addon caught (with how often) and its last steps. "Clear errors" empties the list.
- When this addon causes a Lua error, a small message says so once per error and session (never in combat); a click opens the report.
- What's new: after an update, once per version, a window lists the changes of that version. Switch "Show after an update" in it; the round sparkle button in the settings header opens it any time.
- Share settings: Export gives your settings as one line of text, Import takes such a line and shows each change ("setting: now -> new") before anything is applied. Window positions, histories and records are not part of it.
- Shared toolkit updated to BencepoUI 35: the round buttons in the settings header (What's new, Report a bug, Website) keep at least 14 px from the logo; with a long name they move closer to the edge and get a little smaller instead of touching it, the close button takes the same size.
- Addon report: a new window for one addon at a time, opened with the Addon report tile or a click on a row of the ranking. It shows the addon's spikes per day as a bar chart (with the average ms), the game events just before its spikes, and plain tips from what it found (for example "busy when looting: try turning off its loot or bag features"), and a button that copies a short summary for a bug report to the addon's author.
- The window keeps the ranking, Reset and Copy report always in view; the settings below are in sections that open and close with a click on their heading, all closed at first. The window is only as tall as the open sections.
- Appearance > window look: opacity and background colour of the addon's windows (apply at once; the settings window keeps its own colours and stays solid), the background can be switched off entirely, and an accent colour of your own (applies after a reload), with Reset look.
- Short command /ss opens the addon (next to the long one).
- /spike menu (or /spike settings, or /spike alone) opens the window.

### Look

- New look of the settings window: the logo large at the top with the name in Cinzel, Report a bug, Ko-fi and the website as round buttons, the main actions as tiles with icons, sections with icons and switches instead of tick boxes.
- Colours of the Bencepo logo family (warm black, SpikeSpotter red). Appearance > Style: Logo, Slate (the old blue grey) or Graphite; applies after a reload.
- The logo in the game (header of the windows) is round now, without the dark square corners, so it fits every background colour.
- Copy report: the report window has the look of the SpikeSpotter window (style, window look, accent line, close X). The text is read-only and stays selected, so Ctrl+C always copies the whole report; a click into it selects it all again.
- Readable without a background: with the window background off, the texts get an outline.
- Section titles are centred; dropdowns stay inside the window (a long choice uses a smaller font) and show a chevron.
- Settings: the options of a section are centred from top to bottom; with one column also from left to right.
- Settings: switch labels and slider bars always stay inside their section (smaller font or a second line where needed).
- No text in the windows is cut off any more: buttons, tiles and dropdowns grow or wrap to fit their text.
- Shared settings window (BencepoUI 20): simpler and faster code, no visible change.
- Shared settings window (BencepoUI 21): the colour boxes of the window look (background and accent colour) open a small colour picker in the addon's look, with 16 presets and a hex field, instead of the game's. The prompt to reload after a style or accent change is a small window in the same look.
- Shared settings window (BencepoUI 22): a background colour of your own under Appearance > window look now also colours the panels and lists, darker than the frame so the texts stay readable. The colour picker offers a light silver grey instead of a second blue.
- Shared settings window (BencepoUI 23): with a bright background colour of your own (white, silver grey, yellow) the panels, lists and round buttons stay dark enough for their texts and icons to stand out. The settings window keeps the style's own colours completely, frame lines included.
- Shared settings window (BencepoUI 24): the round buttons at the top have no discs any more. With a background colour of your own the header gets a dark bar, so the name and the buttons stay readable on a bright colour. A new background colour applies at once everywhere, no reload needed.
- Shared settings window (BencepoUI 25): with a background colour of your own the top of the window is near black behind the title and the round buttons and fades into your colour below, without a hard edge.
- Shared toolkit updated to BencepoUI 26 (the auction house close button of VendorFloor and TransmogSweep without its ring); no visible change here.
- Shared toolkit updated to BencepoUI 27 (Edit Mode helper and snapping; the dark header gradient on a bright window background now lies above the background); no visible change here.
- Shared toolkit updated to BencepoUI 28 (auction house helpers for VendorFloor and TransmogSweep: centred tab text, the auction house window movable by its header); no visible change here.
- Shared toolkit updated to BencepoUI 29 (choices as dropdown rows in the Edit Mode panel, for SwingCast's strip presets later); no visible change here.
- Shared toolkit updated to BencepoUI 30 (a confirm dialog in the popup look, for ProfCD's questions later; Edit Mode panels can be redrawn by the addon); no visible change here.
- Code: an unused game global removed from the lint settings; no visible change.
- Code tidied up for 2.0 (shorter, same behaviour); no visible change.

### Fixes

- Addon report: an addon installed from its source (a dev copy) showed the packager's placeholder "@project-version@" as its version in the copied summary; it now says "dev".
- Fix: Options > AddOns > SpikeSpotter > Open no longer closes the game's options (that tainted them). The SpikeSpotter window opens on top of them.
- Fix: the settings toolkit no longer taints the game's popups and Escape menu (blocked actions such as stopping a cast or opening the spellbook).
- The ranking columns have more room, so long addon names no longer run into the numbers.
- On a client without the addon profiler the window now says so above the ranking, instead of the spike count (before, only a chat line at login said it, and the window waited for spikes that could never come).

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
