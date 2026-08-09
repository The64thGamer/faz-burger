extends CharacterBody3D
class_name Player

@onready var cursor : TextureRect = $"Cam Pivot/Camera3D/CanvasLayer2/UI/Cursor"
@onready var camera : Camera3D = $"Cam Pivot/Camera3D"

const WALK_SPEED = 3.0
const SPRINT_SPEED = 6.0
const SPRINT_RAMP_TIME = 4.0
const ACCEL = 20.0
const STOP_DECEL = 4.0
const RELEASE_GRACE = 0.1
const MOUSE_SENS = 0.003
const INTERACT_DISTANCE = 5.0

var move_time := 0.0
var release_timer := 0.0
var target_speed := WALK_SPEED
var wants_to_interact := false

var shakeTimer = 0
var shakeIntensity = 0
var shakePosition = Vector3.ZERO

var cursor_textures := {
	"Attack": preload("res://UI/Cursors/Attack.png"),
	"Closet": preload("res://UI/Cursors/Closet.png"),
	"Fake Closet": preload("res://UI/Cursors/Closet.png"),
	"Slide Door": preload("res://UI/Cursors/Door.png"),
	"Fake Door": preload("res://UI/Cursors/Door.png"),
	"Light": preload("res://UI/Cursors/Light.png"),
	"Vent": preload("res://UI/Cursors/Vent.png"),
	"Fake Vent": preload("res://UI/Cursors/Vent.png"),
	"Wood Door": preload("res://UI/Cursors/WoodDoor.png"),
	"Fake Wood Door": preload("res://UI/Cursors/WoodDoor.png")
}

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _unhandled_input(event):
	if event is InputEventMouseMotion:
		rotate_y(-event.relative.x * MOUSE_SENS)
	
	if event.is_action_pressed("Switch"):
		wants_to_interact = true
		
	if event.is_action_pressed("Pause"):
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		else:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func startShake(time:float,intensity:float,globalPosition:Vector3) -> void:
	shakeTimer = time
	shakeIntensity = intensity
	shakePosition = globalPosition

func _process(delta: float) -> void:
	if shakeTimer > 0:
		shakeTimer -= delta
		camera.position = Vector3(getRandShake(),getRandShake(),getRandShake())
	else:
		camera.position = Vector3.ZERO

func getRandShake() -> float:
	return ((randf() * 2.0)-1.0) * lerp(0.0,shakeIntensity,shakeTimer) * lerp(1.0,0.0,global_position.distance_to(shakePosition) * .1)

func _physics_process(delta):
	_update_cursor()

	if wants_to_interact:
		wants_to_interact = false
		try_interact()

	var input_dir = Input.get_vector("Left", "Right", "Forward", "Backward")
	var wishdir = (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()

	if wishdir:
		release_timer = 0.0
		move_time += delta
	else:
		release_timer += delta
		if release_timer >= RELEASE_GRACE:
			move_time = 0.0

	target_speed = lerp(WALK_SPEED, SPRINT_SPEED, clamp(move_time / SPRINT_RAMP_TIME, 0.0, 1.0))

	if wishdir:
		var current_speed = velocity.dot(wishdir)
		var add_speed = clamp(target_speed - current_speed, 0, ACCEL * delta * target_speed)
		velocity += wishdir * add_speed
		var flat_speed = Vector3(velocity.x, 0, velocity.z).length()
		if flat_speed > target_speed:
			var scale = target_speed / flat_speed
			velocity.x *= scale
			velocity.z *= scale
	else:
		var speed = Vector3(velocity.x, 0, velocity.z).length()
		if speed > 0:
			var drop = speed * STOP_DECEL * delta
			var scale = max(speed - drop, 0) / speed
			velocity.x *= scale
			velocity.z *= scale
	velocity.y -= 0.9
	move_and_slide()

	var flat_speed_after = Vector3(velocity.x, 0, velocity.z).length()
	if flat_speed_after < target_speed * 0.5:
		move_time = 0.0

func _get_interactable() -> Node:
	var world_3d = get_world_3d()
	if not world_3d:
		return null

	var space_state = world_3d.direct_space_state
	if not space_state:
		return null

	var origin = camera.global_position
	var end = origin + (-camera.global_transform.basis.z * INTERACT_DISTANCE)

	var query = PhysicsRayQueryParameters3D.create(origin, end)
	query.collision_mask = (1 << 0) | (1 << 8)
	query.exclude = [get_rid()]
	query.collide_with_areas = true
	var result = space_state.intersect_ray(query)

	if result:
		var hit_collider = result.collider
		var current_node: Node = hit_collider
		while current_node:
			if current_node.is_in_group("Interactables"):
				return current_node
			current_node = current_node.get_parent()

	return null

func try_interact() -> void:
	var interactable = _get_interactable()
	if interactable:
		if interactable.has_method("interact"):
			interactable.interact()

func _update_cursor() -> void:
	if not cursor:
		return

	var interactable = _get_interactable()
	if interactable:
		var matched_texture: Texture2D = null

		for group_name in cursor_textures.keys():
			if interactable.is_in_group(group_name):
				matched_texture = cursor_textures[group_name]
				break

		if not matched_texture:
			matched_texture = cursor_textures["Attack"]

		cursor.texture = matched_texture
		cursor.visible = true
	else:
		cursor.visible = false
		cursor.texture = null
		
