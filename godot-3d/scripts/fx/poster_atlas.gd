class_name PosterAtlas
extends Control

# Draws all posters once into a texture. Large type only: at game distance a
# poster is about 50 pixels wide.

const COLS: int = 8
const OFFICE: int = 16        # the first posters hang in offices
const COUNT: int = 32         # the rest in the data centre
const CELL: Vector2 = Vector2(128, 176)
const BOARD_Y: float = 352.0
const BOARD: Vector2 = Vector2(256, 160)
const SIZE: Vector2 = Vector2(1024, 896)

const _TEXTS: Array = [
	["ES IST", "IMMER", "DNS", "f3f0e8", "16233f", "3aa0ff"],
	["404", "KAFFEE", "", "ffb347", "2b1608", "fff1d6"],
	["LGTM", "", "+1", "1f8f5f", "f2fff6", "b8ffd9"],
	["KEEP", "CALM", "REVERT", "c62f2f", "fff4ec", "ffd0b8"],
	["TAGE OHNE", "0", "INCIDENT", "ffd23c", "1c1a12", "1c1a12"],
	["rm -rf", "NEIN", "", "14161f", "5dff8f", "ff5a5a"],
	["TODO:", "POSTER", "", "e9ebf2", "5a6070", "a2a9bb"],
	["418", "TEEKANNE", "", "3bb7a6", "f3fffc", "0f3a35"],
	["99 %", "FERTIG", "", "7b4bd6", "ffffff", "ffd23c"],
	["SCRUM", "BRUMM", "", "f07b3f", "fff6e8", "3b1c0c"],
	["CACHE", "LEEREN!", "", "e85d9e", "fff3fa", "3c0f26"],
	["YAML", "JAMMERT", "", "24507a", "f0f7ff", "ffd23c"],
	["FREITAG", "KEIN", "DEPLOY", "e8e2d0", "b3261e", "b3261e"],
	["LAVA", "PROD IST", "", "1b0a08", "ff7a1f", "ffd08a"],
	["BACKUP?", "WELCHES", "", "2c3140", "ffd8a8", "ff8f5a"],
	["GIT", "BLAME", "DICH", "f6c945", "2a2210", "8a5a00"],
	["RAID IST", "KEIN", "BACKUP", "f2f5f8", "123048", "e2572b"],
	["KABEL", "NICHT", "ZIEHEN!", "ffc21a", "17150c", "c62f2f"],
	["DIE CLOUD", "IST", "HIER", "2f8fd6", "f4fbff", "ffe27a"],
	["TRAUTES", "::1", "HEIM", "1f6f5c", "effff8", "ffd23c"],
	["KEIN", "PING", "KEIN PONG", "101722", "59e3ff", "ffffff"],
	["NUR MIT", "sudo", "EINTRETEN", "11151d", "f2f5f8", "5dff8f"],
	["BITTE", "KÜHL", "BLEIBEN", "bfeeff", "0d3e55", "0a7fb0"],
	["UPTIME", "99,9", "GEFÜHLT", "f2f5f8", "26303c", "1f9d63"],
	["TCP?", "SYN", "ACK!", "6a45c9", "ffffff", "ffd23c"],
	["DOPPELTER", "BODEN", "", "d9dee3", "2a3440", "e2572b"],
	["GEHÖR-", "SCHUTZ", "", "1d63c4", "ffffff", "ffffff"],
	["VORSICHT", "LAVA", "", "ffb51f", "201405", "c4300f"],
	["WER LÜFTET", "FLIEGT", "", "e9eef2", "8c1f1f", "c62f2f"],
	["TAGE SEIT", "DNS", "0", "f7d13d", "1c1a12", "b3261e"],
	["NUR LESEN", "R-X", "", "2b3644", "dfe8f0", "ff9a4a"],
	["RACK 42", "ANTWORT", "AUF ALLES", "0f2a24", "7dffcf", "ffffff"],
]

static func make(parent: Node) -> Texture2D:
	var vp := SubViewport.new()
	vp.name = "PosterAtlas"
	vp.size = Vector2i(SIZE)
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	parent.add_child(vp)
	var c := PosterAtlas.new()
	c.size = SIZE
	vp.add_child(c)
	return vp.get_texture()

static func poster(l: RoomLayers, center: Vector3, w: float, index: int, cut: float) -> void:
	var h: float = w * CELL.y / CELL.x
	var uv := Rect2(_cell(index) / SIZE, CELL / SIZE)
	_panel(l, center, Vector2(w, h), uv, cut)

