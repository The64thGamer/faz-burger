extends Node3D
class_name Animatronic

@export var animatronicName : String
@export var currentHealth : int = 100
@export var damageImmune : Array[damageType]
@export var damageCritical : Array[damageType]
@export var damageWeak : Array[damageType]

var animatronicMajorState : majorState

enum damageType{
	normal,
	water,
	fire,
	electric
}

enum majorState{
	spawning,
	roaming,
	leaving,
	dead,
	reviving,
}

const DAMAGE_CRITICAL : float = 1.6
const DAMAGE_WEAK : float = 0.3

func recieveDamage(type: damageType, value: int) -> void:
	if type in damageImmune:
		return 
	elif type in damageCritical:
		value *= DAMAGE_CRITICAL
	elif type in damageWeak:
		value *= DAMAGE_WEAK
		
	value = ceil(value)	
	currentHealth -= value
