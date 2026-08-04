extends CharacterBody3D

var playerControlled = false

@onready var camera: Node3D = $"Cam Offset/Cam Pivot"

enum vannyStates{
	idle,
	walking,
	singlejump,
	doublejump,
	triplejump,
	diving,
}

func playerChange(name:PlayerSwitcher.playerState) -> void:
	if name != PlayerSwitcher.playerState.vanny:
		playerControlled = false
	else:
		playerControlled = true

func _physics_process(delta):
	
