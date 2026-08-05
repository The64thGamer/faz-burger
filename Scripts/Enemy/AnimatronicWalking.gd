extends Animatronic

@export var walkSpeed : float = 3.0

var navigationAgent: NavigationAgent3D
var characterBody = null

func _ready():
	navigationAgent = NavigationAgent3D.new()
	add_child(navigationAgent)
	
	navigationAgent.avoidance_enabled = true
	navigationAgent.velocity_computed.connect(_on_velocity_computed)
	
	navigationAgent.radius = 0.5
	navigationAgent.height = 2.0
	
	var s = self
	if s is CharacterBody3D:
		characterBody = s

	await get_tree().physics_frame

func _process(delta: float) -> void:
	var player = get_tree().get_first_node_in_group("Player") as Node3D
	if player:
		navigationAgent.target_position = player.global_position

func _physics_process(delta: float) -> void:
	if characterBody == null or navigationAgent.is_navigation_finished():
		return
		
	var next_point = navigationAgent.get_next_path_position()
	var direction = (next_point - global_position).normalized()
	var intended_velocity = direction * walkSpeed

	if navigationAgent.avoidance_enabled:
		navigationAgent.set_velocity(intended_velocity)
	else:
		_on_velocity_computed(intended_velocity)

func _on_velocity_computed(safe_velocity: Vector3) -> void:
	if characterBody:
		characterBody.velocity = safe_velocity
		characterBody.move_and_slide()
