class_name Defs
## Game rules: vehicles, stops, cargo, industries, events. Mirrors the constants at the top of js/sim.js,
## with numbers cut down to game size: a busy line needs a handful of vehicles, not thirty.

# capacities are real ones (a 12 m bus about 90, a tram about 285, a four-car metro about 1,000); demand is scaled
# down instead, so fewer of them carry a city's trips. A train is passenger cars and freight wagons together.
const MODES := {
	"BUS":   {"color": "#D71920", "cap": 90,   "speed": 330, "veh": 14000,  "run": 300,  "stop": "road",  "trackKm": 0,     "prefix": "",  "pax": true},
	"TRAM":  {"color": "#3DA548", "cap": 285,  "speed": 430, "veh": 70000,  "run": 800,  "stop": "road",  "trackKm": 35000, "prefix": "T", "pax": true},
	"METRO": {"color": "#2A52A3", "cap": 1000, "speed": 750, "veh": 200000, "run": 2200, "stop": "metro", "trackKm": 90000, "prefix": "M", "pax": true},
	"TRAIN": {"color": "#7A3E9D", "cap": 600,  "speed": 900, "veh": 240000, "run": 2400, "stop": "rail",  "trackKm": 45000, "prefix": "B", "pax": true, "cargo": true, "ccap": 160},
	"FERRY": {"color": "#1D3C8F", "cap": 400,  "speed": 380, "veh": 80000,  "run": 1000, "stop": "pier",  "trackKm": 0,     "prefix": "V", "pax": true},
	"SHIP":  {"color": "#2F7F86", "cap": 0,    "speed": 300, "veh": 120000, "run": 900,  "stop": "pier",  "trackKm": 0,     "prefix": "G", "cargo": true, "ccap": 500},
	"TRUCK": {"color": "#8A5A1F", "cap": 25,   "speed": 380, "veh": 11000,  "run": 70,   "stop": "truck", "trackKm": 0,     "prefix": "K", "cargo": true, "ccap": 25},
}
const MODE_ORDER := ["BUS", "TRAM", "METRO", "TRAIN", "FERRY", "SHIP", "TRUCK"]
const STOPS := {
	"road":    {"cost": 3000,   "radius": 450},
	"truck":   {"cost": 4000,   "radius": 600},     # loading bay: serves industries and markets, never passengers
	"metro":   {"cost": 60000,  "radius": 800},
	"rail":    {"cost": 45000,  "radius": 800},     # railway station: passengers, and freight from industries within reach
	"pier":    {"cost": 25000,  "radius": 600},
	"airport": {"cost": 400000, "radius": 1000},
}
const WALK := {"road": 350, "metro": 600, "rail": 600, "pier": 900, "airport": 900}
const PLANE := {"cap": 180, "price": 600000, "run": 3000, "speed": 800, "board": 120, "visible": 14, "slow": 3}
const DEFAULT_OPT := {"economy": "normal", "events": true, "hours": true, "workers": true, "timetable": true, "ratings": true, "reputation": true,
	"metroWish": true, "growth": true, "industryChange": true, "subsidies": true, "terrain": true, "upkeep": true}
