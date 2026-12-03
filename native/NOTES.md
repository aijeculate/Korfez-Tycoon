# Körfez Tycoon native (Godot 4.5.1, GDScript, gl_compatibility renderer)

Working notes for the port. The web game (index.html, js/) stays as it is; this folder is the native game.

## Decisions
- Engine: Godot 4.5.1. Godot can't run in the dev workspace (downloading and running the engine binary there was
  refused), so every check runs on GitHub Actions: .github/workflows/native-check.yml imports the project, runs
  tests/run.gd headless and renders screenshots under xvfb + mesa (opengl3), then pushes logs and PNGs to the
  `native-out` branch (check/). Read them with: git fetch origin native-out && git show origin/native-out:check/log.txt
- Map data: tools/native/build_map.py + build_world_osm.py, run by .github/workflows/native-data.yml, uploaded as
  release `native-data` assets city-izmir.zip / city-istanbul.zip (unzip into native/cities/). Not committed.
  Binary format documented at the top of build_map.py. Coordinates: metres east/north of the game bbox centre.
- Godot space: x = east metres, z = -north metres, y = up. 1 unit = 1 m.
- Camera: orthographic-like top view when zoomed out, pitch eases to ~38° (isometric feel) as you zoom in; buildings
  only load when zoomed in.
- Sim port: scripts/core/world.gd mirrors js/sim.js (same names). Company (money, loan) is shared by every city in
  a save (scripts/core/company.gd). All cities tick; the one on screen at full detail, others in bigger steps.
- Game-sized numbers: demand (CFG.trips) cut to about a quarter, fares raised so a full vehicle earns more; a busy
  line should need a handful of vehicles, not 30.
- New mode TRAIN: rail stations ("rail" stop kind) serve passengers and cargo; trains carry both
  (cap pax + cargo tonnes), surface track.
- Saves: user://saves/<slot>.json (manual slots + "auto"), settings user://settings.json; export/import through
  the system file dialog (DisplayServer.file_dialog_show) on Android and PC.

## Layout
- scripts/core: defs.gd (constants), geo.gd (polyline, projection), world.gd (sim), company.gd, game.gd (autoload Game)
- scripts/map: map_view.gd (camera + chunk streaming), map_chunk.gd (bin -> meshes), net_layer.gd (stops/lines),
  vehicles.gd (3D vehicles)
- scripts/ui: theme.gd, hud.gd, sheets, menu.gd, pad.gd
- tests/run.gd (headless sim checks), tests/shots.gd (screenshots)

## Progress
- [x] map/world data builder + workflow (izmir built: 17 MB, 1450 squares; istanbul building)
- [x] core sim port (tests/run.gd passes: bus, train freight, timetable spread, save/load)
- [x] map renderer (map_view.gd, map_chunk.gd, shaders/), overlay labels/rings
- [x] vehicles (vehicles.gd, MultiMesh per model, line colour via INSTANCE_CUSTOM)
- [x] UI first cut (hud.gd, menu.gd, pad.gd, i18n.gd, sfx.gd, theme.gd, icon.gd)
- [x] screenshots reviewed (menu, city, iso, list, phone portrait/landscape, pause, İstanbul)
- [x] Android/Windows/Linux export: .github/workflows/native-build.yml -> release "native" (APK 66 MB, both cities)
- [x] cities load on a worker thread (Game._build), menu shows "Şehir yükleniyor…"
- [x] save/load/export/import verified at run time (tests/shots.gd prints them)
- [x] buildings only for the 14 squares nearest the view, light baked into vertex colours

## Round 2 (after first phone test: "beautiful, smooth")
- two-finger twist fixed (sign, pivot at fingers, thresholds), compass resets north
- coverage circles (stop tool, selected stop), cover_at() preview under cursor
- piers anywhere on the shore (World.shore_at), piers are freight stops, SHIP cargo mode
- road tool, district panel + adverts, search, people heat map (NetLayer._build_heat), hill shading, generated music
- industries from OSM: tools/native/add_industries.py (İzmir 88 -> ~170, İstanbul 34 -> ~194)
- native-build runs tests first and refuses to publish on failure; rebuilds after new map data
Still open: first-run hints, battery measurement on a phone.

## Build/test loop
push -> "Native game check" (~4 min) -> git fetch origin native-check; git show FETCH_HEAD:test.txt / shots.txt / NN-name.png
push -> "Build the native game" (~2 min, cached templates) -> release "native"; logs on branch native-build-log
data: "Native game map data" (~30 min per city) -> release "native-data"; logs on branches data-log-<city>
MultiMesh INSTANCE_CUSTOM came out black in the compatibility renderer: vehicles carry their mode colour in the
mesh; stops use use_colors (multiplied into COLOR).

