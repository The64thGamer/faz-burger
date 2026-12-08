extends Node3D

const MAX_PLACEMENT_ATTEMPTS: int = 30
const COLLISION_EPSILON: float = 0.01
const INITIAL_GENERATION_DEPTH: int = 3
const YIELD_EVERY_N_ATTEMPTS: int = 5
const DEBUG_VISUAL_GENERATION: bool = false
const NAV_LINK_OFFSET: float = 0.5

@export var level_scene_dir: String = "res://Prefabs/Levels/"
@export var door_types: Array[DoorTypeDefinition] = []
@export var generation_seed: int = 0

class TemplateDoor:
	var path: NodePath
	var group: String
	var local_transform: Transform3D

class RoomTemplate:
	var scene: PackedScene
	var bounds: Array[AABB] = []
	var doors: Array = []  

class RoomRecord:
	var node: Node3D
	var bounds: Array[AABB] = []
	var doors: Array[Node3D] = []

class DoorRecord:
	var node: Node3D
	var room_node: Node3D
	var connection_type: String
	var connected: bool = false
	var pending: bool = false
	var connected_room_node: Node3D = null



var rng := RandomNumberGenerator.new()

var level_scenes: Array[PackedScene] = []
var room_templates: Dictionary = {}     
var default_templates: Dictionary = {}  
var door_type_map: Dictionary = {}  

var rooms: Dictionary = {}         
var doors: Dictionary = {}            
var unconnected_door_counts: Dictionary = {}

var explored_rooms: Array[Node3D] = []
var unexplored_rooms: Array[Node3D] = []

var _placed_bounds_cache: Array[AABB] = []

func _ready() -> void:
	if generation_seed == 0:
		generation_seed = randi()
	
	_build_door_type_map()
	_load_level_scenes()
	_cache_default_templates()
	await _generate_world(generation_seed)


func regenerate(seed_value: int = 0) -> void:
	_teardown_world()
	await _generate_world(seed_value)


func _generate_world(seed_value: int) -> void:
	generation_seed = seed_value
	_init_rng()

	if level_scenes.is_empty():
		push_error("[RoomGenerator] No level scenes found in " + level_scene_dir)
		return

	var spawn_scene: PackedScene = level_scenes[rng.randi() % level_scenes.size()]
	var spawn_template: RoomTemplate = room_templates[spawn_scene]

	var spawn_room: Node3D = spawn_scene.instantiate()
	add_child(spawn_room)
	spawn_room.global_transform = Transform3D.IDENTITY

	var spawn_bounds := _transform_bounds(spawn_template.bounds, spawn_room.global_transform)
	_register_room(spawn_room, spawn_bounds)
	_placed_bounds_cache.append_array(spawn_bounds)
	explored_rooms.append(spawn_room)

	await _generate_to_depth(spawn_room, INITIAL_GENERATION_DEPTH)
	await _spawn_player(spawn_room)


func _teardown_world() -> void:
	for room_node in rooms.keys().duplicate():
		if is_instance_valid(room_node):
			room_node.queue_free()
	rooms.clear()
	doors.clear()
	unconnected_door_counts.clear()
	explored_rooms.clear()
	unexplored_rooms.clear()
	_placed_bounds_cache.clear()


func _spawn_player(spawn_node: Node3D) -> void:
	var players := get_tree().get_nodes_in_group("Player")
	if players.is_empty():
		print("[RoomGenerator] Warning: No node found in group 'Player'. Player spawn skipped.")
		return

	var player: Node3D = players[0]

	await get_tree().physics_frame
	await get_tree().physics_frame

	var spawn_bounds := get_room_aabb_list(spawn_node)
	var query_position := spawn_node.global_position

	if not spawn_bounds.is_empty():
		var combined_aabb: AABB = spawn_bounds[0]
		for i in range(1, spawn_bounds.size()):
			combined_aabb = combined_aabb.merge(spawn_bounds[i])
		query_position = combined_aabb.get_center()

	var map := get_world_3d().navigation_map
	if map.is_valid():
		var safe_point := NavigationServer3D.map_get_closest_point(map, query_position)
		if safe_point != Vector3.ZERO:
			player.global_position = safe_point + Vector3(0, 0.2, 0)
			print("[RoomGenerator] Player spawned on navmesh at: ", player.global_position)
			return

	var space_state := spawn_node.get_world_3d().direct_space_state
	var ray_origin := query_position + Vector3(0, 10.0, 0)
	var ray_end := ray_origin - Vector3(0, 30.0, 0)
	var query := PhysicsRayQueryParameters3D.create(ray_origin, ray_end)
	var result := space_state.intersect_ray(query)

	if result and result.has("position"):
		player.global_position = result.position + Vector3(0, 0.2, 0)
		print("[RoomGenerator] Player raycast-spawned on floor at: ", player.global_position)
	else:
		print("[RoomGenerator] Warning: fallback used for player position.")
		player.global_position = query_position + Vector3(0, 0.5, 0)


