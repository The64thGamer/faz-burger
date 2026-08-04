extends Node3D

@onready var player_body: CollisionObject3D = $"../.."
@onready var distance_reference: Node3D = $".."

@export var mouse_sens := 0.003
@export var pitch_min_deg := -60.0
@export var pitch_max_deg := 70.0
@export var playerControlled := true

@export var collision_mask := 1
@export var collision_margin := 0.1
@export var lerp_speed := 12.0

@export var base_max_distance := 5.0
@export var sample_count := 8
@export var sample_max_length := 10.0
@export var sample_min_vertical_deg := 0.0
@export var sample_max_vertical_deg := 45.0
@export var sample_update_interval := 0.2
@export var max_distance_lerp_speed := 2.0

var pitch := 0.0
var yaw := 0.0
var _current_distance := 0.0
var _max_distance := 0.0
var _max_distance_target := 0.0
var _sample_dirs: Array[Vector3] = []
var _sample_timer := 0.0

func _ready():
	_max_distance = base_max_distance
	_max_distance_target = base_max_distance
	_build_sample_directions()

func _unhandled_input(event):
	if event is InputEventMouseMotion and playerControlled:
		yaw -= event.relative.x * mouse_sens
		pitch = clamp(
			pitch - event.relative.y * mouse_sens,
			deg_to_rad(pitch_min_deg),
			deg_to_rad(pitch_max_deg)
		)

func _physics_process(delta):
	var pivot := get_parent() as Node3D
	if not pivot:
		return

	rotation.x = pitch
	rotation.y = yaw

	_sample_timer -= delta
	if _sample_timer <= 0.0:
		_sample_timer = sample_update_interval
		_max_distance_target = _sample_max_distance()

	if max_distance_lerp_speed > 0.0:
		_max_distance = lerp(_max_distance, _max_distance_target, 1.0 - exp(-max_distance_lerp_speed * delta))
	else:
		_max_distance = _max_distance_target

	var space_state = get_world_3d().direct_space_state
	var from = pivot.global_transform.origin
	var back_dir = global_transform.basis.z.normalized()
	var to = from + back_dir * _max_distance

	var query = PhysicsRayQueryParameters3D.create(from, to)
	query.collision_mask = collision_mask
	if player_body:
		query.exclude = [player_body.get_rid()]

	var result = space_state.intersect_ray(query)

	var target_distance := _max_distance
	if result:
		var hit_dist = from.distance_to(result.position)
		target_distance = max(hit_dist - collision_margin, 0.0)

	if lerp_speed > 0.0:
		_current_distance = lerp(_current_distance, target_distance, 1.0 - exp(-lerp_speed * delta))
	else:
		_current_distance = target_distance

	global_transform.origin = from + back_dir * _current_distance

func _build_sample_directions():
	_sample_dirs.clear()
	var golden_angle = PI * (3.0 - sqrt(5.0))
	for i in sample_count:
		var t = float(i) / max(sample_count - 1, 1)
		var vert_deg = lerp(sample_min_vertical_deg, sample_max_vertical_deg, t)
		var phi = deg_to_rad(vert_deg)
		var theta = i * golden_angle
		var dir = Vector3(
			cos(phi) * cos(theta),
			sin(phi),
			cos(phi) * sin(theta)
		)
		_sample_dirs.append(dir.normalized())

func _sample_max_distance() -> float:
	if not distance_reference or _sample_dirs.is_empty():
		return base_max_distance

	var space_state = get_world_3d().direct_space_state
	var origin = distance_reference.global_transform.origin
	var total := 0.0

	for dir in _sample_dirs:
		var to = origin + dir * sample_max_length
		var query = PhysicsRayQueryParameters3D.create(origin, to)
		query.collision_mask = collision_mask
		if player_body:
			query.exclude = [player_body.get_rid()]

		var result = space_state.intersect_ray(query)
		if result:
			total += origin.distance_to(result.position)
		else:
			total += sample_max_length

	return total / _sample_dirs.size()