## Gotchas found
- `var x := <dictionary/array subscript>` is a hard parse error ("cannot infer"): give the type or use `=`.
- `const D := Defs` is not a constant expression; write Defs.X.
- -s scripts (tests) compile before autoloads exist: use root.get_node("Game"), not Game.
- `--check-only` also reports "Identifier not found: Game" for every script using the autoload: ignore those.
- No `if` after `;` or after a match pattern on the same line.

## Round 3 (crash on phone: metro station over a bus stop; controller offset; landscape)
- tests/bash.gd: bug bash through the real interface (STEP lines; runs headless in native-check -> bash.txt)
- metro-on-bus-stop doesn't crash in CI (headless or mesa): suspect phone GPU driver; MultiMesh buffers now grow in
  steps of 32 and use visible_instance_count instead of reallocating on every change (Vehicles.fit)
- controller: Input.parse_input_event applied the content scale twice -> clicks pushed with
  get_viewport().push_input(e, true) in interface coordinates; verified in shots (tap lands at the cursor at 2.5x)
- shots on llvmpipe: a frame can take >275 ms, so press/release across frames looks like a long press
- orientation setting (auto/landscape/portrait) via DisplayServer.screen_set_orientation
- [tap]/[line] prints go into the log for crash reports; Menu shows a crash note with "export crash log"

## Round 6 (crash on the phone right after picking the line tool; no error in the log)
- Godot 4.5.1 source read (viewport.cpp): freeing a pressed button inside its own `pressed` is cleaned up at once
  (_gui_remove_control); the known 4.5.1 hover crash (Viewport::_drop_mouse_over on a freed control) needs a control
  freed inside a mouse_entered/exited notification, which the game never does. The earlier "can_process:
  !is_inside_tree()" errors were the ScreenTouch release reaching a removed panel button: harmless (ObjectID).
- So the cause can't be read from the Godot log: CrashReport (scripts/core/crash_report.gd) asks Android
  (ActivityManager.getHistoricalProcessExitReasons via AndroidRuntime + JavaClassWrapper) after a crashed session:
  reason (native crash / low memory / ANR), memory, and for native crashes the tombstone parsed into ndk-stack text.
  It goes into the log and into "export crash log". Guarded by a lock file so it can never crash-loop.
- native-symbolize workflow: put the exported crash text in native/crashes/<name>.txt and push -> ndk-stack with
  Godot's official 4.5.1 Android debug symbols.
- toolbar and chips are made once and only shown/hidden/restyled (nothing freed under a finger); toast fades are
  bound to the toast; [ui] tool/chip/panel and [mem] lines every 30 s in the log.
- native-check is manual now (the build runs the sim tests and the parse check on every push).
- FOUND (first Android crash record, symbolized with native-symbolize): SIGSEGV on the "AudioTrack" thread in
  AudioStreamPlaybackWAV::decode_samples<short> (audio_stream_wav.cpp:193) <- AudioServer::_mix_step. Godot plays
  and reads the sample AT loop_end; Music had loop_end = n (one past the data). Fault address page-aligned
  (SEGV_ACCERR): the read hit the guard page after the buffer, so it crashed only when the allocation happened to end
  on a page -> "random" crashes some time into a session, on both renderers. Fix: loop_end = n - 1 plus silent
  padding; Sfx sounds padded too. All the earlier UI theories were wrong.