const INCOME := {"easy": 3.5, "normal": 2.0, "hard": 1.0}
const CFG := {
	"startMoney": 1500000, "startTime": 360.0,
	"trips": 170.0,           # trip wishes per game minute across a city at peak factor 1 (the web game had 700)
	"patience": 90.0, "fareBase": 2.5, "fareKm": 0.6,
	"group": 8, "served": 0.6,
	"roadKm": 28000, "roadSnap": 170.0, "walk": 350.0, "dwell": 0.4,
	"goodsJobs": 600, "staffPerJob": 0.2,
	"holdMax": 12.0, "processRate": 1.2, "storeCap": 300.0,
	"maxLoan": 2000000, "loanStep": 100000, "interestDay": 0.004,
	"upkeepDay": {"road": 300, "truck": 300, "metro": 4000, "rail": 2500, "pier": 2000, "airport": 15000},
	"trackUpkeepKm": {"METRO": 3000, "TRAM": 1200, "TRAIN": 1500}, "roadUpkeepKm": 500,
	"repBuild": -200, "wishPop": 3600,
	"subMult": 3, "subOffer": 2880, "subLast": 4320, "subEvery": 240, "subMax": 3,
	"metroGrade": 0.07, "metroDeep": 220.0, "railGrade": 0.035,
	"roadGrade": 0.14, "bridge": 6,
}
const CARGO := {
	"produce": [10, 1.5], "olives": [11, 1.6], "grapes": [12, 1.7], "wood": [7, 1.2], "stone": [6, 1.0], "coal": [6, 1.0], "ore": [7, 1.1],
	"steel": [14, 2.0], "food": [16, 2.2], "goods": [16, 2.2], "cotton": [11, 1.6], "milk": [12, 1.8], "fish": [13, 1.9], "scrap": [6, 1.0],
}
const INDUSTRY := {
	"farm": {"cat": "agri", "out": ["produce"], "rate": 1.0, "jobs": 120}, "greenhouse": {"cat": "agri", "out": ["produce"], "rate": 1.3, "jobs": 160},
	"olive": {"cat": "agri", "out": ["olives"], "rate": 0.8, "jobs": 80}, "vineyard": {"cat": "agri", "out": ["grapes"], "rate": 0.8, "jobs": 90},
	"cotton": {"cat": "agri", "out": ["cotton"], "rate": 1.0, "jobs": 110}, "dairy": {"cat": "agri", "out": ["milk"], "rate": 1.0, "jobs": 100},
	"fishery": {"cat": "agri", "out": ["fish"], "rate": 0.8, "jobs": 70}, "forest": {"cat": "agri", "out": ["wood"], "rate": 1.0, "jobs": 80},
	"quarry": {"cat": "mine", "out": ["stone"], "rate": 1.2, "jobs": 150}, "coalmine": {"cat": "mine", "out": ["coal"], "rate": 1.5, "jobs": 300},
	"oremine": {"cat": "mine", "out": ["ore"], "rate": 1.2, "jobs": 250}, "scrapyard": {"cat": "mine", "out": ["scrap"], "rate": 1.0, "jobs": 120},
	"power": {"cat": "make", "in": ["coal"], "jobs": 250}, "sawmill": {"cat": "make", "in": ["wood"], "out": ["goods"], "jobs": 150},
	"steel": {"cat": "make", "in": ["ore", "scrap"], "out": ["steel"], "jobs": 800}, "factory": {"cat": "make", "in": ["produce", "steel"], "out": ["goods"], "jobs": 900},
	"food": {"cat": "make", "in": ["produce", "olives", "grapes", "milk", "fish"], "out": ["food"], "jobs": 500},
	"textile": {"cat": "make", "in": ["cotton"], "out": ["goods"], "jobs": 700}, "toys": {"cat": "make", "in": ["wood", "steel"], "out": ["goods"], "jobs": 400},
	"cement": {"cat": "make", "in": ["stone", "coal"], "out": ["goods"], "jobs": 300},
	"port": {"cat": "trade", "in": ["goods", "food", "steel"], "jobs": 1500}, "logistics": {"cat": "trade", "in": ["goods", "food"], "jobs": 600},
	"hotel": {"cat": "trade", "in": ["food", "fish"], "guests": true, "jobs": 500},
}
const BOOK := ["fares", "cargo", "air", "subsidy", "build", "vehicles", "running", "upkeep", "ads", "interest"]
const REP_BANDS := [[-400, "atrocious"], [-200, "veryPoor"], [0, "poor"], [200, "mediocre"], [400, "good"], [600, "veryGood"], [800, "excellent"], [1001, "outstanding"]]
const ADS := {"small": {"cost": 25000, "gain": 120, "reach": 0}, "medium": {"cost": 70000, "gain": 260, "reach": 3000}, "large": {"cost": 180000, "gain": 450, "reach": 6000}}
const HOUR := [0.12, 0.08, 0.06, 0.06, 0.1, 0.3, 0.7, 1.35, 1.5, 1.2, 0.9, 0.85, 0.95, 0.95, 0.9, 0.95, 1.15, 1.45, 1.5, 1.2, 0.9, 0.7, 0.5, 0.3]
const SEA := 0.5

