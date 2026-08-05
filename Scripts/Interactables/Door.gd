extends Node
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

var open : bool
var animating : bool
var cooldown : float = 0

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

func _ready() -> void:
	openDoor()

func errorDoor() -> void:
	soundPlayerB.stream = errorSound
	soundPlayerB.play()

func openDoor() -> void:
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
			door.position.y = min(door.position.y, highPosition)
		else:
			if animating:
				animating = false
				cooldown = openCooldown
			else:
				cooldown -= delta
	else:
		if door.position.y > lowPosition:
			var speed_factor = remap(1.0 - progress, 0.0, 1.0, 0.2, 1.0)
			door.position.y -= closeSpeed * speed_factor * delta
			door.position.y = max(door.position.y, lowPosition)
		else:
			if animating:
				animating = false
				cooldown = closeCooldown
				soundPlayerC.stream = thudSound
				soundPlayerC.play()
			else:
				cooldown -= delta