# The second half sits below the whiteboards.
static func _cell(index: int) -> Vector2:
	var y: float = int(index / float(COLS)) * CELL.y
	return Vector2((index % COLS) * CELL.x, y if index < OFFICE else y + BOARD.y)

static func board(l: RoomLayers, center: Vector3, w: float, index: int, cut: float) -> void:
	var uv := Rect2((index % 4) * BOARD.x / SIZE.x, BOARD_Y / SIZE.y, BOARD.x / SIZE.x, BOARD.y / SIZE.y)
	_panel(l, center, Vector2(w, w * BOARD.y / BOARD.x), uv, cut)

static func _panel(l: RoomLayers, c: Vector3, size: Vector2, uv: Rect2, cut: float) -> void:
	var hx: float = size.x * 0.5
	var hy: float = size.y * 0.5
	var z: float = c.z + 0.03
	var uv2 := Vector2(cut, WallBuilder.FULL) if cut != 0.0 else Vector2.ZERO
	var frame := Color(0.10, 0.10, 0.13, 0.0)
	l.mounted.box(Vector3(c.x, c.y, c.z + 0.012), Vector3(size.x + 0.05, size.y + 0.05, 0.03), frame, uv2)
	l.posters.quad(Vector3(c.x - hx, c.y - hy, z), Vector3(c.x + hx, c.y - hy, z),
		Vector3(c.x + hx, c.y + hy, z), Vector3(c.x - hx, c.y + hy, z), Color(1, 1, 1, 0.5), uv2, uv)

func _draw() -> void:
	var font: Font = ThemeDB.fallback_font
	for i in COUNT:
		var o: Vector2 = _cell(i)
		var t: Array = _TEXTS[i]
		var bg := Color(str(t[3]))
		var fg := Color(str(t[4]))
		var hi := Color(str(t[5]))
		draw_rect(Rect2(o, CELL), bg)
		_motif(i, o, fg, hi, bg)
		draw_rect(Rect2(o + Vector2(5, 5), CELL - Vector2(10, 10)), Color(fg, 0.35), false, 2.0)
		_fit(font, str(t[0]), o + Vector2(0, 14), 118.0, 44, fg)
		if str(t[1]) != "":
			_fit(font, str(t[1]), o + Vector2(0, 62), 112.0, 78 if str(t[1]).length() < 3 else 40, hi if i != 4 else fg)
		if str(t[2]) != "":
			_fit(font, str(t[2]), o + Vector2(0, 122), 112.0, 38, fg)
	for i in 4:
		_board(i, Vector2(i * BOARD.x, BOARD_Y), font)

func _fit(font: Font, text: String, top: Vector2, width: float, max_size: int, col: Color) -> void:
	var fs: int = max_size
	while fs > 10 and font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > width:
		fs -= 2
	var pos := top + Vector2(0, font.get_ascent(fs))
	draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, CELL.x, fs, 3, col)
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, CELL.x, fs, col)

