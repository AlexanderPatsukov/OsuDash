extends SceneTree
## Loads every script to surface parse/compile errors.

func _init() -> void:
	var bad := 0
	for p in scan("res://scripts"):
		var s: Script = load(p)
		if s == null or not s.can_instantiate():
			print("FAILED: ", p)
			bad += 1
	print("checked, failures: ", bad)
	quit(0)


static func scan(dir: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(dir)
	for f in d.get_files():
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for sub in d.get_directories():
		out.append_array(scan(dir.path_join(sub)))
	return out
