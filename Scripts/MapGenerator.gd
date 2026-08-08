extends Node3D

const CONNECTION_GROUPS: Array[String] = ["Door",  "WoodDoor", "DoorWindow"]
const DOOR_GROUP: String = "Door"
const MAX_PLACEMENT_ATTEMPTS: int = 30
const COLLISION_EPSILON: float = 0.01
const DEBUG_VISUAL_GENERATION: bool = false

@export var default_door_room: PackedScene
@export var default_wood_door_room: PackedScene
@export var default_door_window_room: PackedScene

class DoorRecord:
	var node: Node3D
	var room_node: Node3D
	var connection_type: String
	var connected: bool = false
	var pending: bool = false
	var connected_room_node: Node3D = null

class RoomRecord:
	var node: Node3D
	var bounds: Variant = null
	var doors: Array[Node3D] = []

var level_scenes: Array[PackedScene] = []
var rooms: Dictionary = {}
var doors: Dictionary = {}


func _ready() -> void:
	load_level_scenes()
	if level_scenes.is_empty():
		return

	var spawn_node = level_scenes[0].instantiate()
	add_child(spawn_node)

	var spawn_room = _register_room(spawn_node, get_room_aabb_list(spawn_node))

	
	await generate_all_doors_for_room(spawn_room.node)
	await _spawn_player(spawn_node)

func _spawn_player(spawn_node: Node3D) -> void:
	var players = get_tree().get_nodes_in_group("Player")
	if players.is_empty():
		print("[doorgen] Warning: No node found in group 'Player'. Player spawn skipped.")
		return

	var player = players[0]
	
	await get_tree().physics_frame
	await get_tree().physics_frame

	var spawn_bounds = get_room_aabb_list(spawn_node)
	var query_position = spawn_node.global_position
	
	if not spawn_bounds.is_empty():
		var combined_aabb: AABB = spawn_bounds[0]
		for i in range(1, spawn_bounds.size()):
			combined_aabb = combined_aabb.merge(spawn_bounds[i])
		query_position = combined_aabb.get_center()

	var map = get_world_3d().navigation_map
	if map.is_valid():
		var safe_point = NavigationServer3D.map_get_closest_point(map, query_position)
		if safe_point != Vector3.ZERO:
			player.global_position = safe_point + Vector3(0, 0.2, 0)
			print("[doorgen] Player successfully spawned on navmesh at: ", player.global_position)
			return

	var space_state = spawn_node.get_world_3d().direct_space_state
	var ray_origin = query_position + Vector3(0, 10.0, 0)
	var ray_end = ray_origin - Vector3(0, 30.0, 0)

	var query = PhysicsRayQueryParameters3D.create(ray_origin, ray_end)
	var result = space_state.intersect_ray(query)
	
	if result and result.has("position"):
		player.global_position = result.position + Vector3(0, 0.2, 0)
		print("[doorgen] Player raycast-spawned on floor at: ", player.global_position)
	else:
		print("[doorgen] Warning: Fallback used for player position.")
		player.global_position = query_position + Vector3(0, 0.5, 0)


func load_level_scenes() -> void:
	var dir_path := "res://Prefabs/Levels/"
	var dir := DirAccess.open(dir_path)
	if not dir:
		push_error("Failed to open directory at: " + dir_path)
		return

	for file in dir.get_files():
		var clean_file_name := file.trim_suffix(".remap")
		if not clean_file_name.ends_with(".tscn"):
			continue

		var scene := load(dir_path + clean_file_name) as PackedScene
		if scene and not level_scenes.has(scene):
			level_scenes.append(scene)


func get_door_connection_type(door: Node3D) -> String:
	for group_name in CONNECTION_GROUPS:
		if door.is_in_group(group_name):
			return group_name
	return ""

func generate_all_doors_for_room(room_node: Node3D) -> void:
	if not rooms.has(room_node):
		return

	var room: RoomRecord = rooms[room_node]
	for door_node in room.doors:
		var door_record: DoorRecord = doors[door_node]
		if door_record.connected or door_record.pending:
			print("[doorgen] skip '", door_node.name, "' (", door_record.connection_type, ") on '", room_node.name, "' connected=", door_record.connected, " pending=", door_record.pending)
			continue
		await _connect_door(door_record)


func on_door_opened(door_node: Node3D) -> void:
	if not doors.has(door_node):
		push_error("Unknown door node")
		return

	var door_record: DoorRecord = doors[door_node]
	if not door_record.connected:
		push_error("Door has not been connected to another room yet.")
		return

	await generate_all_doors_for_room(door_record.room_node)
	await generate_all_doors_for_room(door_record.connected_room_node)


func is_room_fully_connected(room_node: Node3D) -> bool:
	if not rooms.has(room_node):
		return false

	for door_node in rooms[room_node].doors:
		if not doors[door_node].connected:
			return false

	return true


