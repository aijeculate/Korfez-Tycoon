# Körfez Tycoon

İzmir ve İstanbul'un ulaşımı senin elinde. Gerçek sokak ağı üzerinde duraklar kur; otobüs, tramvay, metro, tren ve vapur hatları çiz, havalimanından uçak kaldır. Mahallelerde yaşayan ve işe gitmek isteyen insanları taşı; çiftlikten fabrikaya, fabrikadan limana yük götür. Semtler seni sever ya da sevmez, fuarlar ve maçlar kalabalık getirir. Ücretsiz; Android, Windows ve Linux. Türkçe ve İngilizce.

Run the transport of İzmir and İstanbul. Build stops on the real street network, draw bus, tram, metro, train and ferry lines, and fly planes from the airport. Carry people from their neighbourhoods to work and cargo from farms to factories to the port. Districts come to like you or not, and fairs and matches bring crowds. Free for Android, Windows and Linux, in Turkish and English.

**Website and downloads:** https://aijeculate.github.io/Korfez-Tycoon/

| | |
|---|---|
| Android | [korfez-tycoon.apk](../../releases/download/native/korfez-tycoon.apk) |
| Windows | [KorfezTycoon-windows.zip](../../releases/download/native/KorfezTycoon-windows.zip) |
| Linux | [KorfezTycoon-linux.zip](../../releases/download/native/KorfezTycoon-linux.zip) |

The game is made with Godot 4 and lives in `native/`. `.github/workflows/native-build.yml` builds all three on every change to it and puts them on the [native release](../../releases/tag/native); `native/NOTES.md` has the details.

The website is `index.html` at the top of the repository, with its pictures in `site/`.

# The simple web version

The original browser game is still here, at https://aijeculate.github.io/Korfez-Tycoon/play/. It has fewer features and only İzmir. Its page is `play/index.html`; its files (`js/`, `data/`, `icons/`, `sw.js`, `manifest.webmanifest`) stay at the top of the repository.

## Install it as an app

Open the web version and tap **Uygulama olarak indir** (Download as an app) on the title screen or in the menu. On iPhone and iPad, use Safari's Share button, then Add to Home Screen. The installed game starts offline, and map areas you've already looked at stay available.

## Android app

Download **korfez-tycoon.apk** from the [android release](../../releases/tag/android) on your phone and open it.
The first time, Android asks you to allow installs from your browser or files app. Later builds install over it and keep your game.

The app is the same game, packaged with Capacitor, plus:
- an offline map of İzmir inside the app (OpenStreetMap data in the OpenMapTiles format, made with planetiler, drawn with OpenFreeMap's styles)
- saves in a file in the app's own storage
- full screen, screen kept on, the back button stepping back through panels and then opening the menu, and Quit in the menu

`.github/workflows/android.yml` builds it on GitHub whenever the game changes; the files are in `app/`.

## Controller

Plug in or pair a game controller (Xbox, PlayStation and most Bluetooth pads) and a cursor appears when you use it:
left stick moves the cursor (hold the right stick in for slow, precise aiming), right stick pans the map or scrolls a panel, triggers zoom, A selects, B goes back,
LB/RB switch tools, X pauses, Y changes speed, View switches build and people mode, Menu opens the menu.
Moving the mouse or touching the screen hides the cursor again. The code is in `js/pad.js`.

## Run it

    python3 -m http.server      # in this folder, then open http://localhost:8000/play/

Opening `play/index.html` straight from disk does not work, because browsers block module and data loading on `file://` pages.

## Put it on GitHub Pages

Settings → Pages → Deploy from branch → `main` / root. No build step: the website is served at the top, the web version at `play/`.

## What you can do

**Build mode (İnşa)**
- Build bus stops, freight stops, metro stations, piers and the airport at Adnan Menderes; draw bus, tram, metro, ferry and truck lines on İzmir's real street network. Lorries load only at freight stops.
- Vehicles carry real numbers: about 90 on a bus, 285 on a tram, 1,000 on a metro train, 400 on a ferry. Lines keep a timetable: vehicles that catch up with the one ahead wait at the stop.
- Elevation comes from Copernicus GLO-30 (30 m, baked to about 100 m cells into data/dem.bin by tools/build_dem.py, run by the "Build elevation grid" GitHub Action). Metro tunnels cost more under the sea and can't run too deep under mountains; tap the map to bend a metro or ferry line, and tunnels go round a bit of sea or a hill when that is cheaper.
- Fly planes to Istanbul, Ankara, Antalya, Trabzon, Diyarbakır and Berlin; they bring travellers in and take those your lines bring to the airport.

**People mode (Halk)**
- Wants: animated lines between the places people want to travel between, with a button to start connecting them; crowded districts that ask for a metro.
- Districts: each district's opinion of you (after OpenTTD's local authority ratings), what changed it today, and advertising campaigns. Districts that dislike you refuse new stops.
- Subsidies: the city offers 3× pay for links nobody serves yet.

