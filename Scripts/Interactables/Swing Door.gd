extends Node3D
@export var swingAngle : float = -181
@export var closeSpeed : float = 20
@export var openSpeed : float = 8
@export var openSound : AudioStream
@export var closeSound : AudioStream
@export var thudSound : AudioStream

var open : bool = false
var animating : bool = false
var cooldown : float = 0
var firstTimeOpen : bool = true
var bodies : int = 0

@onready var door : Node3D = $Hinge
@onready var soundPlayerA : AudioStreamPlayer3D = $Hinge/AudioA
@onready var soundPlayerC : AudioStreamPlayer3D = $Hinge/AudioC

func interact() -> void:
	if open:
		closeDoor()
	else:
		openDoor()

func addBody(body: Node3D) ->void:
	if bodies == 0:
		openDoor()
	bodies += 1
	
func removeBody(body: Node3D) ->void:
	bodies -= 1
	if bodies <= 0:
		bodies = 0
		closeDoor()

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
	if open:
		if animating:
			door.rotation_degrees.y = max(swingAngle, door.rotation_degrees.y - (delta * openSpeed))
		if door.rotation_degrees.y <= swingAngle:
			animating = false
			soundPlayerC.stream = thudSound
			soundPlayerC.play()
	else:
		if animating:
			door.rotation_degrees.y = min(0, door.rotation_degrees.y + (delta * closeSpeed))
		if door.rotation_degrees.y >= 0:
			animating = false
			soundPlayerC.stream = thudSound
			soundPlayerC.play()
