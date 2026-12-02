class_name Icon
## Line icons drawn from small SVGs (24 x 24, stroked), coloured and sized on request and cached.

const S := 'fill="none" stroke="C" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"'
const F := 'fill="C"'
const SVG := {
	"pause": '<rect x="6" y="4" width="4" height="16" rx="1" F/><rect x="14" y="4" width="4" height="16" rx="1" F/>',
	"play": '<path d="M7 4.5v15a1 1 0 0 0 1.5.86l12-7.5a1 1 0 0 0 0-1.72l-12-7.5A1 1 0 0 0 7 4.5z" F/>',
	"close": '<path d="M6 6l12 12M18 6 6 18" S/>',
	"menu": '<circle cx="5" cy="12" r="2" F/><circle cx="12" cy="12" r="2" F/><circle cx="19" cy="12" r="2" F/>',
	"find": '<circle cx="10.5" cy="10.5" r="6" S/><path d="M15 15l5 5" S/>',
	"build": '<path d="M4 20l8-8M13 5l6 6-3 3-6-6zM10 8l3-3" S/>',
	"people": '<circle cx="9" cy="8" r="3.2" S/><path d="M3 20c0-3.5 2.7-6 6-6s6 2.5 6 6" S/><circle cx="17" cy="9" r="2.4" S/><path d="M16 14c2.8 0 5 2 5 5" S/>',
	"stop": '<path d="M7 21V3" S/><rect x="7" y="3" width="11" height="8" rx="1.5" S/><path d="M10 7h5" S/>',
	"line": '<circle cx="5" cy="18" r="2.4" S/><circle cx="19" cy="6" r="2.4" S/><path d="M7 16.5 17 7.5" S/>',
	"list": '<path d="M8 6h12M8 12h12M8 18h12" S/><circle cx="4" cy="6" r="1.2" F/><circle cx="4" cy="12" r="1.2" F/><circle cx="4" cy="18" r="1.2" F/>',
	"wants": '<path d="M4 17c4-8 12-8 16 0" S/><path d="M17 13l3 4-4 1" S/><circle cx="4" cy="17" r="1.6" F/>',
	"districts": '<path d="M12 21s-6-5.6-6-11a6 6 0 0 1 12 0c0 5.4-6 11-6 11z" S/><circle cx="12" cy="10" r="2.2" S/>',
	"inds": '<path d="M3 20V10l5 3V10l5 3V6h4l1 14z" S/><path d="M3 20h18" S/>',
	"subs": '<circle cx="12" cy="12" r="8" S/><path d="M12 7v10M9.5 9.5c0-1.2 1.1-2 2.5-2s2.5.8 2.5 2-1.1 1.8-2.5 2.2-2.5 1-2.5 2.3 1.1 2 2.5 2 2.5-.8 2.5-2" S/>',
	"plus": '<path d="M12 5v14M5 12h14" S/>',
	"minus": '<path d="M5 12h14" S/>',
	"undo": '<path d="M9 14 4 9l5-5" S/><path d="M4 9h10a6 6 0 0 1 0 12h-3" S/>',
	"check": '<path d="M5 12.5l4.5 4.5L19 7" S/>',
	"city": '<path d="M3 21V11l5-3v13M8 21V5l7-2v18M15 21V9l6 3v9" S/><path d="M2 21h20" S/>',
	"save": '<path d="M5 3h11l3 3v15H5z" S/><path d="M8 3v6h8V3M8 21v-7h8v7" S/>',
	"load": '<path d="M3 7h6l2 2h10v10H3z" S/>',
	"settings": '<circle cx="12" cy="12" r="3" S/><path d="M12 2v3M12 19v3M2 12h3M19 12h3M4.9 4.9l2.1 2.1M17 17l2.1 2.1M4.9 19.1 7 17M17 7l2.1-2.1" S/>',
	"export": '<path d="M12 15V3M7 8l5-5 5 5" S/><path d="M4 14v6h16v-6" S/>',
	"import": '<path d="M12 3v12M7 10l5 5 5-5" S/><path d="M4 14v6h16v-6" S/>',
	"trash": '<path d="M4 7h16M10 11v6M14 11v6M6 7l1 13h10l1-13M9 7V4h6v3" S/>',
	"exit": '<path d="M14 4h5v16h-5M10 8l-4 4 4 4M6 12h10" S/>',
	"info": '<circle cx="12" cy="12" r="9" S/><path d="M12 11v6" S/><circle cx="12" cy="7.5" r="1.2" F/>',
	"money": '<rect x="3" y="6" width="18" height="12" rx="2" S/><circle cx="12" cy="12" r="2.6" S/>',
	"BUS": '<rect x="4" y="3" width="16" height="15" rx="3" S/><path d="M4 11h16M7 21v-3M17 21v-3" S/><circle cx="8" cy="14.5" r="1" F/><circle cx="16" cy="14.5" r="1" F/>',
	"TRAM": '<rect x="5" y="6" width="14" height="13" rx="3" S/><path d="M9 3h6M12 3v3M5 13h14M8 22l1.5-3M16 22l-1.5-3" S/>',
	"METRO": '<rect x="4" y="4" width="16" height="14" rx="4" S/><path d="M4 12h16M7 21l2-3M17 21l-2-3" S/><circle cx="8.5" cy="15" r="1" F/><circle cx="15.5" cy="15" r="1" F/>',
	"TRAIN": '<rect x="5" y="3" width="14" height="15" rx="2" S/><path d="M5 10h14M9 6h6M3 21h18M8 18l-2 3M16 18l2 3" S/>',
	"FERRY": '<path d="M3 15h18l-3 5H6z" S/><path d="M6 15V9h12v6M9 9V6h6v3" S/>',
	"SHIP": '<path d="M3 16h18l-2.5 4h-13z" S/><path d="M5 16v-4h4v4M10 16v-6h4v6M15 16v-3h4v3" S/>',
	"TRUCK": '<rect x="2" y="6" width="12" height="10" rx="1" S/><path d="M14 9h4l3 3v4h-7" S/><circle cx="6" cy="18" r="2" S/><circle cx="17" cy="18" r="2" S/>',
	"AIR": '<path d="M2 14l8-2 2-8 2 1-1 7 7 3v2l-7-1-1 5-2-1z" S/>',
	"road": '<path d="M7 21V3" S/><rect x="7" y="3" width="11" height="8" rx="1.5" S/>',
	"metro": '<rect x="4" y="4" width="16" height="16" rx="3" S/><path d="M8 16V8l4 5 4-5v8" S/>',
	"rail": '<path d="M7 3l-3 18M17 3l3 18M5 8h14M4.5 13h15M4 18h16" S/>',
	"pier": '<path d="M12 3v15M8 7h8M5 13a7 7 0 0 0 14 0" S/>',
	"truck": '<path d="M3 20V8l9-5 9 5v12" S/><path d="M7 20v-7h10v7" S/>',
	"airport": '<path d="M2 14l8-2 2-8 2 1-1 7 7 3v2l-7-1-1 5-2-1z" S/>',
	"road_tool": '<path d="M8 21 11 3M16 21 13 3M12 7v2M12 13v2M12 18v2" S/>',
	"back": '<path d="M15 5l-7 7 7 7" S/>',
	"next": '<path d="M9 5l7 7-7 7" S/>',
	"loan": '<path d="M4 10l8-5 8 5M5 10v8M9.5 10v8M14.5 10v8M19 10v8M3 20h18" S/>',
	"pad": '<rect x="2" y="7" width="20" height="11" rx="5" S/><path d="M7 10.5v4M5 12.5h4" S/><circle cx="16" cy="11.5" r="1" F/><circle cx="18" cy="13.5" r="1" F/>',
}
static var _cache := {}


static func tex(name: String, px := 22, col := Color("#e9edf1")) -> Texture2D:
	var key := "%s|%d|%s" % [name, px, col.to_html(false)]
	if _cache.has(key): return _cache[key]
	var c := "#" + col.to_html(false)
	var body: String = SVG.get(name, SVG["info"]).replace(" S/>", " " + S + "/>").replace(" F/>", " " + F + "/>").replace('"C"', '"%s"' % c)
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24">%s</svg>' % body
	var img := Image.new()
	img.load_svg_from_string(svg, px / 24.0)
	var t := ImageTexture.create_from_image(img)
	_cache[key] = t
	return t


static func attach(b: Button, name: String, px := 22, col := Color("#e9edf1")) -> void:
	b.icon = tex(name, px, col); b.expand_icon = false
