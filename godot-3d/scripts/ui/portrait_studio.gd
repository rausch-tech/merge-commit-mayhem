class_name PortraitStudio
extends Node

# Takes one passport photo per player colour from the real character scene, so
# menus always show the same person that walks through the office.

signal photo_ready(color_hex: String)

const CHARACTER_SCENE: String = "res://scenes/character.tscn"
const SIZE: int = 192
const PATIENCE_MSEC: int = 15000

static var _photos: Dictionary = {}
static var _instance: PortraitStudio

var _queue: Array[String] = []
var _busy: bool = false


static func photo(color_hex: String) -> Texture2D:
	return _photos.get(color_hex.to_lower())


# Null while the picture is still being taken; listen to photo_ready.
static func request(color_hex: String) -> PortraitStudio:
	var key: String = color_hex.to_lower()
	if _photos.has(key):
		return null
	if not is_instance_valid(_instance):
		_instance = PortraitStudio.new()
		_instance.name = "PortraitStudio"
		var tree: SceneTree = Engine.get_main_loop() as SceneTree
		tree.root.add_child.call_deferred(_instance)
	if key not in _instance._queue:
		_instance._queue.append(key)
	return _instance


func _process(_delta: float) -> void:
	if not _busy and not _queue.is_empty():
		_busy = true
		_shoot(_queue[0])


func _shoot(key: String) -> void:
	var view: SubViewport = SubViewport.new()
	view.size = Vector2i(SIZE, SIZE)
	view.own_world_3d = true
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var stage: Node3D = Node3D.new()
	view.add_child(stage)
	add_child(view)
	_light(stage)
	var actor: Node3D = _cast(key)
	if actor != null:
		stage.add_child(actor)
		_hide_props(actor)
		var camera: Camera3D = Camera3D.new()
		camera.fov = 21.0
		stage.add_child(camera)
		var head: float = _height_of(actor)
		camera.position = Vector3(0.55, head * 0.82, 3.0) * Vector3(1, 1, 1.0)
		camera.look_at(Vector3(0, head * 0.66, 0))
		camera.current = true
		for i: int in 4:
			await get_tree().process_frame
		# The browser may still be compiling what the figure is painted with.
		var until: int = Time.get_ticks_msec() + PATIENCE_MSEC
		while WebBridge.shaders_pending() > 0 and Time.get_ticks_msec() < until:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var image: Image = view.get_texture().get_image()
		if image != null and not image.is_empty():
			_photos[key] = ImageTexture.create_from_image(image)
	else:
		_photos[key] = null
	view.queue_free()
	_queue.erase(key)
	_busy = false
	photo_ready.emit(key)


func _cast(key: String) -> Node3D:
	if not ResourceLoader.exists(CHARACTER_SCENE):
		return null
	var packed: PackedScene = load(CHARACTER_SCENE) as PackedScene
	var actor: Node3D = packed.instantiate() as Node3D if packed != null else null
	if actor != null and actor.has_method("setup"):
		actor.call("setup", "portrait", "", key, true, false)
	return actor


# Name plates, rings and shadows belong to the world, not on a badge.
func _hide_props(actor: Node) -> void:
	actor.set_process(false)
	for node: Node in actor.find_children("*", "Node3D", true, false):
		if node is Label3D or node is Sprite3D or node is GPUParticles3D or node is CPUParticles3D:
			(node as Node3D).visible = false
	# The figure fades in while processing, which is switched off here.
	for node: Node in actor.find_children("*", "MeshInstance3D", true, false):
		var paint: ShaderMaterial = (node as MeshInstance3D).material_override as ShaderMaterial
		if paint != null:
			paint.set_shader_parameter("fade", 1.0)
		if node.name == "Disc":
			(node as MeshInstance3D).visible = false


func _height_of(actor: Node3D) -> float:
	var top: float = 0.0
	for node: Node in actor.find_children("*", "MeshInstance3D", true, false):
		var mesh: MeshInstance3D = node as MeshInstance3D
		if mesh.is_visible_in_tree() and mesh.mesh != null:
			var bounds: AABB = mesh.global_transform * mesh.get_aabb()
			top = maxf(top, bounds.end.y)
	return clampf(top, 1.2, 3.0)


func _light(stage: Node3D) -> void:
	var key_light: DirectionalLight3D = DirectionalLight3D.new()
	key_light.rotation_degrees = Vector3(-30, 35, 0)
	key_light.light_energy = 1.1
	stage.add_child(key_light)
	var rim: DirectionalLight3D = DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(20, -150, 0)
	rim.light_color = Color(1.0, 0.45, 0.2)
	rim.light_energy = 1.4
	stage.add_child(rim)
	var world: WorldEnvironment = WorldEnvironment.new()
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.72, 1.0)
	env.ambient_light_energy = 0.55
	world.environment = env
	stage.add_child(world)