func _init_rng() -> void:
	if generation_seed == 0:
		rng.randomize()
		generation_seed = rng.seed
	else:
		rng.seed = generation_seed
	print("[RoomGenerator] Generating with seed: ", rng.seed)


func _build_door_type_map() -> void:
	door_type_map.clear()
	for def in door_types:
		if def == null or def.group_name.is_empty():
			continue
		door_type_map[def.group_name] = def


func _load_level_scenes() -> void:
	level_scenes.clear()
	room_templates.clear()

	var dir := DirAccess.open(level_scene_dir)
	if not dir:
		push_error("[RoomGenerator] Failed to open directory: " + level_scene_dir)
		return

	for file in dir.get_files():
		var clean_file_name := file.trim_suffix(".remap")
		if not clean_file_name.ends_with(".tscn"):
			continue

		var scene := load(level_scene_dir + clean_file_name) as PackedScene
		if scene == null or level_scenes.has(scene):
			continue

		level_scenes.append(scene)
		room_templates[scene] = _analyze_scene(scene)


func _cache_default_templates() -> void:
	default_templates.clear()
	for group_name in door_type_map.keys():
		var def: DoorTypeDefinition = door_type_map[group_name]
		if def.default_scene == null:
			continue
		if not room_templates.has(def.default_scene):
			room_templates[def.default_scene] = _analyze_scene(def.default_scene)
		default_templates[group_name] = room_templates[def.default_scene]

func _analyze_scene(scene: PackedScene) -> RoomTemplate:
	var temp: Node3D = scene.instantiate()
	add_child(temp)

	var template := RoomTemplate.new()
	template.scene = scene
	template.bounds = get_room_aabb_list(temp, temp)

	for door_node in get_room_doors(temp):
		var group := get_door_connection_type(door_node)
		if group.is_empty():
			continue
		var td := TemplateDoor.new()
		td.path = temp.get_path_to(door_node)
		td.group = group
		td.local_transform = temp.global_transform.affine_inverse() * door_node.global_transform
		template.doors.append(td)

	remove_child(temp)
	temp.queue_free()
	return template

func get_door_connection_type(door: Node3D) -> String:
	for group_name in door_type_map.keys():
		if door.is_in_group(group_name):
			return group_name
	return ""


func get_room_doors(room: Node) -> Array[Node3D]:
	var found_doors: Array[Node3D] = []
	var to_check: Array[Node] = [room]

	while to_check.size() > 0:
		var current: Node = to_check.pop_back()
		for child in current.get_children():
			if child is Node3D and not get_door_connection_type(child).is_empty():
				found_doors.append(child)
			to_check.append(child)

	return found_doors

func is_compatible(group_a: String, group_b: String) -> bool:
	var def_a: DoorTypeDefinition = door_type_map.get(group_a)
	if def_a and def_a.connects_to.has(group_b):
		return true
	var def_b: DoorTypeDefinition = door_type_map.get(group_b)
	if def_b and def_b.connects_to.has(group_a):
		return true
	return false


func _increment_door_count(group: String) -> void:
	unconnected_door_counts[group] = unconnected_door_counts.get(group, 0) + 1


func _decrement_door_count(group: String) -> void:
	unconnected_door_counts[group] = max(unconnected_door_counts.get(group, 0) - 1, 0)

