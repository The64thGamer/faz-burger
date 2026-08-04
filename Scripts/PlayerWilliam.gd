extends CharacterBody3D

@onready var model : Node3D = $William

const WALK_SPEED = 6.0
const SPRINT_SPEED = 10.0
const SPRINT_RAMP_TIME = 4.0
const ACCEL = 20.0
const STOP_DECEL = 4.0
const RELEASE_GRACE = 0.1
const MOUSE_SENS = 0.003

var move_time := 0.0
var release_timer := 0.0
var target_speed := WALK_SPEED

var playerControlled = false

func playerChange(name:PlayerSwitcher.playerState) -> void:
	if name != PlayerSwitcher.playerState.william:
		playerControlled = false
		model.visible = true
	else:
		playerControlled = true
		model.visible = false

func _unhandled_input(event):
	if event is InputEventMouseMotion && playerControlled:
		rotate_y(-event.relative.x * MOUSE_SENS)

func _physics_process(delta):
	var input_dir = Input.get_vector("Left", "Right", "Forward", "Backward")
	if !playerControlled:
		input_dir = Vector2.ZERO
	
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

	move_and_slide()

	var flat_speed_after = Vector3(velocity.x, 0, velocity.z).length()
	if flat_speed_after < target_speed * 0.5:
		move_time = 0.0
