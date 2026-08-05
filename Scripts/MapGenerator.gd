extends Node

var level_scenes: Array[PackedScene] = []

func _ready() -> void:
	load_level_scenes()
	
	if not level_scenes.is_empty():
		var level_instance = level_scenes[0].instantiate()
		add_child(level_instance)

func load_level_scenes() -> void:
	var dir_path := "res://Prefabs/Levels/"
	var dir := DirAccess.open(dir_path)
	
	if not dir:
		push_error("Failed to open directory at: " + dir_path)
		return

	for file in dir.get_files():
		var clean_file_name := file.trim_suffix(".remap")
		
		if clean_file_name.ends_with(".tscn"):
			var full_path := dir_path + clean_file_name
			var scene := load(full_path) as PackedScene
			
			if scene and not level_scenes.has(scene):
				level_scenes.append(scene)
				print("Loaded scene: ", clean_file_name)