func _generate_to_depth(room_node: Node3D, remaining_depth: int) -> void:
	if remaining_depth <= 0 or not rooms.has(room_node):
		return

	var newly_connected := await generate_all_doors_for_room(room_node)

	if remaining_depth <= 1:
		return

	for connected_room in newly_connected:
		await _generate_to_depth(connected_room, remaining_depth - 1)


func generate_all_doors_for_room(room_node: Node3D) -> Array[Node3D]:
	var newly_connected: Array[Node3D] = []
	if not rooms.has(room_node):
		return newly_connected

	var room: RoomRecord = rooms[room_node]
	for door_node in room.doors.duplicate():
		if not doors.has(door_node):
			continue
		var door_record: DoorRecord = doors[door_node]
		if door_record.connected or door_record.pending:
			continue
		var connected_room := await _connect_door(door_record)
		if connected_room != null:
			newly_connected.append(connected_room)

	return newly_connected


func on_door_opened(door_node: Node3D) -> void:
	if not doors.has(door_node):
		push_error("[RoomGenerator] Unknown door node passed to on_door_opened.")
		return

	var door_record: DoorRecord = doors[door_node]
	if not door_record.connected:
		push_error("[RoomGenerator] Door has not been connected to another room yet.")
		return

	_mark_explored(door_record.room_node)
	_mark_explored(door_record.connected_room_node)

	await generate_all_doors_for_room(door_record.room_node)
	await generate_all_doors_for_room(door_record.connected_room_node)


func is_room_fully_connected(room_node: Node3D) -> bool:
	if not rooms.has(room_node):
		return false
	for door_node in rooms[room_node].doors:
		if not doors[door_node].connected:
			return false
	return true


func _mark_explored(room_node: Node3D) -> void:
	if room_node == null or explored_rooms.has(room_node):
		return
	unexplored_rooms.erase(room_node)
	explored_rooms.append(room_node)


func _connect_door(door_record: DoorRecord) -> Node3D:
	door_record.pending = true

	var connection_type := door_record.connection_type
	var must_preserve: bool = unconnected_door_counts.get(connection_type, 0) <= 1

	var target_transform := door_record.node.global_transform.rotated_local(Vector3.UP, PI)

	print("[RoomGenerator] connecting '", door_record.node.name, "' (", connection_type,
		") on room '", door_record.room_node.name, "' must_preserve=", must_preserve)

	var placement = await _find_and_place_room(target_transform, connection_type, must_preserve)
	door_record.pending = false

	if placement == null:
		push_error("[RoomGenerator] Failed to place a room for door '%s' (%s) after exhausting the pool and default room." % [door_record.node.name, connection_type])
		return null

	var new_room := _commit_placement(placement)
	_register_room(new_room, placement.bounds, placement.connecting_door.path)
	_placed_bounds_cache.append_array(placement.bounds)
	unexplored_rooms.append(new_room)

	door_record.connected = true
	door_record.connected_room_node = new_room
	_decrement_door_count(connection_type)

	_link_doors_navigation(door_record.node, door_record.room_node)

	print("[RoomGenerator] -> placed '", new_room.name, "' at ", new_room.global_position)
	return new_room


func _link_doors_navigation(door_node: Node3D, room_node: Node3D) -> void:
	# The room on the other side of this door was placed so that its own
	# matching door lands exactly on door_node's transform, rotated 180
	# degrees around up (see target_transform in _connect_door). That means
	# a point offset along door_node's local Z axis in one direction sits
	# just inside this room, and the same offset in the opposite direction
	# sits just inside the newly connected room - perfect for a nav link.
	var door_transform := door_node.global_transform
	var offset := door_transform.basis.z.normalized() * NAV_LINK_OFFSET

	var link := NavigationLink3D.new()
	link.name = "NavLink_" + door_node.name
	link.bidirectional = true
	link.enabled = true

	var region := find_navigation_region(room_node)
	var link_parent: Node = region if region != null else room_node
	link_parent.add_child(link)

	link.global_transform = Transform3D(Basis(), door_transform.origin)
	link.start_position = offset
	link.end_position = -offset


