class_name MapBuilder
extends RefCounted

# Builds the 3D office from a server-shipped map JSON.
#
# Server coordinates are 2D pixels, Protocol.WORLD_SCALE maps them to world
# units: server (x, y) -> Godot (x * S, 0, y * S).
#
# This class only orchestrates. The parts live in scripts/fx/:
#   WallGeometry / WallBuilder  walls, door frames, outer border
#   PropFactory                 map objects (furniture, racks, displays)
#   RoomDresser                 deterministic decoration without collision
#   LavaSlab, Atmosphere        slab, lava sea, lights and mood
# All static geometry is merged per room and material.

# Kind-Registry - single source of truth fuer alle MapObject-Kinds. Wird
# normalerweise vom Backend ueber /api/kinds gefetcht (KindsLoader im world.gd
# vor MapBuilder.kinds) und mit set_kinds_from_dict() injected. Wenn der
# Server nicht erreichbar ist, faellt _load_kinds_registry als letzter
# Notnagel auf res://maps/kinds.json zurueck - die Demo-Kopie unter
# godot-3d/maps/ ist drift-anfaellig aber "besser als nichts".
#
# Schema: { "<kind>": { "godot_asset": "res://...gltf" | null, "default_size":
# [w, h], "blocks_movement": bool, "browser_2d": {...}, "kaykit_source": ... } }
#
# Source of truth lebt in maps/kinds.json (Backend). Drift gefaehrdet jeden
# Konsumenten - Tier 3.9 Option C macht den Server zur einzigen Wahrheit.
const KINDS_REGISTRY_PATH: String = "res://maps/kinds.json"

static var _kinds_registry: Dictionary = {}
static var _kinds_registry_loaded: bool = false

# Public: Kinds-Daten (vom HTTP-Fetch oder Test-Code) reinreichen. Ueberschreibt
# die Registry komplett und markiert sie als geladen, damit _load_kinds_registry
# den Filesystem-Pfad ueberspringt.
static func set_kinds_from_dict(parsed: Dictionary) -> void:
	_kinds_registry.clear()
	for key in parsed.keys():
		# _meta-Block ueberspringen - nur echte Kind-Entries cachen.
		if str(key).begins_with("_"):
			continue
		_kinds_registry[str(key)] = parsed[key]
	_kinds_registry_loaded = true

static func is_kinds_loaded() -> bool:
	return _kinds_registry_loaded

# The caller adds the root to the tree and then awaits root.build(map, kinds()).
static func make_root() -> WorldRoot:
	var root := WorldRoot.new()
	root.name = "World"
	return root

static func kinds() -> Dictionary:
	_load_kinds_registry()
	return _kinds_registry

static func _load_kinds_registry() -> void:
	# Lazy-Load aus res://maps/kinds.json. Wird nur erreicht wenn KindsLoader
	# nicht vor MapBuilder.kinds() gelaufen ist (z. B. Demo-Mode ohne Server)
	# oder der HTTP-Fetch fehlgeschlagen ist und KindsLoader auch keinen
	# Filesystem-Fallback gefunden hat. Im echten Game-Flow ist die Registry
	# beim Build-Aufruf bereits via set_kinds_from_dict() befuellt.
	if _kinds_registry_loaded:
		return
	if not FileAccess.file_exists(KINDS_REGISTRY_PATH):
		push_warning("MapBuilder: kinds registry not found at %s - every kind falls back to gray box." % KINDS_REGISTRY_PATH)
		_kinds_registry_loaded = true
		return
	var file := FileAccess.open(KINDS_REGISTRY_PATH, FileAccess.READ)
	var parsed = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("MapBuilder: kinds registry parse failed at %s." % KINDS_REGISTRY_PATH)
		_kinds_registry_loaded = true
		return
	set_kinds_from_dict(parsed)
