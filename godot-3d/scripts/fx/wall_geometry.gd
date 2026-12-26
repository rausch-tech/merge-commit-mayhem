class_name WallGeometry
extends RefCounted

# Wall segments derived from room edges minus doors. Mirrors
# app/game/game_map.compute_walls(), used for rendering and for the vision mask.
# A segment is {axis: "x"|"y", pos, start, end, perimeter} in server pixels.

static func compute_segments(rooms: Array, doors: Array, map_size: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var processed: Dictionary = {}
	for room in rooms:
		var rid: String = str(room.get("id", ""))
		for edge in _edges_of(room):
			var shared: Array = []
			for other in rooms:
				if str(other.get("id", "")) == rid:
					continue
				var ovl: Array = _edge_overlap(other, edge)
				if not ovl.is_empty():
					shared.append({"id": str(other.get("id", "")), "ovl": ovl})
			for s in shared:
				var pair: Array = [rid, s.id]
				pair.sort()
				var key: String = "%s|%s|%s|%s|%s|%s" % [edge.axis, edge.pos, pair[0], pair[1], s.ovl[0], s.ovl[1]]
				if processed.has(key):
					continue
				processed[key] = true
				var cuts: Array = _door_cuts(doors, pair, s.ovl)
				for iv in _subtract(s.ovl[0], s.ovl[1], cuts):
					out.append({"axis": edge.axis, "pos": edge.pos, "start": iv[0], "end": iv[1], "perimeter": false})
			if not is_map_edge(edge.axis, edge.pos, map_size):
				var shared_cuts: Array = []
				for s in shared:
					shared_cuts.append(s.ovl)
				for iv in _subtract(edge.start, edge.end, shared_cuts):
					out.append({"axis": edge.axis, "pos": edge.pos, "start": iv[0], "end": iv[1], "perimeter": false})
	return out

# Door openings as {axis, pos, center, width, kind} in server pixels.
static func compute_doors(rooms: Array, doors: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var by_id: Dictionary = {}
	for r in rooms:
		by_id[str(r.get("id", ""))] = r
	for door in doors:
		var a: Dictionary = by_id.get(str(door.get("betweenRoomA", "")), {})
		var b: Dictionary = by_id.get(str(door.get("betweenRoomB", "")), {})
		if a.is_empty() or b.is_empty():
			continue
		var edge: Dictionary = _shared_edge(a, b)
		if edge.is_empty():
			continue
		out.append({
			"axis": edge.axis,
			"rooms": [str(a.id), str(b.id)],
			"pos": edge.pos,
			"center": float(door.get("position", 0)),
			"width": float(door.get("width", 240)),
			"kind": str(door.get("doorKind", "office_door")),
		})
	return out

static func is_map_edge(axis: String, pos: float, map_size: Dictionary) -> bool:
	var limit: float = float(map_size.get("width", 4800)) if axis == "x" else float(map_size.get("height", 3200))
	return pos == 0.0 or pos == limit

static func _edges_of(room: Dictionary) -> Array:
	var x: float = float(room.get("x", 0))
	var y: float = float(room.get("y", 0))
	var w: float = float(room.get("width", 0))
	var h: float = float(room.get("height", 0))
	return [
		{"axis": "y", "pos": y, "start": x, "end": x + w},
		{"axis": "y", "pos": y + h, "start": x, "end": x + w},
		{"axis": "x", "pos": x, "start": y, "end": y + h},
		{"axis": "x", "pos": x + w, "start": y, "end": y + h},
	]

static func _door_cuts(doors: Array, pair: Array, ovl: Array) -> Array:
	var cuts: Array = []
	for door in doors:
		var dp: Array = [str(door.get("betweenRoomA", "")), str(door.get("betweenRoomB", ""))]
		dp.sort()
		if dp[0] != pair[0] or dp[1] != pair[1]:
			continue
		var pos: float = float(door.get("position", 0))
		if pos < ovl[0] or pos > ovl[1]:
			continue
		var half: float = float(door.get("width", 240)) * 0.5
		cuts.append([pos - half, pos + half])
	return cuts

static func _edge_overlap(other: Dictionary, edge: Dictionary) -> Array:
	var ox: float = float(other.get("x", 0))
	var oy: float = float(other.get("y", 0))
	var ow: float = float(other.get("width", 0))
	var oh: float = float(other.get("height", 0))
	var a: float
	var b: float
	if edge.axis == "x":
		if ox != edge.pos and ox + ow != edge.pos:
			return []
		a = maxf(edge.start, oy)
		b = minf(edge.end, oy + oh)
	else:
		if oy != edge.pos and oy + oh != edge.pos:
			return []
		a = maxf(edge.start, ox)
		b = minf(edge.end, ox + ow)
	return [a, b] if a < b else []

static func _subtract(start: float, end: float, cuts: Array) -> Array:
	var clipped: Array = []
	for c in cuts:
		var a: float = maxf(c[0], start)
		var b: float = minf(c[1], end)
		if a < b:
			clipped.append([a, b])
	clipped.sort_custom(func(p: Array, q: Array) -> bool: return p[0] < q[0])
	var out: Array = []
	var cursor: float = start
	for c in clipped:
		if c[0] > cursor:
			out.append([cursor, c[0]])
		cursor = maxf(cursor, c[1])
	if cursor < end:
		out.append([cursor, end])
	return out

static func _shared_edge(a: Dictionary, b: Dictionary) -> Dictionary:
	var ax: float = float(a.get("x", 0))
	var ay: float = float(a.get("y", 0))
	var aw: float = float(a.get("width", 0))
	var ah: float = float(a.get("height", 0))
	var bx: float = float(b.get("x", 0))
	var by: float = float(b.get("y", 0))
	var bw: float = float(b.get("width", 0))
	var bh: float = float(b.get("height", 0))
	if ax + aw == bx:
		return {"axis": "x", "pos": bx}
	if bx + bw == ax:
		return {"axis": "x", "pos": ax}
	if ay + ah == by:
		return {"axis": "y", "pos": by}
	if by + bh == ay:
		return {"axis": "y", "pos": ay}
	return {}