# what changes from city to city: the airport, where flights go, event venues
const CITIES := {
	"izmir": {
		"name": "İzmir", "airport": {"name": "Adnan Menderes", "lon": 27.15695, "lat": 38.29239},
		"start": [27.135, 38.43], "people": "4,4 milyon",
		"flights": [{"id": "ist", "km": 330, "deg": 15}, {"id": "ank", "km": 520, "deg": 75}, {"id": "ayt", "km": 300, "deg": 125},
			{"id": "tzx", "km": 1060, "deg": 70}, {"id": "diy", "km": 1050, "deg": 100}, {"id": "ber", "km": 1880, "deg": 330}],
		"events": {
			"match": {"crowd": 18000, "hours": 2, "at": [17, 19, 20], "venues": [["Gürsel Aksel Stadyumu", 27.0760, 38.3968], ["İzmir Atatürk Stadyumu", 27.1781, 38.4350], ["Alsancak Mustafa Denizli Stadyumu", 27.1513, 38.4372]]},
			"fair": {"crowd": 30000, "hours": 10, "at": [11], "venues": [["Kültürpark, İzmir Enternasyonal Fuarı", 27.1447, 38.4278], ["Fuar İzmir, Gaziemir", 27.1239, 38.3481]]},
			"concert": {"crowd": 9000, "hours": 3, "at": [20, 21], "venues": [["Kültürpark Açıkhava Tiyatrosu", 27.1468, 38.4314], ["Gündoğdu Meydanı", 27.1393, 38.4357], ["Karşıyaka Çarşı", 27.1176, 38.4566]]},
			"storm": {"crowd": 0, "hours": 8, "at": [5, 13, 18], "venues": [["İzmir Körfezi", 27.06, 38.45]]},
		},
	},
	"istanbul": {
		"name": "İstanbul", "airport": {"name": "Sabiha Gökçen", "lon": 29.3093, "lat": 40.8986},
		"start": [28.98, 41.03], "people": "15,7 milyon",
		"flights": [{"id": "izm", "km": 330, "deg": 195}, {"id": "ank", "km": 350, "deg": 105}, {"id": "ayt", "km": 480, "deg": 170},
			{"id": "tzx", "km": 900, "deg": 85}, {"id": "lon", "km": 2500, "deg": 300}, {"id": "dxb", "km": 3000, "deg": 120}],
		"events": {
			"match": {"crowd": 30000, "hours": 2, "at": [17, 19, 20], "venues": [["Ülker Stadyumu, Kadıköy", 29.0368, 40.9876], ["Tüpraş Stadyumu, Beşiktaş", 28.9946, 41.0393], ["RAMS Park, Seyrantepe", 28.9907, 41.1031]]},
			"fair": {"crowd": 35000, "hours": 10, "at": [11], "venues": [["İstanbul Fuar Merkezi, Yeşilköy", 28.8236, 40.9787], ["Lütfi Kırdar, Harbiye", 28.9888, 41.0444]]},
			"concert": {"crowd": 12000, "hours": 3, "at": [20, 21], "venues": [["Harbiye Açıkhava Tiyatrosu", 28.9893, 41.0453], ["Yenikapı Miting Alanı", 28.9560, 41.0030], ["Küçükçiftlik Park", 28.9917, 41.0436]]},
			"storm": {"crowd": 0, "hours": 8, "at": [5, 13, 18], "venues": [["İstanbul Boğazı", 29.05, 41.08]]},
		},
	},
}
const CITY_ORDER := ["izmir", "istanbul"]


static func rep_band(r: float) -> String:
	for b in REP_BANDS:
		if r < b[0]: return b[1]
	return "outstanding"


static func on_road(kind: String) -> bool:
	return kind == "road" or kind == "truck"


## A loading bay, a railway station or a pier: takes cargo from industries in reach.
static func freight_stop(kind: String) -> bool:
	return kind == "truck" or kind == "rail" or kind == "pier"


static func pax_stop(kind: String) -> bool:
	return kind != "truck"


static func color(mode: String) -> Color:
	return Color(MODES[mode]["color"])
