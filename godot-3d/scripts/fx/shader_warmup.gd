class_name ShaderWarmup
extends Node

# Draws every world shader once in a tiny hidden view, under the same light, fog
# and render settings as the office. Otherwise the browser compiles each one on
# first sight, and that took seconds at the start of a round and at the first
# meltdown. Begins in the menu, one shader at a time and only while nobody
# types or clicks. The loading view waits for the rest.

const SIZE: int = 64
# Frames an item stays on after its shader is ready: the driver finishes its
# own part with the first real draws.
const SETTLE: int = 3
const GIVE_UP_SEC: float = 25.0
# The first look at the office is over after this many frames without a hitch.
const CALM_FRAMES: int = 8
const CALM_SEC: float = 0.1
const SETTLE_MAX_SEC: float = 6.0
const QUIET_SEC: float = 0.7

# [shader, shape, casts shadow, lit]. What every round needs comes first.
const ITEMS: Array = [
	["prop", "batch", true, true], ["prop", "furniture", true, true], ["wall", "batch", true, true], ["floor", "plane", false, true],
	["character", "figure", true, true], ["screen", "batch", false], ["glow", "batch", false], ["sign", "batch", false],
	["lava", "plane", false], ["slab_edge", "batch", false], ["lava_window", "batch", false], ["ring", "plane", false],
	["crystal", "batch", false], ["beam", "quad", false], ["embers", "cloud", false], ["aisle", "batch", false, true],
	["mist", "cloud", false], ["burst", "cloud", false], ["shockwave", "plane", false], ["glitch_pool", "plane", false],
	["ghost", "figure", false], ["lava_flood", "batch", false], ["steam", "cloud", false], ["exit", "batch", false],
]

static var done: bool = false
# The round has started: no more consideration for the mouse.
static var urgent: bool = false:
	set(value):
		if value and not urgent:
			_since = Time.get_ticks_msec()
		urgent = value
# The world is under construction and needs the graphics card for itself.
static var paused: bool = false

static var _instance: ShaderWarmup
static var _index: int = 0
static var _progress: float = 0.0
static var _since: int = 0
# A shader without any material is dropped together with its programs.
static var _kept: Array[Shader] = []

var _view: SubViewport
var _stage: Node3D
var _items: Array[Node3D] = []
var _calm_frames: int = 0
var _age: float = 0.0
var _quiet: float = 0.0
var _most_pending: int = 1
var _settling: bool = false


# With everything compiled a round still needs the last step, the first look at
# the office behind the cover.
static func begin() -> void:
	if is_instance_valid(_instance) or (done and not urgent):
		return
	_instance = ShaderWarmup.new()
	_instance.name = "ShaderWarmup"
	(Engine.get_main_loop() as SceneTree).root.add_child.call_deferred(_instance)


# True while a round has to wait for this.
static func loading() -> bool:
	return urgent and is_instance_valid(_instance)


static func progress() -> float:
	return _progress


func _ready() -> void:
	if done:
		_progress = 0.9
		_settling = true
		return
	_view = SubViewport.new()
	_view.size = Vector2i(SIZE, SIZE)
	_view.own_world_3d = true
	_view.msaa_3d = Quality.MSAA
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_view)
	_stage = Node3D.new()
	_view.add_child(_stage)
	Atmosphere.light_stage(_stage)
	var lamp := OmniLight3D.new()
	lamp.omni_range = 12.0
	lamp.light_cull_mask = 1
	_stage.add_child(lamp)
	var camera := Camera3D.new()
	camera.position = Vector3(0, 2.4, 2.4)
	_stage.add_child(camera)
	camera.look_at(Vector3.ZERO)


func _input(_event: InputEvent) -> void:
	_quiet = QUIET_SEC