**Simulation**
- People in 2,000 neighbourhood blocks travel between home and work; homes are drawn in green and workplaces in blue (the city-builder zone colours), bigger where more people live or work, with industries on yellow tiles. The menu can switch the city look to rooftops seen from above.
- Stop ratings (after OpenTTD): frequent, fast service with little waiting rates high; poorly rated stops get fewer riders and lose cargo.
- Day and night lines: day lines run 06:00 to 01:00, night lines 02:00 to 06:00; parked vehicles cost nothing to run.
- An industry view in People mode shows which industries feed which, and draws lines from a chosen industry to its nearest partners.
- Sound: soft synthesised effects (wooden taps, struck bars, a station bell, a distant ferry horn) made live with Web Audio; volume and mute in the menu.
- Districts grow when well served; industries raise or cut output, close, and new ones open. Industries need staff: a passenger line to their stop brings workers and raises output up to 1.2x, while one nobody can reach runs at half.
- 23 kinds of industry in four groups (farming and fishing, mining and scrap, industry, trade) in OpenTTD-style chains, including cotton to textile mills, dairies and fishing harbours to food plants, scrapyards to steelworks, and logistics centres.
- Company accounts: income and costs by category, profit or loss for every line, a bank loan. Tap the cash to open them.
- Settings: switch off staffing, timetables, ratings, district opinion, metro wishes, growth, industry changes, subsidies, terrain or upkeep, and pick Easy, Normal or Hard money.

## Files

- `play/index.html`: layout and styles. `manifest.webmanifest`, `sw.js` and `icons/` make it installable and playable offline.
- `js/sim.js`: the rules (no DOM; also runs in Node). Prices, speeds and capacities are in `MODES`, `STOPS` and `CFG` at the top.
- `js/main.js`: MapLibre map, build tools, interface, game loop, autosave.
- `js/i18n.js`: Turkish and English texts.
- `data/world.json`: built from the İzmir transit data pack by `tools/build_world.py`, with industries placed by `tools/build_industries.py` and `tools/add_industries.py`:
  - the street network (1,924 km), merged from every real bus and tram route;
  - 2,081 neighbourhood blocks (500 m) with residents and jobs, estimated from how many stops and lines serve each block;
  - 165 named districts, 88 industry sites (63 open at the start) placed near real towns (positions approximate, chosen for the game), the 8 real ferry piers, and the real rail lines for reference.

## Credits and licences

- The game's code is under the MIT licence (see LICENSE). The data in `data/` comes from the sources below and keeps their terms.
- Transit data: İzmir Büyükşehir Belediyesi Açık Veri Portalı (https://acikveri.bizizmir.com). Read the portal's licence before a public or paid release. Metro, tram and İZBAN data come from the operators' own sites, which state no licence.
- Map: © OpenStreetMap contributors (ODbL), OpenMapTiles, served by OpenFreeMap. Rendered with MapLibre GL JS.
- Streets the bus data doesn't cover, and the estimate of where people live and work (from buildings, shops and offices): © OpenStreetMap contributors (ODbL), from Geofabrik's Turkey extract. `.github/workflows/osm.yml` downloads it into `tools/osm/`; `tools/osm_merge.py` merges it into `data/world.json`.
- Elevation: Terrain Tiles on AWS (Mapzen), loaded in the browser. SRTM and GMTED2010 data courtesy of the U.S. Geological Survey, ETOPO1 courtesy of NOAA. See https://github.com/tilezen/joerd/blob/master/docs/attribution.md
- Population, jobs, fares, costs, industries and passenger numbers in the game are invented or estimated for play.
