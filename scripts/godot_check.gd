extends SceneTree

# Loads every script and scene of the project. Runs as the main loop of a
# headless Godot, so autoloads like Sfx are known. `--check-only` does not
# know them and reports false errors. Called by scripts/godot-check.sh.

const ROOTS: Array[String] = ["res://scripts", "res://scenes"]


func _initialize() -> void:
	# Autoloads enter the tree before the first frame.
	_run.call_deferred()


func _run() -> void:
	var files: PackedStringArray = []
	for root_dir: String in ROOTS:
		_collect(root_dir, files)
	files.sort()
	var failed: int = 0
	for path: String in files:
		var good: bool = _loads(path)
		failed += 0 if good else 1
		print("%s  %s" % ["OK  " if good else "FAIL", path.trim_prefix("res://")])
	# The shell script insists on this line: without it the run was cut short.
	print("CHECKED %d FAILED %d" % [files.size(), failed])
	quit(1 if failed > 0 or files.is_empty() else 0)


func _loads(path: String) -> bool:
	var resource: Resource = ResourceLoader.load(path)
	if resource is GDScript:
		return (resource as GDScript).can_instantiate()
	if resource is PackedScene:
		return (resource as PackedScene).can_instantiate()
	return false


func _collect(folder: String, into: PackedStringArray) -> void:
	for file: String in DirAccess.get_files_at(folder):
		if file.get_extension() in ["gd", "tscn"]:
			into.append(folder.path_join(file))
	for sub: String in DirAccess.get_directories_at(folder):
		_collect(folder.path_join(sub), into)