func _connect_door(door_record: DoorRecord) -> void:
	door_record.pending = true

	var must_preserve_door := _count_unconnected_in_group(DOOR_GROUP, door_record.node) == 0
	var target_transform = door_record.node.global_transform.rotated_local(Vector3.UP, PI)

	print("[doorgen] connecting '", door_record.node.name, "' (", door_record.connection_type, ") on room '", door_record.room_node.name, "' at ", door_record.node.global_position, " must_preserve_door=", must_preserve_door)

	var placement = await _find_and_place_room(target_transform, door_record.connection_type, must_preserve_door, door_record.node)
	if placement == null:
		door_record.pending = false
		push_error("Failed to place a room after " + str(MAX_PLACEMENT_ATTEMPTS) + " attempts, including default rooms.")
		return

	print("[doorgen] -> placed '", placement.room_node.name, "' via door '", placement.door_b.name, "' at ", placement.room_node.global_position)

	var new_room = _register_room(placement.room_node, placement.bounds, placement.door_b)

	placement.door_b.queue_free()
	
	if DEBUG_VISUAL_GENERATION:
		await get_tree().physics_frame

	door_record.connected = true
	door_record.pending = false
	door_record.connected_room_node = new_room.node


func _register_room(room_node: Node3D, bounds: Variant, excluded_door: Node3D = null) -> RoomRecord:
	var room := RoomRecord.new()
	room.node = room_node
	room.bounds = bounds
	rooms[room_node] = room
	
	if DEBUG_VISUAL_GENERATION and bounds != null:
		_debug_draw_bounds(bounds, Color(0.0, 0.5, 1.0, 0.4))

	var found_doors := get_room_doors(room_node)

	for door_node in found_doors:
		if door_node == excluded_door:
			continue

		var connection_type = get_door_connection_type(door_node)
		if connection_type.is_empty():
			continue

		var record := DoorRecord.new()
		record.node = door_node
		record.room_node = room_node
		record.connection_type = connection_type

		doors[door_node] = record
		room.doors.append(door_node)

	return room

func _unregister_room(room_node: Node3D) -> void:
	if not rooms.has(room_node):
		return
		
	var room_record: RoomRecord = rooms[room_node]
	
	for door_node in room_record.doors:
		doors.erase(door_node)
		
	rooms.erase(room_node)
	
	room_node.queue_free()

func _count_unconnected_in_group(group_name: String, exclude_door: Node3D) -> int:
	var count := 0
	for door_node in doors:
		if door_node == exclude_door:
			continue
		var record: DoorRecord = doors[door_node]
		if not record.connected and record.node.is_in_group(group_name):
			count += 1
	return count


func _count_doors_in_group(door_nodes: Array[Node3D], group_name: String, exclude: Node3D = null) -> int:
	var count := 0
	for d in door_nodes:
		if d != exclude and d.is_in_group(group_name):
			count += 1
	return count


func _default_room_for(connection_type: String) -> PackedScene:
	match connection_type:
		"Door":
			return default_door_room
		"WoodDoor":
			return default_wood_door_room
		"DoorWindow":
			return default_door_window_room
	return null


func _find_and_place_room(target_transform: Transform3D, connection_type: String, must_preserve_door: bool, exclude_door: Node3D) -> Variant:
	var placement = await _search_for_placement(level_scenes, target_transform, connection_type, must_preserve_door, exclude_door)
	if placement != null:
		return placement

	var default_scene = _default_room_for(connection_type)
	if default_scene == null:
		print("[doorgen]    main pool exhausted for ", connection_type, " and no default room is set")
		return null

	print("[doorgen]    main pool exhausted for ", connection_type, ", trying default room '", default_scene.resource_path.get_file(), "'")
	return await _search_for_placement([default_scene], target_transform, connection_type, false, exclude_door)


func _search_for_placement(scene_pool: Array[PackedScene], target_transform: Transform3D, connection_type: String, must_preserve_door: bool, exclude_door: Node3D) -> Variant:
	if scene_pool.is_empty():
		return null

	var attempts := 0

	while attempts < MAX_PLACEMENT_ATTEMPTS:
		attempts += 1

		var shuffled_scenes = scene_pool.duplicate()
		shuffled_scenes.shuffle()

		for scene in shuffled_scenes:
			var result = await _try_place_scene(scene, target_transform, connection_type, must_preserve_door, exclude_door)
			if result != null:
				return result

	return null