func _process(delta: float) -> void:
	_quiet -= delta
	if paused:
		return
	if _settling:
		_settle(delta)
		return
	if urgent:
		# The page lines them up by itself, so there is no point in waiting for each.
		get_tree().root.disable_3d = true
		if _index < ITEMS.size():
			_show_next()
			return
	_age += delta
	var pending: int = WebBridge.shaders_pending()
	_calm_frames = _calm_frames + 1 if pending == 0 else 0
	_most_pending = maxi(_most_pending, pending)
	if urgent:
		_progress = maxf(_progress, 0.95 * (1.0 - pending / float(_most_pending)))
	if _calm_frames <= SETTLE and _age < GIVE_UP_SEC:
		return
	for item: Node3D in _items:
		item.queue_free()
	_items.clear()
	if _index >= ITEMS.size():
		_finish()
	elif _quiet <= 0.0:
		_progress = _index / float(ITEMS.size())
		_show_next()


# Everything is compiled. In a running round the office itself comes on screen
# now, still behind the cover, and may stutter until its data has arrived.
func _finish() -> void:
	_view.queue_free()
	done = true
	if not urgent:
		_end()
		return
	_settling = true
	_calm_frames = 0
	_age = 0.0
	get_tree().root.disable_3d = false


func _settle(delta: float) -> void:
	_age += delta
	_calm_frames = _calm_frames + 1 if delta < CALM_SEC and WebBridge.shaders_pending() == 0 else 0
	_progress = maxf(_progress, 0.95 + 0.05 * _calm_frames / CALM_FRAMES)
	if _calm_frames >= CALM_FRAMES or _age > SETTLE_MAX_SEC:
		_end()


func _end() -> void:
	_progress = 1.0
	if urgent:
		print("[world] playable %d ms after the start" % (Time.get_ticks_msec() - _since))
	queue_free()


func _exit_tree() -> void:
	get_tree().root.disable_3d = false


func _show_next() -> void:
	_calm_frames = 0
	_age = 0.0
	var entry: Array = ITEMS[_index]
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/%s.gdshader" % entry[0])
	_kept.append(material.shader)
	var item: Node3D = _shape(str(entry[1]), material, bool(entry[2]))
	_items.append(item)
	_stage.add_child(item)
	# Out of reach of every lamp is a variant of its own.
	if entry.size() > 3:
		var dark: Node3D = _shape(str(entry[1]), material, bool(entry[2]))
		var parts: Array[Node] = dark.find_children("*", "VisualInstance3D", true, false)
		parts.append(dark)
		for part: Node in parts:
			if part is VisualInstance3D:
				(part as VisualInstance3D).layers = 2
		_items.append(dark)
		_stage.add_child(dark)
	_index += 1


# The vertex layout belongs to the compiled state as well, so each shader gets
# the kind of mesh it has in the office.
static func _shape(id: String, material: ShaderMaterial, shadow: bool) -> Node3D:
	var node: GeometryInstance3D
	match id:
		"batch":
			var batch := MeshBatch.new()
			batch.floor_quad(Vector3.ZERO, Vector2(2, 2), Color.WHITE)
			return batch.to_instance("Item", material, shadow)
		"cloud":
			return SparkMesh.instance(SparkMesh.make(2, 1, true), material, AABB(Vector3(-9, -9, -9), Vector3(18, 18, 18)))
		"figure":
			var figure: Node3D = Character.make_figure(Color.WHITE)
			Character.apply_materials(figure, Color.WHITE, not shadow)
			return figure
		"furniture":
			var many := MultiMeshInstance3D.new()
			many.multimesh = MultiMesh.new()
			many.multimesh.transform_format = MultiMesh.TRANSFORM_3D
			many.multimesh.mesh = BoxMesh.new()
			many.multimesh.instance_count = 1
			many.multimesh.set_instance_transform(0, Transform3D.IDENTITY)
			node = many
		_:
			var single := MeshInstance3D.new()
			single.mesh = QuadMesh.new() if id == "quad" else PlaneMesh.new()
			node = single
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node
