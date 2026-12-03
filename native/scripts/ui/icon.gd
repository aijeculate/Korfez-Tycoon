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
	"stop": '<path d="M6.5 22V13" S/><rect x="3" y="2" width="16" height="11" rx="2.2" S/><rect x="7.2" y="4.6" width="7.6" height="5.6" rx="1.2" F/><path d="M8.6 12.2v.3M13.4 12.2v.3" S/>',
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
	"BUS": '<rect x="4.5" y="2.5" width="15" height="16.5" rx="3" S/><rect x="6.8" y="5.2" width="10.4" height="6" rx="1.2" S/><path d="M9 3.6h6" S/><circle cx="8.3" cy="15.2" r="1.15" F/><circle cx="15.7" cy="15.2" r="1.15" F/><path d="M7.2 19v2.2M16.8 19v2.2" S/>',
	"TRAM": '<path d="M9 1.8l3 2.2 3-2.2M12 4v2" S/><rect x="5" y="6" width="14" height="13.5" rx="3" S/><rect x="7.2" y="8.4" width="9.6" height="5" rx="1.2" S/><circle cx="8.8" cy="16.4" r="1.1" F/><circle cx="15.2" cy="16.4" r="1.1" F/><path d="M7.5 22.5l1.5-3M16.5 22.5l-1.5-3" S/>',
	"METRO": '<path d="M4.5 18V9a6.5 6.5 0 0 1 6.5-6.5h2A6.5 6.5 0 0 1 19.5 9v9z" S/><path d="M6.6 10.8a4.4 4.4 0 0 1 4.4-4.4h2a4.4 4.4 0 0 1 4.4 4.4z" S/><circle cx="8.6" cy="14.6" r="1.15" F/><circle cx="15.4" cy="14.6" r="1.15" F/><path d="M8 22l1.6-4M16 22l-1.6-4" S/>',
	"TRAIN": '<path d="M6 19V7.5L9 3h6l3 4.5V19z" S/><path d="M8 8.5h8v4H8z" S/><circle cx="9" cy="15.6" r="1.1" F/><circle cx="15" cy="15.6" r="1.1" F/><path d="M3 22h18M8.5 19l-1.5 3M15.5 19l1.5 3" S/>',
	"FERRY": '<path d="M2.8 14.5h18.4l-2.6 4.5H5.4z" S/><path d="M6 14.5V10h12v4.5M8.5 10V7h7v3" S/><path d="M14 7V4h2.4v3" S/><path d="M2.5 21.5c1.6 0 1.6-1 3.2-1s1.6 1 3.2 1 1.6-1 3.1-1 1.6 1 3.2 1 1.6-1 3.2-1 1.6 1 3.1 1" S/>',
	"SHIP": '<path d="M2.5 15h19l-2.5 4.5H5z" S/><path d="M5 15v-3.5h4.5V15M9.5 15V9h5v6M14.5 15v-3h4.5v3" S/><path d="M2.5 22c1.6 0 1.6-1 3.2-1s1.6 1 3.2 1 1.6-1 3.1-1 1.6 1 3.2 1 1.6-1 3.2-1 1.6 1 3.1 1" S/>',
	"TRUCK": '<rect x="2" y="5.5" width="12.5" height="10.5" rx="1.2" S/><path d="M14.5 8.5h3.8l3.2 3.6V16h-7" S/><circle cx="6.5" cy="17.8" r="2" S/><circle cx="17.2" cy="17.8" r="2" S/>',
	"AIR": '<path d="M11 2.5h2l.5 7.2 7.5 4.2v2.1l-7.6-2.1-.4 5 2.4 1.8v1.6L12 21.4l-3.4.9v-1.6l2.4-1.8-.4-5-7.6 2.1v-2.1l7.5-4.2z" F/>',
	"road": '<path d="M6.5 22V13" S/><rect x="3" y="2" width="16" height="11" rx="2.2" S/><rect x="7.2" y="4.6" width="7.6" height="5.6" rx="1.2" F/><path d="M8.6 12.2v.3M13.4 12.2v.3" S/>',
	"metro": '<circle cx="12" cy="12" r="9.5" S/><path d="M7.5 16.5v-9l4.5 6 4.5-6v9" S/>',
	"rail": '<rect x="6" y="2.5" width="12" height="14" rx="3" S/><path d="M6 10h12M9.5 5.5h5" S/><circle cx="9" cy="13.2" r="1" F/><circle cx="15" cy="13.2" r="1" F/><path d="M8.5 16.5 6 21.5M15.5 16.5l2.5 5M7.2 19h9.6" S/>',
	"pier": '<circle cx="12" cy="4.6" r="2" S/><path d="M12 6.6V21M8 10h8M4.5 14.5c0 3.8 3.4 6.5 7.5 6.5s7.5-2.7 7.5-6.5M4.5 14.5l-1.5 1.8M19.5 14.5l1.5 1.8" S/>',
	"truck": '<path d="M2.5 21V9.5l9.5-6 9.5 6V21" S/><rect x="7" y="13" width="10" height="8" S/><path d="M7 16.5h10" S/>',
	"airport": '<path d="M11 2.5h2l.5 7.2 7.5 4.2v2.1l-7.6-2.1-.4 5 2.4 1.8v1.6L12 21.4l-3.4.9v-1.6l2.4-1.8-.4-5-7.6 2.1v-2.1l7.5-4.2z" F/>',
	"road_tool": '<path d="M8 21 11 3M16 21 13 3M12 7v2M12 13v2M12 18v2" S/>',
	"xfer": '<path d="M4 8.5h15M15 4.5l4 4-4 4M20 15.5H5M9 11.5l-4 4 4 4" S/>',
	"chev_down": '<path d="M6 9l6 6 6-6" S/>',
	"chev_up": '<path d="M6 15l6-6 6 6" S/>',
	"back": '<path d="M15 5l-7 7 7 7" S/>',
	"next": '<path d="M9 5l7 7-7 7" S/>',
	"loan": '<path d="M4 10l8-5 8 5M5 10v8M9.5 10v8M14.5 10v8M19 10v8M3 20h18" S/>',
	"pad": '<rect x="2" y="7" width="20" height="11" rx="5" S/><path d="M7 10.5v4M5 12.5h4" S/><circle cx="16" cy="11.5" r="1" F/><circle cx="18" cy="13.5" r="1" F/>',
	"events": '<path d="M12 2.8l2.7 5.6 6.1.8-4.4 4.3 1.1 6.1L12 16.7l-5.5 2.9 1.1-6.1-4.4-4.3 6.1-.8z" S/>',
	"ev_match": '<circle cx="12" cy="12" r="9" S/><path d="M12 8l3 2.2-1.1 3.5h-3.8L9 10.2z" F/><path d="M12 8V3.5M15 10.2l4.2-1.5M13.9 13.7l2.6 3.7M10.1 13.7l-2.6 3.7M9 10.2 4.8 8.7" S/>',
	"ev_fair": '<path d="M3 20.5h18M4.5 20.5 12 5l7.5 15.5M12 5V2.5l3 1.2-3 1.2M9 20.5l3-6 3 6" S/>',
	"ev_concert": '<path d="M9 18V5.5l11-2.5V15.5" S/><circle cx="6.5" cy="18" r="2.8" F/><circle cx="17.5" cy="15.5" r="2.8" F/>',
	"ev_storm": '<path d="M7 16.5a4.5 4.5 0 0 1-.6-9 6 6 0 0 1 11.4 1.5A3.8 3.8 0 0 1 17.5 16.5" S/><path d="M12.5 12l-2.5 4.5h3.5L11 21" S/>',
	"cat_agri": '<path d="M12 21V11" S/><path d="M12 11C12 6.5 8.5 4 4 4c0 4.5 3.5 7 8 7zM12 13c0-4 3-6.5 7.5-6.5 0 4-3 6.5-7.5 6.5z" F/>',
	"cat_mine": '<path d="M4.5 7.5C8 3.8 16 3.8 19.5 7.5" S/><path d="M12 5.2 6 21" S/><path d="M14.5 21l3-8 3 1.2" S/>',
	"cat_make": '<path d="M3 21V10.5l5 3v-3l5 3V6h4.5l1 15z" F/>',
	"cat_trade": '<path d="M3.5 7.5 12 3l8.5 4.5v9L12 21l-8.5-4.5z" S/><path d="M3.5 7.5 12 12l8.5-4.5M12 12v9" S/>',
}
static var _cache := {}


static func tex(name: String, px := 22, col := Color("#e9edf1")) -> Texture2D:
	px = roundi(px * UI.k)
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