- The user saw the new metro station's marker spinning wildly in every direction right before that crash:
  garbage instance data. Known RD-renderer bug (godot#124608): with visible_instance_count, instance data past it
  isn't always uploaded and gets drawn from stale/uninitialised GPU memory. Vehicles.fit used exactly that pattern
  (-1, resize, n) for stops and vehicles. Now: visible_instance_count is never touched; the buffer grows in steps of
  32 and spare instances are written as a zero-size transform every frame, so the whole buffer is always valid.
- Background music removed entirely (the user doesn't want it): music.gd, the setting, the test.

## Round 7 (feedback from play: landscape, controller, look)
- Zoom/pan clamp (MapView._clamp): the view stays inside meta["bounds"] (the mapped area); a wide screen's width is
  what limits zoom-out, so landscape can't zoom past the map any more.
- Controller: joypad events removed from all ui_* actions (the left stick also moved Godot's menu focus, A pressed the
  focused button). Right stick/triggers: if Godot doesn't know the pad (no mapping), Android hands axes over sorted by
  Android axis id, which puts e.g. a DualSense's right-stick Y on the "trigger" slot -> learnt from use instead
  (stick axes go negative, triggers never do). Right stick scrolls a panel/menu under the cursor, else pans.
- Hill shading removed (blocky "smoke" when zoomed out). Background music removed (round 6).
- Stops: flat round badges, constant size on screen (MapChunk.disc + ribbon shader), rebuilt only when stops change,
  layered above lines (the "spinning metro" the player saw was the old 3D post z-fighting with line markers).
- Vehicles: 3D models only below MODEL_SIZE (3200 m view, the tilted view), capped at 4x life size; zoomed out
  buses/lorries/boats are dots and trams/metros/trains short snakes along the line (built per frame, ribbon shader).
- Interface: floating dock (mode pill + tools, icon centred over label via containers, amber bar under the chosen
  tool), pill chips, rounder panels, messages with an accent edge; wide screens: panel column on the left, dock and
  chips centred to its right. No focus rings anywhere (they lingered as amber frames after taps).

## Round 8 (controller again, touch scrolling, panels, icons)
- Right stick root cause (Godot source): Android passes joypads to Godot by NAME only (no GUID); unknown names get
  the fallback "Default Android Gamepad" mapping, which treats raw axes 2-5 as rightx/righty/lefttrigger/righttrigger
  while Android numbers axes in sorted Android-axis-id order; trigger outputs are squashed to 0..1, so a stick axis
  landing there never goes negative. Now: Input.remove_joy_mapping("Default Android Gamepad") on Android, and
  Pad._identify asks Android (InputDevice.getMotionRanges via JavaClassWrapper) for the sorted axis ids -> right stick
  = Z/RZ (else RX/RY), triggers = LTRIGGER/RTRIGGER (else BRAKE/GAS, else the other pair). Fallback: learn axes that
  go both ways. [pad] lines in the log (name, known, Android axes, first axis samples). Holding A never drags.
- Touch: buttons inside scroll areas use MOUSE_FILTER_PASS (UI.let_scroll) so a drag scrolls (Godot cancels the press
  via NOTIFICATION_SCROLL_BEGIN); chips scroll sideways; no hover highlight on phones (UI.hover_or).
- Zoomed-out rail: tiny top-down cars (true length, min px) instead of snakes; stop badges get distinct heights.
- Stop panel: rating reason, next vehicle per line (_next_at), where waiting people go, transfers, add to a nearby
  line (_join_line). Line detail: headway / round trip / holding. People mode: Events tool + map markers;
  industry panel: suppliers/buyers (partners()) with arrows on the map. New icons (vehicles, stops, events, groups).

## Round 9 (industries like the web game, rail always 3D, panels)
- IndArt (scripts/ui/ind_art.gd): the web game's 23 industry drawings (js/main.js drawIndustry) ported to SVG (40x38,
  group-colour ground line), rasterised at 2x; drawn anchored at the bottom; names on dark signs
  (hud.ind_name: the site's own name, or town + kind); tap hit-test in screen space (overlay.ind_at).
- Chosen industry: nearest 3 suppliers + 3 buyers (web's partners()), dashed links (amber in, green out), everything
  else faded. Chains list = web chainsHtml / OpenTTD industry chain: supplier chips -> industry (count) -> cargo ->
  buyers/markets; tapping a row fades all but that chain (hud.ind_focus, chain_family).
- Trams/metros/trains: 3D models at every zoom with the old scale max(1, 22*mpp/len); only buses/lorries/boats are dots.
- Panels: drawn under the top bar and dock; fade only (no slide into the dock); fold button in every title (_collapsed);
  UI.fit_width clips one-line text with an ellipsis so nothing widens a panel past its column; settings rows wrap.

## Round 10 (events like the web game, transfers, people map, animation)
- Events: web EV_COL purple tiles (storm slate) with white signs + time/"now" plate; live ones pulse; badges pop
  (overlay.pop_event) on announce/start with sound (Sfx event/crowd/storm) and a toast; evEnd says how many came.
  Tap a badge (overlay.ev_at) -> event panel (sel t "ev"): expected/came, the stop it can use or "build a stop nearby".
- Transfers: dotted links between walkable stops of different kinds, white ring on both, ⇄ tag up close; building one
  toasts tXfer.
- People map (net.density) while the stop tool is on: per-block radial discs, blue->amber->red by homes+jobs, toggle in
  the stop panel (setting "density").
- Animation: panel height eases (_sheet_h), new panels' rows fade in staggered, toasts pop, tool bar grows, chips and
  dock mode fade, compass fades, a ring on selection.

## Logo (round 11)
- Chosen: "lira sun" (logo drafts canvas, Ferry D): a ferry crossing the gulf under a rising gold lira coin, dark board.
  icon.png (512, rounded tile; window/taskbar + Windows exe via modify_resources), icons/icon_192.png (Android
  legacy), icons/adaptive_fg/bg/mono.png (Android adaptive + themed; foreground scaled 0.7 into the safe circle),
  icons/logo_square_1024.png (full-bleed, for listings). Logo.gd holds the SVG for the menu header
  (icon + "Körfez" heavy / "Tycoon" light amber).
- Commits are made as aijeculate <36103227+aijeculate@users.noreply.github.com>, no co-author/session trailers.
