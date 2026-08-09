extends Node3D
@export var lowPosition : float = 1.5
@export var highPosition : float = 4.5
@export var closeSpeed : float = 20
@export var openSpeed : float = 8
@export var openCooldown : float = 0.2
@export var closeCooldown : float = 0.3
@export var openSound : AudioStream
@export var closeSound : AudioStream
@export var errorSound : AudioStream
@export var thudSound : AudioStream

var open : bool = false
var animating : bool = false
var cooldown : float = 0
var firstTimeOpen : bool = true

@onready var door : Node3D = $Mesh
@onready var soundPlayerA : AudioStreamPlayer3D = $Mesh/AudioA
@onready var soundPlayerB : AudioStreamPlayer3D = $Mesh/AudioB
@onready var soundPlayerC : AudioStreamPlayer3D = $Mesh/AudioC

func interact() -> void:
	if animating || cooldown > 0:
		errorDoor()
		return
	if open:
		closeDoor()
	else:
		openDoor()


func errorDoor() -> void:
	soundPlayerB.stream = errorSound
	soundPlayerB.play()

func openDoor() -> void:
	if firstTimeOpen:
		firstTimeOpen = false;
		get_tree().get_first_node_in_group("Map").on_door_opened(self)
		
	print("Door '" + name + "' Opened")
	open = true
	soundPlayerA.stream = openSound
	soundPlayerA.play()
	animating = true
	
func closeDoor() -> void:
	print("Door '" + name + "' Closed")
	open = false
	soundPlayerA.stream = closeSound
	soundPlayerA.play()
	animating = true

func _process(delta: float) -> void:
	var progress = clamp(inverse_lerp(lowPosition, highPosition, door.position.y), 0.0, 1.0)
	
	if open:
		if door.position.y < highPosition:
			var speed_factor = remap(1.0 - progress, 0.0, 1.0, 0.2, 1.0)
			door.position.y += openSpeed * speed_factor * delta
		if door.position.y >= highPosition:
			if animating:
				door.position.y = highPosition
				animating = false
				cooldown = openCooldown
			else:
				cooldown -= delta
	else:
		if door.position.y > lowPosition:
			var speed_factor = remap(1.0 - progress, 0.0, 1.0, 0.2, 1.0)
			door.position.y -= closeSpeed * speed_factor * delta
		if door.position.y <= lowPosition:
			if animating:
				animating = false
				door.position.y = lowPosition
				cooldown = closeCooldown
				soundPlayerC.stream = thudSound
				soundPlayerC.play()
				(get_tree().get_first_node_in_group("Player") as Player).startShake(0.2,0.2,global_position)
			else:
				cooldown -= delta
