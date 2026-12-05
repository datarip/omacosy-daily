# OmniWM port — task list (branch: omniwm)

The rule of the branch: `main` stays the AeroSpace world; nothing here
switches the live WM except `omacosy-wm-switch omniwm`, which is
grant-first, snapshot-backed and auto-reverting.

## Done

- [x] Brewfile + tap trust, settings.toml skeleton, config symlink
- [x] `omacosy-wm-switch` — snapshot, grant-first handover, 90s
      dead-man revert (install.sh never switches on its own)
- [x] Core hotkeys: workspaces 1-9, move+follow, back-and-forth,
      focus arrows (binding format verified against OmniWM's parser)

## Done (agents, 2026-08-25)

- [x] Full keybinding parity — 35 bindings, every id verified against
      ActionCatalog.swift; gaps documented in settings.toml comments
      (OmniWM has NO close-window command; no "other monitor" throw,
      only directional). [[workspaces]] block added: 1-9 main, 14-17
      secondary (their built-in default is only 7 workspaces!), plus
      appRules pinning Signal/WhatsApp/Discord/Spotify to 14-17.
- [x] Bar workspace feed — WM detected per use; omniwmctl query
      workspaces/windows/displays + a persistent `watch
      active-workspace --exec /bin/cat` stream for instant focus;
      click-to-jump via `workspace focus-name`. Aerospace path
      untouched.
- [x] Cheatsheet — parses [[hotkeys]] from settings.toml (0.8) or the
      `hotkeys` table from settings.luau (0.9) under OmniWM, Control+
      Option+Command renders as Super.
- [x] WM-aware plumbing — omacosy-ws routes through omniwmctl
      (per-monitor natively, no twin math); collapse/cycle/float/
      focus-guard/spawn stand down cleanly; toggle records and
      restarts the right WM; uninstall tears OmniWM down.

## To verify on the next guarded switch

1. **Settings load.** OmniWM's TOML decoder is strict and silently
   replaces an unparseable file with defaults — the likeliest cause of
   trial #1's stranding. Watch whether the hotkeys survive first load.
2. **IPC socket** must be enabled once from OmniWM's status-bar menu
   before omniwmctl works (socket:
   ~/Library/Caches/com.barut.OmniWM/ipc.sock).
3. Bar under OmniWM (payload shapes taken from source, never probed
   live), borders, spawn behaviour, monitor routing vs 11-19.

## Trial findings (2026-08-26, first live day)

- **Switch flow works** after two script fixes: gates read /dev/tty,
  and OmniWM is re-poked after AeroSpace dies (it refuses to start
  alongside another WM and its conflict dialog never re-checks).
- **Dwindle ignores outer gaps** — DwindleSettings carries only
  innerGap; [gaps.outer] is Niri-only. Verified empirically (top=42
  and bottom=60 both no-ops after forced relayout; innerGap
  live-reloads fine). So the bar gets no reserved strip and lives in
  hover-reveal mode. Gap values stay in settings.toml for the day
  upstream honors them. UPSTREAM ISSUE CANDIDATE.
- **Gestures need the grant before launch** — the multitouch reader
  initializes at startup, so Input Monitoring granted mid-session
  needs an OmniWM restart to take. Cost us an hour of GUI archaeology;
  the settings file had been right all along.
- **Swipe feel**: one-switch-per-swipe by design, less smooth than
  aerospace-swipe's feel. Trial con.
- **Swipes: one engine for all four directions.** omacosy-gesture
  owns them under OmniWM as under AeroSpace
  (`config/gesture/config.omniwm.json`): left and right step
  workspaces, up opens `omacosy-overview`, down closes it. OmniWM's own
  workspace swipe is off (`workspaceSwipeEnabled = false`). While it was
  on, the two collided on the swipe UP, not sideways: with
  `workspaceSwipeFingerCount` equal to `fingerCount` and scroll gestures
  on, OmniWM forces that swipe vertical whatever `workspaceSwipeAxis`
  says (`docs/omniwm-capabilities-config.md`), so every swipe up switched
  workspace under the overview. The earlier setup (2026-08-26:
  aerospace-swipe demoted to vertical-only, OmniWM's horizontal swipe
  called harmless) is gone.
- **Phantom-bar workaround FAILED** — their workspace bar's
  reserveLayoutSpace does reserve under dwindle (measured, windows
  y=32->78), but the bar cannot be made invisible (app icons and
  workspace chips render regardless of backgroundOpacity/showLabels)
  and the reservation did not survive an OmniWM restart. Removed;
  omacosy-bar stays hover-reveal until upstream honors [gaps.outer]
  for dwindle. That upstream issue is now the ONLY path to a
  permanently visible bar.
- **Overview verdict (user)**: OmniWM's is search-and-scroll — the
  search is liked, but the old omacosy overview LAYOUT (wallpaper-zoom
  workspace cards) is preferred over their concept. Open decision:
  port our overview to an omniwmctl data source, or upstream-feature
  request a card layout, or live with theirs.
- **Menu-bar apps are awkward under omacosy**: OmniWM is menu-bar-only
  and our bar covers/hides the native bar; even _HIHideMenuBar=false +
  Dock restart did not bring it back while our bar ran. Reaching their
  GUI means parking omacosy-bar. Their GUI toggle for swipes did not
  actually persist to settings.toml in our attempt — TOML remained the
  authority.

## Capability audit (2026-08-26, four docs)

Full reference: omniwm-capabilities-{config,features,ipc,layout}.md in
this directory. Version-critical reconciliation:

- Installed 0.6.2; **0.6.3 released 2026-08-25** and audited at its
  commit (33b748b). Two findings of ours were 0.6.2-only:
  - "dwindle ignores outer gaps" — FIXED in 0.6.3: outer gaps are
    struts on the workingFrame for BOTH engines (WMController
    .layoutFrames). The bar gets its strip by upgrading. No upstream
    issue needed.
  - fullscreen-uses-outer-gaps and other keys exist only from 0.6.3.
- **0.6.3 UPGRADE TRAP**: its decoder is strict (every table complete,
  every hotkey catalog id present exactly once) and cold start
  silently moves a rejected file to settings.toml.corrupt and writes
  defaults. Our file is sparse. REQUIRED ORDER:
    1. brew upgrade omniwm (restarts the WM; expect our config to be
       rejected -> defaults, exec chords still work via Karabiner)
    2. let 0.6.3 write its full canonical defaults file
    3. patch our keys INTO that file (script the patch; comments are
       lost on GUI rewrites anyway)
    4. verify hotkeys + [gaps.outer] top -> bar strip
- Overview: theirs is hardcoded layout (zoom + 4 colors only); cannot
  be themed toward our wallpaper-card concept. Options: fork (GPL,
  cleanly layered) or external overview on IPC (feasible: queries +
  focus/switch commands exist; missing thumbnails-by-IPC means own
  ScreenCaptureKit, which omacosy-overview already does).
- IPC: bar + gesture daemon fully served; no exec, no config access,
  no close-window (Karabiner Cmd+W stays). Docs' alias section is
  unimplemented — worth reporting upstream.
- Undock: workspaces keep numbers and re-resolve home on redock
  natively; our fold-into-1-9 has no equivalent (may not be needed).
- Undocumented gem: system-wide window corner radius via
  NSConvolutionOverride defaults.

## 0.6.10 — [gaps.outer] is applied after all (measured 2026-09-13)

Two statements above are now stale. Both are kept, because this file
keeps the wrong turns on the record.

**1. [gaps.outer] IS honored under dwindle, on all four edges.** The
"Dwindle ignores outer gaps" line under "Trial findings" was true on
0.6.2 and is false on 0.6.10. Measured on both displays with
`omacosy-omni query displays`: writing `top` and the three sides into
`~/.config/omniwm/settings.toml` changed `outerGapTop`, `outerGapLeft`,
`outerGapRight` and `outerGapBottom` within a second, with no restart.
The kqueue watcher applies a valid edit live, as
`docs/omniwm-capabilities-config.md` says from a source audit. This is
the live probe that audit was missing. The comment at
`helper/bar.swift:3732-3739`, which says OmniWM applies no outer gaps,
is stale for the same reason. The code it guards is left alone: see
"out of scope" below.

**2. The top gap was a constant and did not follow `bar.conf`.** Fixed
2026-09-13. `bin/omacosy-bar-autohide` wrote only AeroSpace's
`outer.top`, so under OmniWM a hidden bar still cost the whole strip.
Measured before the fix, on a notchless built-in: `off`, `on` and
`auto` all gave `outerGapTop=42` and a window top inset of 42, while
the AeroSpace number moved 38 -> 8 -> 8. `settings.toml` is now a
generated file, like `aerospace.toml`, written by `install.sh` from
`settings.template.toml` and owned by `omacosy-bar-autohide`
afterwards. The command writes both managers' files on every run, and
prints the number for whichever one is listening.

**3. Where the 42 came from.** It was `34 + 8`: upstream's constant bar
height plus the margin. PR 8 (upstream #24) took the height from macOS
instead, and `omacosy-helper bar-height` answers 30 here. So the 42
described a bar this build does not draw, and over-reserved by 12pt
even with the bar visible. The correct pair is 38 visible, 8 hidden.

**4. `fullscreenUsesOuterGaps` must be `true` WHILE THE BAR IS VISIBLE.**
Amended later the same day — the first version of this entry said "must stay
`true`, leave it alone", and `omacosy-bar-autohide` now writes it, so that
would have left the ledger contradicting the code.

A flat `false` breaks the visible case: a solo window covers the bar again,
which is item 11, diagnosed and fixed on 2026-09-01. A flat `true` costs the
stretch: Super+F keeps 8pt on every edge instead of filling the display, which
a user reported on 2026-09-13 once the side gaps went from 0 to 8 and made it
visible. So it follows `bar.conf`, like the top gap: `true` when the bar is
visible, `false` when it hides, because then there is no bar to cover.

**One bool, two features.** `singleWindowFit = "fill"` is defined as the
FULLSCREEN frame, so this same bool governs Super+F AND every lone window.
OmniWM cannot tell them apart, which is why the value has to follow the
setting rather than the command.

**This is NOT full AeroSpace parity, and the PR body must not claim it is.**
It is parity for a lone window: `helper/solo.swift` keeps the strip only for
`off`, for the same reason. It is NOT parity for Super+F, which AeroSpace
binds to `fullscreen --no-outer-gaps` and therefore stretches ALWAYS, over a
visible bar included. So with `autohide=off`, AeroSpace fills the screen and
OmniWM keeps the strip. The alternatives were both worse: a flat `false`
makes a lone window cover a visible bar, which AeroSpace's solo daemon
specifically avoids, and dropping `singleWindowFit = "fill"` removes
lone-window fill under OmniWM altogether, since `omacosy-solo` exits there.

**5. Two engines were bound to the four-finger swipe.** Fixed 2026-09-13,
upstream #35. `[gestures] workspaceSwipeEnabled` was `true` with
`workspaceSwipeFingerCount = 4` while `config/gesture/config.omniwm.json`
also bound `swipe_left`/`swipe_right` on four fingers. A diagonal swipe-up
therefore switched workspace AND opened the overview; the overview's
dismiss-restore hid the cause. Measured: 17 consecutive swipe-ups each moved
the focused workspace in the `workspace-bar` stream, always to an empty one,
while `omacosy-gesture` logged zero switches of its own. OmniWM's handler is
now off and `omacosy-gesture` owns all four directions, because it commits a
gesture to one axis and honours `overlay_active()`. The value reloads live.

**The comment in `bin/omacosy-wm-switch` was wrong, not just stale.** It said
the horizontal actions "are set to ''" under OmniWM. They never were, and
with OmniWM's handler off they must not be — blanking them would leave no
horizontal swipe at all. Corrected in the same commit.

**Out of scope, on purpose.** `fullscreenDisplays()` in
`helper/bar.swift` still returns early under OmniWM. Its stated reason
is stale, but the early return is harmless now: with the top gap right,
nothing covers the bar that should not. Removing it makes the bar duck
under OmniWM fullscreen windows again, which is its own change with its
own testing. Per-monitor gaps are also out: OmniWM has
`[[monitorGapOverrides]]`, but `query displays` does not expose the
display UUID the override needs, so the one global value stands.

## 0.9.0 (upgraded 2026-12-06)

Settings moved from TOML to **Luau**. On the first launch OmniWM converts
`settings.toml` into `settings.luau`, leaves the TOML file untouched and
stops reading it. The notice lists `gestures.windowGestureSensitivity`
carried over as the resize speed, and `appearance.mode`,
`gestures.mouseMoveModifierKey` and `gestures.mouseResizeModifierKey`
retired. The app now follows the macOS appearance, and native dragging
and resizing replace the mouse modifier keys.

The live file is `settings.luau`. `install.sh` reads the installed app's
version and seeds `settings.template.luau` for 0.9 (or newer) and
`settings.template.toml` for 0.8 and earlier, so a fresh install is
loaded as-is rather than converted with the notice. An upgrade keeps the
Luau file the app wrote. `settings.toml` stays on disk and is dead.

Three fork paths had to follow it, because a write to the dead TOML file
silently did nothing:

- `omacosy-bar-autohide` writes `gaps.outer.top` and
  `gaps.fullscreenUsesOuterGaps` in `settings.luau`, falling back to the
  old TOML keys on a 0.8 app.
- `theme-set` writes `borders.color` in the same file.
- The `Super+K` cheatsheet parses the `hotkeys` table out of
  `settings.luau`. The 0.9 file carries no comments, so each group comes
  from the action id. `Unassigned` and `Default` rows stay out.

The Settings window now edits `settings.luau` in place and keeps the
surrounding code and comments. `omniwmctl` speaks protocol 23, so the
CLI has to come from the same app build. An older CLI reports a version
mismatch.

## 0.8.0 (upgraded 2026-11-08)

Cask upgrade, app installed 17:48; the migration ran on the first launch
after it, at 21:35. Settings went **schema 4 -> 5** with a
`settings.toml.pre-v5` backup, and the app copied its new **shell** into
the live config directory.

Schema 5, from OmniWM's own `SettingsTOMLMigration.swift`: v4 added the
`setWindowMark` / `removeWindowMark` hotkeys Unassigned; v5 renamed the
six span hotkeys (`setContainerPrimarySpan.*` -> `resizeContainerPrimarySpan.shrink|grow`,
and the same for the window primary/secondary spans) with bindings kept.
The v5-only tables (`island`, `launcher`, `statusMenu`, `windowSwitcher`,
`shellPermissions`, `keyboardModes`) are defaults in a file that predates
them, so a v3 file still decodes — which is why an old template worked at
all.

The shell is a new directory beside the settings: `shell/default/`, 84
Luau/Metal files copied byte-identical from the app's `ShellDefault`
resource plus a generated `.manifest.json` that records which of them the
user has not edited. 85 files, 464 KB. It is user-editable and will be
refreshed by later OmniWM releases.

Both land in the clone, because `~/.config/omniwm` is a symlink to
`config/omniwm`. On `main`, where `settings.toml` is tracked, that makes
the clone dirty and stops `omacosy-update` — upstream omacosy issue #43.
On this fork only `settings.toml.pre-v5` and `shell/` appeared, as
untracked files; `.gitignore` now ignores the whole directory and
allow-lists the template, and upstream PR #100 does the same for `main`.
The template itself now seeds **schema 5**, so a fresh install is not
migrated on its first launch.

A file *newer* than the running OmniWM is refused, not corrupted: 0.8.0's
`SettingsFilePersistence` loads defaults and blocks writes. So an older
OmniWM meeting a schema-5 seed ignores it rather than damaging it.

## 0.6.8 (upgraded 2026-09-08)

How it broke first: 0.6.8 moved the cask from BarutSRB/tap to
homebrew/cask, and a `brew upgrade` on 2026-09-07 21:56 replaced the
app and omniwmctl on disk UNDER the running 0.6.4 process. The server
kept speaking protocol 13 while the new CLI speaks 15, so every
omniwmctl request but `version` answered `protocol_mismatch`: bar
click-to-jump, overview card taps and the Super+Space palette chord
were all dead, and the bar's `watch workspace-bar` survived only
because its child predated the upgrade. Everything on the held client
(omacosy-omni: swipes, Super+N, bar snapshots) negotiates per
connection and never noticed. Rule: a cask upgrade is not done until
the WM has been restarted. Casks cannot be pinned, so expect this on
every `brew upgrade` that carries OmniWM.

Restart facts (0.6.4 -> 0.6.8, one quit + `open -a`): the socket
answered in ~1 s (no >10 s migration wait this time). Settings went
schema 1 -> 3 in one step with a single settings.toml.pre-v3 backup;
[[monitorRoutingOverrides]] became [routing.arrangements] (mode
"custom", one arrangement, both monitor UUIDs kept); 19 hotkeys were
added Unassigned (switchWorkspaceSlot/moveToWorkspaceSlot 1-9,
closeFocusedWindow); every key of ours survived (188 hotkeys, 18
workspaces, 13 appRules; gaps, ffm, ipc, swipe and bar keys intact).
Every real window stayed on its workspace across the restart (0.6.5's
dwindle persistence). The managed-window count fell 19 -> 10 because
Notification Centre widgets, QuickShade and omacosy-bar's own windows
are no longer admitted (0.6.5's structural eligibility). The bar did
NOT re-establish its workspace-bar watch: no launch/quit observer line
in its log and no watch child afterwards; `launchctl kickstart -k
gui/$UID/com.omacosy.bar` brought it back in 1 s. WATCH ITEM. A
round-trip next/prev through omacosy-omni was verified live and the
bar followed each switch within 15 ms.

Protocol 13 -> 15 (14 in 0.6.5, 15 in 0.6.6): a no-op switch now
answers `status: "ignored"`, `code: "no_change"`, `ok: false` — the
same falsy shape our clients already got as `not_found`, so nothing
changed for them. New IPC worth using: `window move-to-workspace <id>
<ws>` moves WITHOUT focusing (ledger #4 resolved; ws-collapse's
focus-then-verify dance can go), `command close-focused-window` (the
"OmniWM has NO close-window command" note above is obsolete),
`switch-workspace slot <n>` / `anywhere <n>`, `move-to-workspace slot
<n>`, `workspace rename`, `query metrics`, `subscribe --format
ndjson`. Upstream highlights 0.6.5-0.6.8: dwindle state survives
restarts (split orientation, ratios, tab groups); Option+drag swaps
dwindle tiles (ledger #6 resolved); monitor arrangements remembered
per desk setup; closing a dwindle window keeps you on its workspace;
focus borders track the real on-screen frame and stay rounded while
switching; fewer pauses on window switches; workspaces renamable over
IPC.

## 0.6.4 (re-upgraded 2026-08-31 evening — final)

Back on 0.6.4 for good: its stale-window retirement fix is the cure
for the Arc phantom-window accumulation that degraded 0.6.3 layouts
all day (29 ghost windows purged in the same pass). Upgrade procedure
that works: quit the old process COMPLETELY before touching settings;
first boot after migration can take >10 s before the IPC socket
appears — wait for the socket, don't diagnose at 9 s. Window map is
snapshotted by app name (window ids die with the WM session) and
restored via focus-by-id + move + verify.

## 0.6.4 (upgraded 2026-08-31)

Settings migration is automatic now (schemaVersion 1, .pre-v1 backup)
— the 0.6.3 UPGRADE TRAP procedure below is historical. IPC protocol
went 11 -> 13; our client negotiates per connection since 4bfe5c0's
follow-up, so future bumps cannot strand the stack. Ten labeled
scratchpad slots are available and unbound. Rolling back to 0.6.3
requires restoring settings.toml.pre-v1 first.

## Upstream issue ledger (file these on BarutSRB/OmniWM)

1. **Dwindle ignores [gaps.outer] on 0.6.3** — resolved settings report
   outerGapTop 42 (IPC payload) while the layout applies 0; the strut
   plumbing exists in source. Evidence: capabilities-layout doc +
   measured frames.
2. **docs/IPC-CLI.md aliases are unimplemented** — `query monitors` /
   `--monitor` rejected live; no alias code at HEAD.
3. **Overview scroll fights natural scrolling** —
   normalizedScrollDelta un-inverts isDirectionInvertedFromDevice
   (OverviewWindow.swift), hardcoded.
4. **No move-window-by-id IPC** — `command move-to-workspace` acts on
   the focused window only; external tooling must focus-then-move
   (racy). Feature ask: `window move-to-workspace <id> <ws>`.
   RESOLVED 0.6.5: `omniwmctl window move-to-workspace <opaque-id>
   <workspace>` moves without focusing.
5. **active-workspace (and focus) events fire only when the focused
   WINDOW changes** — measured 2026-08-29: the sequence 14,2,9,2,3,2
   emitted events for 3 and 2 only; every switch to OR from an empty
   workspace is silent, not just in bursts. handleSessionStateChanged's
   workspaceChanged is derived from window state. The `workspace-bar`
   channel does fire on every switch (their bar highlights empties), so
   omacosy-bar consumes that instead. Feature ask: emit
   active-workspace on the workspace change itself.
6. **Dwindle has no mouse move/swap** — MouseEventHandler's dwindle
   path guards button == .right (resize only); Option+drag move is
   Niri-only.
   RESOLVED 0.6.5: hold the mouse-move modifier (Option) and drag a
   dwindle tile to swap it.
7. (cosmetic) **Their border decorates their own command palette** —
   mismatched-radius outline; persists with borders disabled, so
   likely the palette's own edge drawing.
12. **NOT A BUG. Closed 2026-09-14, measured on 0.6.10.** This entry
   described dwindle's stacking and read it as a fault. Item 11's
   retraction had already re-diagnosed the same behaviour as BY DESIGN,
   on the same day, and item 12 was never brought into line. The
   original text is kept below, as the rest of this file keeps its wrong
   turns.

   Measured on 0.6.10: three windows on one workspace, `omniwmctl
   command move left` on the rightmost.

   - one window goes `isVisible false`, `hiddenReason layout-transient`,
     parked at x=1439
   - it is still there 6 seconds later, so the state is stable
   - focusing it SWAPS the pair: the hidden one shows, the showing one
     parks with the same reason
   - the showing member is 1412 wide at x=20, not 1424 at x=8. That
     12-point inset is the member strip named in item 11's retraction

   Two windows in one cell, taking turns. That is `groupWindow(into:
   neighbor)`, which is what item 11 says it is.

   `move-column left` is unaffected: it swaps, and all three windows
   stay visible. Hyper+arrows is bound to that, so the keys actually
   pressed on this machine were never involved.

   **The "do not brew upgrade" instruction is withdrawn.** It was
   written for 0.6.4; this machine has run 0.6.10 since 2026-09-13.
   OmniWM has migrated settings automatically since 0.6.4, and the
   0.6.2 -> 0.6.3 wipe behind the caution is upstream #604 and #606,
   both closed. Upgrading is safe. DOWNGRADING is not: migration is
   forward-only, and no `settings.toml.pre-v3` exists on this machine,
   so a rollback to 0.6.6 or earlier starts from defaults. Copy
   `settings.toml` before any version change.

   One candidate for the ledger instead: `hiddenReason` reports
   `layout-transient` for a condition that does not resolve. A stacked
   member is stable, and the name says the opposite.

   ORIGINAL ENTRY, 2026-08-31, wrong: **0.6.4 REGRESSION: move-onto
   hides windows** — 1 left + 2 right, move a right window left: only
   two windows stay visible; the third parks (isVisible false,
   layoutReason "standard") and focusing it swaps which window shows, at
   near-fullscreen frames. Reproduced 2026-08-31. Together with #11 this
   made 0.6.4 unusable; ROLLED BACK to 0.6.3 same day (grants survive —
   same signing identity; restore settings.toml.pre-v1 only after the
   0.6.4 process is fully gone, or its shutdown save overwrites the
   restore). Do not brew upgrade until upstream fixes land (their HEAD
   commits already target this area).
11. RESOLVED 2026-09-01, third diagnosis correct: solo windows filled
   the RAW display because dwindle's singleWindowFit="fill" is defined
   as the FULLSCREEN frame (SingleWindowFit.usesFullscreenLayoutFrame),
   and fullscreenUsesOuterGaps=false made that frame edge-to-edge —
   deterministic config semantics, not a version regression and not
   poisoning. Fix: fullscreenUsesOuterGaps=true; solo windows and
   Super+F fullscreen both keep the bar strip now (pixel-verified on
   both displays); native fullscreen stays edge-to-edge. The earlier
   retraction text below stands as a record of the wrong turns.
   RETRACTED as a 0.6.4 regression; re-diagnosed 2026-08-31. Two real
   causes, both version-independent: (a) dwindle `move.*` is
   groupWindow(into: neighbor) BY DESIGN — a directional move STACKS
   into the neighbor's cell (12px member strip), it never swaps; the
   true swap is moveColumn.* -> swapWindow on dwindle. We rebound
   Hyper+arrows to moveColumn.* (swap) and parked stacking on
   Control+Option+Shift+arrows. (b) workspace-state POISONING: windows
   closing while OmniWM is mid-restart leave stale tiles that corrupt
   that workspace's tree (raw-display frames, phantom hides) until it
   empties — upstream HEAD is actively fixing this ("prevent AX
   mismatches from poisoning layout constraints", "retire stale
   tiles"). The 0.6.3 rollback was, in hindsight, unnecessary; staying
   on 0.6.3 until the poisoning fixes ship in a release, then
   re-upgrade (settings migration + protocol negotiation both ready).
9. **Dwindle vertical insertion is top, not bottom** — with smartSplit
   off, planSplit returns newFirst=false ("new is second") and
   splitRect places the first child at minY; frames are y-up, so the
   new window lands ABOVE the existing one. Horizontal splits go right
   as expected. Hyprland's force_split=2 (omarchy) is right/bottom, so
   the spiral never reads as the omarchy staircase. Measured 2026-08-28
   with tty-timestamped spawns; `command preselect down` over IPC
   yields the bottom placement (one-shot). Feature ask: a
   newWindowPosition knob, or flip the vertical default.
8. (watch) **Silent self-relaunch at 03:34 2026-08-26** — no crash
   report, no known trigger; not yet reproducible.

## Root cause of the pill/overshoot saga (2026-08-26)

Four stacked bugs, each masking the next: `omacosy-ws next` parsed
"next" as a slot so the cycle logic was dead code; isFocused goes dark
on empty workspaces; omniwmctl pretty-prints multi-line JSON that a
per-line parser silently rejects; and — the last one standing —
**OmniWM's active-workspace event channel skips empty-workspace
switches during bursts** (measured: focus-name 8/9 returned
`executed`, no event arrived, the pill froze while the screen showed
the empty workspace). The bar cannot trust the stream alone; every
omacosy-ws switch now feeds the bar's fast-path file directly, the way
aerospace's exec-on-workspace-change hook always did. UPSTREAM ISSUE
CANDIDATE (#6).

## Stability watch (2026-08-26, late)

OmniWM relaunched itself at 03:34 with no crash report and no known
trigger — during its downtime swipes fell back to the aerospace path
(dead socket warnings, self-healed on return). Watch for recurrence;
if it repeats, `log show --predicate 'process == \"OmniWM\"'` around
the restart is the first stop. Degraded behavior during a WM restart
is acceptable-by-design; silent WM restarts are not.

## Next session (in order)

1. **Apple Development certificate** (Xcode -> Settings -> Accounts ->
   Manage Certificates -> +). Tonight cost five re-grants; this ends
   the class.
2. `make clean && make` in aerospace-swipe + stable re-sign — one
   final grant, activates the direction-overrides patch.
3. Mirror the LIVE ~/.config/omniwm/settings.toml (full canonical,
   0.6.3-proof) into config/omniwm/settings.toml — the repo still
   carries the sparse file that 0.6.3 rejects. Then make install.sh
   provision it with a key-patch step rather than a plain copy.
4. Upstream issues: dwindle outer-gaps resolved-but-not-applied
   (payload says 42, layout applies 0 — full evidence in this doc),
   and the unimplemented alias section in docs/IPC-CLI.md.
5. theme-set writes overview backdrop/border colors (option 1 of the
   overview plan).

## Remaining

1. **Verification pass.** Map the rest of the omarchy scheme into
   `[[hotkeys]]`: resize, fullscreen, float toggle, split toggle,
   window throws between monitors, workspace throw. Needs the complete
   hotkey id list from `Sources/OmniWM/Core/Input/DefaultHotkeyBindings.swift`.
   Also `[[appRules]]` seeding: messengers/media to the secondary-set
   workspaces so the "apps per screen" survive restarts.
2. **Bar workspace feed.** `helper/bar.swift` shells `aerospace` for
   workspaces and focus. Add an OmniWM source (omniwmctl query or its
   IPC subscriptions) selected by which WM is running; pills and
   click-to-jump must work in both worlds.
3. **Cheatsheet.** `Super+K` renders bindings parsed from
   aerospace.toml; teach it to read `[[hotkeys]]` from settings.toml
   when OmniWM is active.
4. **WM-aware plumbing.** `omacosy-toggle`, `uninstall.sh`, the
   focus-guard, `omacosy-ws`/`-collapse`/`-cycle`/`-float`/`-spawn`:
   each either gains an OmniWM path, stands down under OmniWM, or is
   retired by a native OmniWM feature (ffm, swipes are native; the
   overview may be next).
5. **Verification pass.** Borders under OmniWM (SkyLight events should
   flow regardless), spawn-flicker behaviour vs our serialized spawn,
   multi-monitor workspace model mapping (11-19 convention vs OmniWM's
   monitor routing), Ghostty titlebar interplay.

## Open questions

- OmniWM's workspace model vs our per-display 1-9/11-19 convention:
  adopt theirs or emulate ours via named workspaces?
- Retire omacosy-overview for OmniWM's, or keep ours for the themed
  look? (Theirs has search and drag; ours matches the wallpaper zoom.)