func _motif(i: int, o: Vector2, fg: Color, hi: Color, bg: Color) -> void:
	var c: Vector2 = o + Vector2(64, 132)
	match i:
		1, 7:
			draw_rect(Rect2(c + Vector2(-20, -14), Vector2(36, 32)), fg)
			draw_arc(c + Vector2(17, 0), 10, -PI * 0.5, PI * 0.5, 12, fg, 5.0)
			for k in 3:
				draw_arc(c + Vector2(-12 + k * 11, -24), 5, PI * 0.5, PI * 1.5, 8, Color(fg, 0.6), 2.5)
		2:
			draw_circle(o + Vector2(64, 92), 26, Color(hi, 0.4))
			draw_polyline(PackedVector2Array([o + Vector2(50, 92), o + Vector2(61, 103), o + Vector2(80, 80)]), fg, 7.0)
		5:
			draw_rect(Rect2(o + Vector2(14, 128), Vector2(60, 8)), Color(fg, 0.7))
			draw_rect(Rect2(o + Vector2(14, 144), Vector2(84, 8)), Color(fg, 0.4))
		6:
			draw_line(o + Vector2(20, 125), o + Vector2(108, 160), Color(fg, 0.3), 3.0)
			draw_line(o + Vector2(108, 125), o + Vector2(20, 160), Color(fg, 0.3), 3.0)
		8:
			draw_rect(Rect2(o + Vector2(16, 128), Vector2(96, 18)), Color(fg, 0.25))
			draw_rect(Rect2(o + Vector2(16, 128), Vector2(92, 18)), hi)
		9:
			draw_circle(c, 22, fg)
			draw_circle(c + Vector2(-17, -17), 8, fg)
			draw_circle(c + Vector2(17, -17), 8, fg)
			draw_circle(c + Vector2(-8, -4), 3, bg)
			draw_circle(c + Vector2(8, -4), 3, bg)
			draw_circle(c + Vector2(0, 7), 5, bg)
		10, 11, 14:
			for k in 4:
				draw_rect(Rect2(o + Vector2(24 + k * 21, 160 - 12 - k * 9), Vector2(15, 12 + k * 9)), Color(fg, 0.55))
		25:
			for k in 3:
				draw_rect(Rect2(o + Vector2(14 + k * 35, 124), Vector2(30, 30)), Color(fg, 0.55), false, 4.0)
		26:
			draw_arc(c + Vector2(0, 6), 24, PI, TAU, 16, fg, 6.0)
			draw_rect(Rect2(c + Vector2(-31, 4), Vector2(13, 24)), fg)
			draw_rect(Rect2(c + Vector2(18, 4), Vector2(13, 24)), fg)
		28:
			draw_arc(c, 22, 0.0, TAU, 24, fg, 4.0)
			for k in 3:
				draw_line(c, c + Vector2.from_angle(TAU * k / 3.0 + 0.4) * 19.0, hi, 9.0)
		30:
			draw_rect(Rect2(c + Vector2(-18, -6), Vector2(36, 28)), hi)
			draw_arc(c + Vector2(0, -6), 12, PI, TAU, 12, hi, 6.0)
		13, 27:
			var pts := PackedVector2Array()
			for k in 13:
				pts.append(o + Vector2(k * 128.0 / 12.0, 140 + 9 * sin(k * 1.4)))
			pts.append(o + Vector2(128, 176))
			pts.append(o + Vector2(0, 176))
			draw_colored_polygon(pts, fg)

func _board(i: int, o: Vector2, font: Font) -> void:
	draw_rect(Rect2(o, BOARD), Color("e6ebf5"))
	var blue := Color("2b56c4")
	var red := Color("d23b30")
	var green := Color("1f8a4c")
	match i:
		0:
			# Architecture sketch.
			for k in 3:
				draw_rect(Rect2(o + Vector2(20 + k * 78, 30), Vector2(58, 34)), blue, false, 4.0)
				draw_line(o + Vector2(49 + k * 78, 64), o + Vector2(128, 106), blue, 3.0)
			draw_rect(Rect2(o + Vector2(84, 104), Vector2(88, 40)), red, false, 5.0)
			draw_string(font, o + Vector2(98, 133), "PROD", HORIZONTAL_ALIGNMENT_LEFT, -1, 24, red)
		1:
			# Burndown that goes up.
			draw_line(o + Vector2(28, 14), o + Vector2(28, 140), Color("3a4152"), 3.0)
			draw_line(o + Vector2(28, 140), o + Vector2(240, 140), Color("3a4152"), 3.0)
			draw_line(o + Vector2(32, 26), o + Vector2(236, 134), Color(green, 0.7), 3.0)
			draw_polyline(PackedVector2Array([o + Vector2(32, 40), o + Vector2(80, 62), o + Vector2(120, 50), o + Vector2(170, 70), o + Vector2(232, 20)]), red, 5.0)
		2:
			# Kanban with a full middle column.
			for k in 2:
				draw_line(o + Vector2(86 + k * 84, 10), o + Vector2(86 + k * 84, 150), Color("8d96aa"), 3.0)
			var cols: Array[Color] = [Color("ffd23c"), Color("ff8fb4"), Color("8fe0ff"), Color("b6f09c")]
			for k in 14:
				var col: int = 0 if k < 2 else (1 if k < 13 else 2)
				var n: int = k if k < 2 else k - 2
				draw_rect(Rect2(o + Vector2(10 + col * 84 + (n % 3) * 24, 18 + int(n / 3.0) * 32), Vector2(20, 24)), cols[k % 4])
		_:
			draw_string(font, o + Vector2(18, 54), "Root Cause:", HORIZONTAL_ALIGNMENT_LEFT, -1, 34, blue)
			draw_string(font, o + Vector2(18, 100), "Menschen", HORIZONTAL_ALIGNMENT_LEFT, -1, 40, red)
			draw_line(o + Vector2(18, 112), o + Vector2(196, 116), red, 4.0)
	draw_rect(Rect2(o + Vector2(1, 1), BOARD - Vector2(2, 2)), Color("9aa4ba"), false, 3.0)
