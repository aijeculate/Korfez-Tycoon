class_name Logo
## The game's logo: a ferry crossing the gulf under a rising gold lira, on the dark board. The same drawing as the
## app icon (icon.png, icons/), kept here as SVG so the menu can draw it sharp at any size.

const SVG := '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 240 240"><clipPath id="t"><rect x="1" y="1" width="238" height="238" rx="54"/></clipPath><g clip-path="url(#t)"><rect width="240" height="240" fill="#0b0b0c"/><circle cx="166" cy="72" r="34" fill="#ffb020"/><circle cx="166" cy="72" r="27" fill="none" stroke="#a8711a" stroke-width="3"/><path d="M160 54V88C172 88 180 82 182 72M152 66 172 58M152 76 172 68" fill="none" stroke="#7a4f10" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"/><rect y="150" width="240" height="90" fill="#0c1c28"/><g transform="translate(0 14)"><path d="M48 132H192L178 150H62Z" fill="#f1f1ee"/><rect x="48" y="128" width="144" height="7" fill="#1D3C8F"/><path d="M70 128V108H170V128Z" fill="#f1f1ee"/><rect x="78" y="114" width="84" height="8" rx="2" fill="#0b0b0c" fill-opacity="0.75"/><rect x="112" y="88" width="14" height="20" fill="#1D3C8F"/><rect x="112" y="88" width="14" height="5" fill="#0b0b0c"/></g><rect x="142" y="176" width="48" height="5" rx="2.5" fill="#ffb020" fill-opacity="0.5"/><rect x="152" y="188" width="30" height="5" rx="2.5" fill="#ffb020" fill-opacity="0.3"/></g><rect x="1" y="1" width="238" height="238" rx="54" fill="none" stroke="#2b2b2e" stroke-width="2"/></svg>'
static var _cache := {}


static func tex(px: int) -> Texture2D:
	if _cache.has(px): return _cache[px]
	var img := Image.new()
	img.load_svg_from_string(SVG, px / 240.0)
	var t := ImageTexture.create_from_image(img)
	_cache[px] = t
	return t