func _try_place_scene(scene: PackedScene, target_transform: Transform3D, connection_type: String, must_preserve_door: bool, exclude_door: Node3D) -> Variant:
	var candidate_room = scene.instantiate()
	add_child(candidate_room)
	
	if DEBUG_VISUAL_GENERATION:
		await get_tree().physics_frame

	var candidate_doors = get_room_doors(candidate_room)
	var matching_doors: Array[Node3D] = []
	for d in candidate_doors:
		if get_door_connection_type(d) != connection_type:
			continue
		if must_preserve_door and _count_doors_in_group(candidate_doors, DOOR_GROUP, d) == 0:
			continue
		matching_doors.append(d)

	if matching_doors.is_empty():
		print("[doorgen]    scene '", scene.resource_path.get_file(), "' has no usable ", connection_type, " door (must_preserve_door=", must_preserve_door, ")")
		candidate_room.queue_free()
		
		if DEBUG_VISUAL_GENERATION:
			await get_tree().physics_frame
			
		return null

	matching_doors.shuffle()
	var original_room_transform = candidate_room.global_transform

	for candidate_door_b in matching_doors:
		candidate_room.global_transform = original_room_transform
		var offset = target_transform * candidate_door_b.global_transform.affine_inverse()
		candidate_room.global_transform = offset * original_room_transform

		var candidate_bounds = get_room_aabb_list(candidate_room)
		if candidate_bounds.is_empty():
			print("[doorgen]    scene '", scene.resource_path.get_file(), "' door '", candidate_door_b.name, "' has no geometry bounds, rejecting")
			continue

		if not _collides_with_placed(candidate_bounds):
			return {
				"room_node": candidate_room,
				"doors": candidate_doors,
				"door_b": candidate_door_b,
				"bounds": candidate_bounds,
			}

		print("[doorgen]    scene '", scene.resource_path.get_file(), "' door '", candidate_door_b.name, "' collided at ", candidate_room.global_position)

	candidate_room.queue_free()
	
	if DEBUG_VISUAL_GENERATION:
		await get_tree().physics_frame
		
	return null


func _collides_with_placed(candidate_bounds: Array[AABB]) -> bool:
	for room_node in rooms:
		var record: RoomRecord = rooms[room_node]
		if record.bounds != null:
			for placed_aabb in record.bounds:
				for candidate_aabb in candidate_bounds:
					if bounds_collide(placed_aabb, candidate_aabb):
						return true
	return false


func get_room_doors(room: Node) -> Array[Node3D]:
	var found_doors: Array[Node3D] = []
	var to_check: Array[Node] = [room]

	while to_check.size() > 0:
		var current = to_check.pop_back()
		for child in current.get_children():
			if child is Node3D and not get_door_connection_type(child).is_empty():
				found_doors.append(child)
			to_check.append(child)

	return found_doors


func find_navigation_region(root: Node) -> NavigationRegion3D:
	var to_check: Array[Node] = [root]

	while to_check.size() > 0:
		var current = to_check.pop_back()
		if current is NavigationRegion3D:
			return current
		for child in current.get_children():
			to_check.append(child)

	return null


func bounds_collide(a: AABB, b: AABB) -> bool:
	var abs_a = a.abs()
	var abs_b = b.abs()
	
	var size_a = Vector3(
		max(abs_a.size.x - COLLISION_EPSILON, 0.001),
		max(abs_a.size.y - COLLISION_EPSILON, 0.001),
		max(abs_a.size.z - COLLISION_EPSILON, 0.001)
	)
	var pos_a = abs_a.position + (abs_a.size - size_a) * 0.5
	var shrunk_a = AABB(pos_a, size_a)
	
	var size_b = Vector3(
		max(abs_b.size.x - COLLISION_EPSILON, 0.001),
		max(abs_b.size.y - COLLISION_EPSILON, 0.001),
		max(abs_b.size.z - COLLISION_EPSILON, 0.001)
	)
	var pos_b = abs_b.position + (abs_b.size - size_b) * 0.5
	var shrunk_b = AABB(pos_b, size_b)

	return shrunk_a.intersects(shrunk_b)


func get_room_aabb_list(room: Node) -> Array[AABB]:
	var aabb_list: Array[AABB] = []
	
	var bounds_node = room.get_node_or_null("Bounds")
	
	if bounds_node != null:
		for child in bounds_node.get_children():
			if child is VisualInstance3D:
				var local_aabb = child.get_aabb()
				var global_aabb = child.global_transform * local_aabb
				aabb_list.append(global_aabb)
	else:
		var to_check: Array[Node] = [room]
		while to_check.size() > 0:
			var current = to_check.pop_back()

			if current is GeometryInstance3D:
				var local_aabb = current.get_aabb()
				var global_aabb = current.global_transform * local_aabb
				aabb_list.append(global_aabb)

			for child in current.get_children():
				to_check.append(child)

	return aabb_list

func _debug_draw_bounds(bounds_list: Array[AABB], color: Color) -> void:
	for aabb in bounds_list:
		var mesh_instance = MeshInstance3D.new()
		var box = BoxMesh.new()
		box.size = aabb.size
		
		var mat = StandardMaterial3D.new()
		mat.albedo_color = color
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		
		mesh_instance.mesh = box
		mesh_instance.material_override = mat
		
		mesh_instance.global_position = aabb.get_center()
		
		add_child(mesh_instance)