func _find_and_place_room(target_transform: Transform3D, connection_type: String, must_preserve: bool) -> Variant:
	var pool: Array = []
	for scene in level_scenes:
		pool.append(room_templates[scene])

	# Unrelated rooms elsewhere on the map may still have unconnected doors
	# waiting for their own (possibly fallback) room. Reserve the footprint
	# each of those doors would need for its default fallback room so this
	# placement doesn't box them in and leave them impossible to fill later.
	# This is only a *preference*: _search_for_placement tracks it as a soft
	# tie-breaker within its normal single pass rather than running a whole
	# second search, so we don't multiply how many frames a placement can
	# take (and with it, the window for a reentrant call - e.g. the player
	# opening a freshly spawned door mid-search - to land on stale state).
	var reserved_bounds := _get_unconnected_door_reservation_bounds()

	var placement = await _search_for_placement(pool, target_transform, connection_type, must_preserve, reserved_bounds)
	if placement != null:
		return placement

	var fallback_template: RoomTemplate = default_templates.get(connection_type)
	if fallback_template == null:
		print("[RoomGenerator]    pool exhausted for ", connection_type, " and no default room is configured")
		return null

	print("[RoomGenerator]    pool exhausted for ", connection_type, ", trying default room '", fallback_template.scene.resource_path.get_file(), "'")
	placement = await _search_for_placement([fallback_template], target_transform, connection_type, false, reserved_bounds)
	if placement != null:
		return placement

	# Even the default room couldn't find a spot that's collision-free
	# against real, already-placed geometry (reservations aside). Rather
	# than leaving the door disconnected - a broken/impossible layout -
	# force the default room into place anyway; a rare visual overlap is
	# preferable to a generation failure.
	print("[RoomGenerator]    default room collided against real geometry in every attempt for ", connection_type, "; forcing placement so the door still connects")
	return _force_place_template(fallback_template, target_transform, connection_type)


func _get_unconnected_door_reservation_bounds() -> Array[AABB]:
	var reserved: Array[AABB] = []

	for door_node in doors.keys():
		var record: DoorRecord = doors[door_node]
		if record.connected or record.pending:
			continue

		var fallback_template: RoomTemplate = default_templates.get(record.connection_type)
		if fallback_template == null:
			continue

		var connector = _find_compatible_door(fallback_template, record.connection_type)
		if connector == null:
			continue

		var reservation_target_transform = door_node.global_transform.rotated_local(Vector3.UP, PI)
		var reservation_transform = reservation_target_transform * connector.local_transform.affine_inverse()
		var reservation_bounds := _transform_bounds(fallback_template.bounds, reservation_transform)
		reserved.append_array(reservation_bounds)

	return reserved


func _force_place_template(template: RoomTemplate, target_transform: Transform3D, connection_type: String) -> Variant:
	var connector = _find_compatible_door(template, connection_type)
	if connector == null:
		return null

	var candidate_transform: Transform3D = target_transform * connector.local_transform.affine_inverse()
	var candidate_bounds := _transform_bounds(template.bounds, candidate_transform)
	if candidate_bounds.is_empty():
		return null

	return {
		"template": template,
		"transform": candidate_transform,
		"connecting_door": connector,
		"bounds": candidate_bounds,
	}


const PROBE_OK: int = 0
const PROBE_REJECTED: int = 1
const PROBE_RESERVATION_ONLY: int = 2


func _search_for_placement(templates: Array, target_transform: Transform3D, connection_type: String, must_preserve: bool, reserved_bounds: Array[AABB] = []) -> Variant:
	if templates.is_empty():
		return null

	# A candidate that's completely clean (no collision with real rooms OR
	# reserved fallback footprints) always wins immediately. If none turns
	# up, we fall back to the first candidate seen that was only blocked by
	# a *reservation* (never a real room) rather than exhausting the whole
	# attempt budget and forcing an overlap with real geometry unnecessarily.
	var soft_fallback: Variant = null

	var attempts := 0
	while attempts < MAX_PLACEMENT_ATTEMPTS:
		attempts += 1

		for template in _shuffled(templates):
			var result = _try_template(template, target_transform, connection_type, must_preserve, reserved_bounds)
			if result != null:
				if not result.reservation_conflict:
					return result
				if soft_fallback == null:
					soft_fallback = result

		if attempts % YIELD_EVERY_N_ATTEMPTS == 0:
			await get_tree().process_frame

	if soft_fallback != null:
		print("[RoomGenerator]    used a reservation-conflicting (but real-collision-free) spot for ", connection_type, " after no fully clean spot was found")
	return soft_fallback


