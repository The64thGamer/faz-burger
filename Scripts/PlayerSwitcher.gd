extends Camera3D
class_name PlayerSwitcher

@export var currentState : playerState = playerState.william

enum playerState{
	none,
	vanny,
	william
}

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	#switchWilliam()

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("Switch"):
		match(currentState):
			playerState.none:
				print("Attempting Switching Player State from None")
			playerState.vanny:
				switchWilliam()
			playerState.william:
				switchVanny()

func switchWilliam() -> void:
	print("Switching to William")
	currentState = playerState.william
	reparent(get_tree().get_first_node_in_group("WilliamCam") as Node3D, false)
	for child in get_tree().get_nodes_in_group("Player"):
		child.playerChange(currentState)

func switchVanny() -> void:
	print("Switching to Vanny")
	currentState = playerState.vanny
	reparent(get_tree().get_first_node_in_group("VannyCam") as Node3D, false)
	for child in get_tree().get_nodes_in_group("Player"):
		child.playerChange(currentState)

func _process(delta: float) -> void:
	pass
