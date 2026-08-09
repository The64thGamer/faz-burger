extends Control

@export var blinkHealth = 1

@onready var bar : ProgressBar = $ProgressBar
@onready var blackBox : ColorRect = $Blink

var state : blinkState = blinkState.blink
var timer = 0
var firstFrameOfState = true

const blinkSpeed = 10
const blinkMaxHealth = 1
const blinkDecay = 0.1

enum blinkState{
	none,
	goingDown,
	blink,
	goingUp,
}

func _process(delta: float) -> void:
	
	blinkHealth -= delta * blinkDecay
	bar.value = blinkHealth
	if blinkHealth <= 0:
		state = blinkState.goingDown
		firstFrameOfState = true
		blinkHealth = blinkMaxHealth
	
	if firstFrameOfState:
		match(state):
			blinkState.none:
				timer = 0
			blinkState.blink:
				timer = 1
		firstFrameOfState = false
	else:
		match(state):
			blinkState.blink:
				state = blinkState.goingUp
			blinkState.goingDown:
				if timer >= 1:
					state = blinkState.blink
					firstFrameOfState = true
				timer += delta * blinkSpeed
			blinkState.goingUp:
				if timer <= 0:
					state = blinkState.none
					firstFrameOfState = true
				timer -= delta * blinkSpeed
	blackBox.modulate.a = lerp(0.0,1.0, timer)