func _try_template(template: RoomTemplate, target_transform: Transform3D, connection_type: String, must_preserve: bool, reserved_bounds: Array[AABB] = []) -> Variant:
	var matching_doors: Array = []
	for door in template.doors:
		if is_compatible(connection_type, door.group):
			matching_doors.append(door)

	if matching_doors.is_empty():
		return null
	if must_preserve and matching_doors.size() < 2:
		return null

	for door in _shuffled(matching_doors):
		var candidate_transform: Transform3D = target_transform * door.local_transform.affine_inverse()
		var candidate_bounds := _transform_bounds(template.bounds, candidate_transform)

		if candidate_bounds.is_empty():
			continue
		if _bounds_collide_with_any(candidate_bounds, _placed_bounds_cache):
			continue

		var reservation_conflict := _bounds_collide_with_any(candidate_bounds, reserved_bounds)

		var probe_result := _probe_validate(template, candidate_transform, door, candidate_bounds, reserved_bounds)
		if probe_result == PROBE_REJECTED:
			print("[RoomGenerator]    '", template.scene.resource_path.get_file(), "' door '", door.path, "' rejected: a sub-door has no room to exist")
			continue
		if probe_result == PROBE_RESERVATION_ONLY:
			reservation_conflict = true

		return {
			"template": template,
			"transform": candidate_transform,
			"connecting_door": door,
			"bounds": candidate_bounds,
			"reservation_conflict": reservation_conflict,
		}

	return null


func _probe_validate(template: RoomTemplate, candidate_transform: Transform3D, connecting_door, candidate_bounds: Array[AABB], reserved_bounds: Array[AABB] = []) -> int:
	var trial_bounds := candidate_bounds.duplicate()
	var reservation_conflict := false

	for door in template.doors:
		if door == connecting_door:
			continue

		var probe_template: RoomTemplate = default_templates.get(door.group)
		if probe_template == null:
			continue

		var probe_connector = _find_compatible_door(probe_template, door.group)
		if probe_connector == null:
			continue

		var door_world_transform = candidate_transform * door.local_transform
		var probe_target_transform = door_world_transform.rotated_local(Vector3.UP, PI)
		var probe_transform = probe_target_transform * probe_connector.local_transform.affine_inverse()
		var probe_bounds := _transform_bounds(probe_template.bounds, probe_transform)

		if probe_bounds.is_empty():
			continue
		if _bounds_collide_with_any(probe_bounds, _placed_bounds_cache):
			return PROBE_REJECTED
		if _bounds_collide_with_any(probe_bounds, trial_bounds):
			return PROBE_REJECTED
		if _bounds_collide_with_any(probe_bounds, reserved_bounds):
			reservation_conflict = true

		trial_bounds.append_array(probe_bounds)

	return PROBE_RESERVATION_ONLY if reservation_conflict else PROBE_OK


func _find_compatible_door(template: RoomTemplate, group: String) -> Variant:
	for door in template.doors:
		if is_compatible(group, door.group):
			return door
	return null

func _commit_placement(placement: Dictionary) -> Node3D:
	var template: RoomTemplate = placement.template
	var room_node: Node3D = template.scene.instantiate()
	add_child(room_node)
	room_node.global_transform = placement.transform

	if DEBUG_VISUAL_GENERATION:
		_debug_draw_bounds(placement.bounds, Color(0.0, 0.5, 1.0, 0.4))

	var connecting_door = placement.connecting_door
	var door_instance := room_node.get_node_or_null(connecting_door.path)
	if door_instance:
		door_instance.queue_free()

	return room_node

func _register_room(room_node: Node3D, bounds: Array[AABB], excluded_door_path: NodePath = NodePath()) -> RoomRecord:
	var room := RoomRecord.new()
	room.node = room_node
	room.bounds = bounds
	rooms[room_node] = room

	if DEBUG_VISUAL_GENERATION:
		_debug_draw_bounds(bounds, Color(0.0, 0.5, 1.0, 0.4))

	for door_node in get_room_doors(room_node):
		if excluded_door_path != NodePath() and room_node.get_path_to(door_node) == excluded_door_path:
			continue

		var connection_type := get_door_connection_type(door_node)
		if connection_type.is_empty():
			continue

		var record := DoorRecord.new()
		record.node = door_node
		record.room_node = room_node
		record.connection_type = connection_type

		doors[door_node] = record
		room.doors.append(door_node)
		_increment_door_count(connection_type)

	return room


