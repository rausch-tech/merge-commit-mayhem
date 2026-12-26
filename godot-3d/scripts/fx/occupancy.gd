class_name Occupancy
extends RefCounted

# Renders the footprints of all furniture into a small top-down texture. Floors
# use it as contact shade, the flood uses it so that furniture keeps a dark
# outline in the lava.

const PER_METRE: float = 10.0
# Halo width in metres -> brightness, widest first.
const STEPS: Array = [[0.46, 0.14], [0.34, 0.30], [0.22, 0.52], [0.11, 0.78], [0.0, 1.0]]
const FLAT: PackedStringArray = ["rug", "picture_frame", "mug", "keyboard", "lamp_desk", "monitor"]

static func make(map: Dictionary, size: Vector2) -> Texture2D:
	var img := Image.create(maxi(int(size.x * PER_METRE), 4), maxi(int(size.y * PER_METRE), 4), false, Image.FORMAT_L8)
	var rects: Array[Rect2] = []
	for o in map.get("mapObjects", []):
		if not FLAT.has(str(o.get("kind", ""))):
			rects.append(PropFactory.footprint(o))
	for step in STEPS:
		var c := Color(step[1], step[1], step[1])
		for r in rects:
			var g: Rect2 = r.grow(step[0])
			img.fill_rect(Rect2i(Vector2i(g.position * PER_METRE), Vector2i(g.size * PER_METRE)), c)
	return ImageTexture.create_from_image(img)
