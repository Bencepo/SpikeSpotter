# Notes for Claude

SpikeSpotter: finds the addons behind short FPS drops in WoW Forever (Lua 5.1). Author and rights holder: Bencepo. All rights reserved, no open-source license.

## How it measures

- `OnUpdate` every frame: reads `C_AddOnProfiler.GetAddOnMetric(name, Enum.AddOnProfilerMetric.LastTime)` (ms) for every loaded addon except itself, keeps the previous and current frame. The list is collected when monitoring starts; each `ADDON_LOADED` appends the new addon, so addons loaded on demand are measured too.
- A frame is a spike when it is over the threshold (`db.ms`, default 40), under 250 ms (longer = loading screen), after a 120-frame warm-up, and over 2.5x the running average or 2x the threshold.
- It is not certain whether `LastTime` at detection is the spike frame or the one before, so the larger of both counts, except right after a recorded spike.
- Spikes where addons together took under 30% of the frame count as the game's own (`db.engine`).
- `RegisterAllEvents` on a separate frame keeps the last 12 event names (combat log, auras and power skipped) as context.
- Everything stops (no OnUpdate, events unregistered) when "Watch for spikes" is off.

## Addon report (#17)

- Its own window (`BuildReport`, compact BencepoUI window in the main window's theme), opened by the Addon report tile or a click on a ranking row (`ShowAddonReport(name)`).
- Everything per addon comes from the log (`Analyse`: parses `top`, so only spikes where the addon was among the top 8); the totals line comes from `byAddon` (since Reset). Chart: the newest 10 days with any spike, bars per day.
- Tips (`Tips`): known findings (`KNOWN`, neutral wording: only what was seen), libraries (`Ace3*`, `Lib*`), event groups (`EVENT_GROUPS`, prefix match, first wins) in at least a third of its spikes, mostly in combat, small but frequent, few spikes, the game's own share. `Summary` is the text for the addon's author, shown in the copy window.

## Saved data

`SpikeSpotterDB`: `ms`, `enabled`, `chat`, `minimap` (LibDBIcon, `hide`), `spikes`, `engine`, `byAddon[name] = { n, ms, max }`, `log` (last 1000 spikes: `t, frame, avg, addons, top, events, combat, zone`), `reportPoint` (position of the addon report). Ben lets Claude read the log from `WTF/Account/BALACHNIE/SavedVariables/SpikeSpotter.lua` for analysis.

## Findings so far (Ben's setup, Nov 2026)

- Loot: ForeverFishing ~35 ms and WaylaidHelper ~23 ms (ITEM_DATA_LOAD_RESULT, BAG_UPDATE_DELAYED).
- Combat start/end: ItemRack ~27 ms (quick-access snapshots) -> replaced by TrinketDock.
- Kills with quest progress: QuestieTrace ~20 ms, Guidelime ~10 ms.
- Ace3 often shows up for code of addons using its libraries (AceEvent/AceTimer callbacks).

## Rules

- English only: UI texts and descriptions, no translations, no `Notes-xxXX` in the .toc. Buttons instead of chat commands.
- Window built with BencepoUI (`Libs/BencepoUI`), shared by all Bencepo addons. It must be the same file in each addon (canonical: minor 32, Dec 2026: sections (centred titles), banner, styles, sound picks, crest header, tiles, switches, compact header, texts never cut, dropdowns kept inside the window, skin helpers for own frames, UI:RoundButton, UI:ArtTex, UI:Coins, buttons with icons, centred compact header, UI:SkinAHTabs, UI:SkinCloseButton, labels and slider bars fit their section, sections centred (top to bottom, one-column ones also left to right), window look per addon (UI:Look, sec:WindowLook, UI:Paint: opacity and background live, accent after reload), opts.addon required, own reload prompt and colour picker in the look of UI:ShowLink (StaticPopupDialogs and ColorPickerFrame untouched), UI:PickColor for an addon's own colours (optional opacity slider), UI:AskReload(T, text), a background colour of the window look also colours panels and wells (minor 23: kept dark by luminance for contrast on a bright colour; settings windows keep the style colours completely; no background colour with WindowLook noOpacity; minor 24: no discs behind the round buttons, header bars in theme.head (dark on a bright colour), the background colour applies fully live, UI:OnLook(owner, fn) for colours an addon sets itself; minor 25: with a background colour the header is a gradient from near black into it, UI:HeaderShade; minor 26: UI:SkinCloseButton shows only the X, no ring; minor 27: the header shade lies above the window's backdrop, UI:EditMode(frame, o) places an addon's own screen frames in the game's Edit Mode: mover with the addon's name, drag, Snap to the grid and other frames, a panel with the frame's size; UI:Snap(frame) the same snapping after a drag of the addon's own move mode; minor 28: skinned auction house tabs keep their text centred, also on the selected tab, UI:AHMovable(db, key) makes the whole auction house movable by its header (a handle on the game's title bar, UI:AHHandle(frame) for an addon's own header, right-click back to the game's place), one position shared by every addon that registers, the newest save wins; minor 29: UI:EditMode takes o.choices, dropdown rows above the sliders in its panel (a choice refreshes the sliders, none: the text when nothing matches), Window:Dropdown takes that none text too; minor 30: UI:Confirm(T, o), a question with two buttons and an optional edit box in the popup look (instead of StaticPopupDialogs), UI:EditMode handles get h:Refresh(), h.panel documented; minor 31: UI:Toast(T, o), a message that goes by itself (title, lines, icon, sound, click, duration), up to 4 per addon stacked at its anchor (UI:ToastAnchor, moved in Edit Mode, kept in the addon's db), more wait; UI:CloseToast, UI:CloseToasts; minor 32: errors of the addon's own files kept in its account saved table with count and its last steps (UI:CatchErrors(addon, sv, o), UI:Trail, UI:Errors, UI:ClearErrors, UI:ErrorReport; one handler in front of the old one, through BugGrabber's callback where it runs), UI:WhatsNewDue(addon, sv), settings strings BUI1:<addon>: (UI:Export, UI:Import, UI:SettingsPick, UI:SettingsApply, UI:SettingsDiff), the auction house no longer snaps after a drag); art in Libs/BencepoUI/art: icons, shapes, Cinzel font under OFL; the radar card art (radar_face*, arc*, glow_sq, sweep, donut*) only in Bonanza, the one addon using it). Change it in one repo, bump the LibStub minor, copy it to the others: two different copies with the same minor make the result depend on load order.
- Never close or hide the game's own panels from addon code (`HideUIPanel(SettingsPanel)` and the like, Ben, Dec 2026): it taints them. The window (strata DIALOG) opens on top of the game's options instead.
- CI runs luacheck and LuaLS with the WoW API annotations; LuaLS must report zero diagnostics or the release stops.
- Release: new version heading at the top of `CHANGELOG.md`, push to `main`; the workflow uploads to CurseForge and Wago (secrets `CF_API_KEY`, `WAGO_API_TOKEN`). Test in game before pushing.
- Release rhythm (Ben, Nov 2026): at most one release per addon per week. Tested changes are collected under `## Unreleased` at the top of `CHANGELOG.md` (the workflow only releases a numbered heading, so pushes to `main` with `## Unreleased` release nothing); the weekly release renames it to the version. Exception: hotfixes for Lua errors or a broken core feature go out at once.
- Comments (Ben, Dec 2026): before each release read the comments on CurseForge (and Wago, if any) and take open requests and bug reports into the release. After the release, reply to everyone whose topic it covers (what changed, which version). Every reply is drafted first and posted only after Ben's go.