func _unregister_room(room_node: Node3D) -> void:
	if not rooms.has(room_node):
		return

	var room_record: RoomRecord = rooms[room_node]
	for door_node in room_record.doors:
		if doors.has(door_node):
			var record: DoorRecord = doors[door_node]
			if not record.connected:
				_decrement_door_count(record.connection_type)
			doors.erase(door_node)

	rooms.erase(room_node)
	explored_rooms.erase(room_node)
	unexplored_rooms.erase(room_node)
	_rebuild_bounds_cache()

	room_node.queue_free()


func _rebuild_bounds_cache() -> void:
	_placed_bounds_cache.clear()
	for room_node in rooms:
		_placed_bounds_cache.append_array(rooms[room_node].bounds)


func _shuffled(array: Array) -> Array:
	var copy := array.duplicate()
	for i in range(copy.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = copy[i]
		copy[i] = copy[j]
		copy[j] = tmp
	return copy


func _transform_bounds(bounds: Array[AABB], transform: Transform3D) -> Array[AABB]:
	var result: Array[AABB] = []
	for b in bounds:
		result.append(transform * b)
	return result


func _bounds_collide_with_any(bounds_a: Array[AABB], bounds_b: Array[AABB]) -> bool:
	for a in bounds_a:
		for b in bounds_b:
			if bounds_collide(a, b):
				return true
	return false


func bounds_collide(a: AABB, b: AABB) -> bool:
	var abs_a := a.abs()
	var abs_b := b.abs()

	var size_a := Vector3(
		max(abs_a.size.x - COLLISION_EPSILON, 0.001),
		max(abs_a.size.y - COLLISION_EPSILON, 0.001),
		max(abs_a.size.z - COLLISION_EPSILON, 0.001)
	)
	var pos_a := abs_a.position + (abs_a.size - size_a) * 0.5
	var shrunk_a := AABB(pos_a, size_a)

	var size_b := Vector3(
		max(abs_b.size.x - COLLISION_EPSILON, 0.001),
		max(abs_b.size.y - COLLISION_EPSILON, 0.001),
		max(abs_b.size.z - COLLISION_EPSILON, 0.001)
	)
	var pos_b := abs_b.position + (abs_b.size - size_b) * 0.5
	var shrunk_b := AABB(pos_b, size_b)

	return shrunk_a.intersects(shrunk_b)


func get_room_aabb_list(room: Node, relative_to: Node3D = null) -> Array[AABB]:
	var aabb_list: Array[AABB] = []
	var inverse := Transform3D.IDENTITY
	if relative_to:
		inverse = relative_to.global_transform.affine_inverse()

	var bounds_node := room.get_node_or_null("Bounds")

	if bounds_node != null:
		for child in bounds_node.get_children():
			if child is VisualInstance3D:
				var global_aabb: AABB = child.global_transform * child.get_aabb()
				aabb_list.append(inverse * global_aabb)
	else:
		var to_check: Array[Node] = [room]
		while to_check.size() > 0:
			var current: Node = to_check.pop_back()

			if current is GeometryInstance3D:
				var global_aabb: AABB = current.global_transform * current.get_aabb()
				aabb_list.append(inverse * global_aabb)

			for child in current.get_children():
				to_check.append(child)

	return aabb_list


func find_navigation_region(root: Node) -> NavigationRegion3D:
	var to_check: Array[Node] = [root]
	while to_check.size() > 0:
		var current: Node = to_check.pop_back()
		if current is NavigationRegion3D:
			return current
		for child in current.get_children():
			to_check.append(child)
	return null


func _debug_draw_bounds(bounds_list: Array[AABB], color: Color) -> void:
	for aabb in bounds_list:
		var mesh_instance := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = aabb.size

		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

		mesh_instance.mesh = box
		mesh_instance.material_override = mat
		mesh_instance.global_position = aabb.get_center()

		add_child(mesh_instance)
