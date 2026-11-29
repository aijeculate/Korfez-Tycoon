# Körfez Tycoon

İzmir'in ulaşımı artık senin elinde. Gerçek sokak ağı üzerinde duraklar kur, otobüs ve tramvay hatları çiz, körfezin altından metro tüneli kaz, iskeleler arasında vapur işlet. Mahallelerde yaşayan ve iş yerlerine gitmek isteyen insanları taşı; çiftlikten fabrikaya, fabrikadan limana yük götür. Dağlar ve deniz maliyeti değiştirir, iyi bir aktarma ağı şehri büyütür.

Telefonda ve bilgisayarda tarayıcıdan oynanır, ücretsizdir. Türkçe ve İngilizce.

İzmir's transport is in your hands. Build stops on the real street network, draw bus and tram lines, dig metro tunnels under the bay and run ferries between the piers. Carry people from their neighbourhoods to their jobs, and haul cargo from farms to factories to the port. Hills and sea change what things cost, and good transfers make the network work.

Plays free in the browser on phone and PC. Turkish and English.

**Play:** https://aijeculate.github.io/Korfez-Tycoon/

## Run it

    python3 -m http.server      # in this folder, then open http://localhost:8000

Opening `index.html` straight from disk does not work, because browsers block module and data loading on `file://` pages.

## Put it on GitHub Pages

Push this folder to a repository, then Settings → Pages → Deploy from branch → `main` / root. No build step.

## What you can do

- Build bus stops, metro stations and piers; draw bus, tram, metro, ferry and truck lines on İzmir's real street network.
- Build roads and bridges; metro tunnels cost more under the sea and can't run too deep under mountains.
- Carry people from 2,000 neighbourhood blocks between home and work.
- Run 16 kinds of industry in OpenTTD-style chains: farms, olive groves, vineyards, forests, quarries, coal and iron mines, power stations, sawmills, a steel mill, factories, food plants, a toy factory, cement works, the port and hotels.
- Company screen: income and costs by category for today, yesterday and the week; profit or loss for every line; a bank loan.
- Subsidies: the city offers 3× pay for links nobody serves yet, like OpenTTD.

## Files

- `index.html`: layout and styles.
- `js/sim.js`: the rules (no DOM; also runs in Node). Prices, speeds and capacities are in `MODES`, `STOPS` and `CFG` at the top.
- `js/main.js`: MapLibre map, build tools, interface, game loop, autosave.
- `js/i18n.js`: Turkish and English texts.
- `data/world.json`: built from the İzmir transit data pack by `tools/build_world.py`, with industries placed by `tools/build_industries.py`:
  - the street network (1,924 km), merged from every real bus and tram route;
  - 2,081 neighbourhood blocks (500 m) with residents and jobs, estimated from how many stops and lines serve each block;
  - 165 named districts, 47 industries placed near 37 real towns (positions approximate, chosen for the game), the 8 real ferry piers, and the real rail lines for reference.

## Credits and licences

- The game's code is under the MIT licence (see LICENSE). The data in `data/` comes from the sources below and keeps their terms.
- Transit data: İzmir Büyükşehir Belediyesi Açık Veri Portalı (https://acikveri.bizizmir.com). Read the portal's licence before a public or paid release. Metro, tram and İZBAN data come from the operators' own sites, which state no licence.
- Map: © OpenStreetMap contributors (ODbL), OpenMapTiles, served by OpenFreeMap. Rendered with MapLibre GL JS.
- Elevation: Terrain Tiles on AWS (Mapzen), loaded in the browser. SRTM and GMTED2010 data courtesy of the U.S. Geological Survey, ETOPO1 courtesy of NOAA. See https://github.com/tilezen/joerd/blob/master/docs/attribution.md
- Population, jobs, fares, costs, industries and passenger numbers in the game are invented or estimated for play.
