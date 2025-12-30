extends Node2D
class_name Unit

enum Element { PHYS, FIRE, ICE, ELEC, WIND }
enum Affinity { NORMAL, WEAK, RESIST, BLOCK, ABSORB }

@export var unit_name: String = "Unit"
@export var is_player: bool = false

@export var max_hp: int = 100
@export var hp: int = 100
@export var max_sp: int = 50
@export var sp: int = 50

@export var strength: int = 10
@export var magic: int = 10
@export var endurance: int = 5
@export var agility: int = 10
@export var luck: int = 5

var affinities: Dictionary = {} # element -> affinity
var is_knocked_down := false
var guarding := false
var alive := true

func set_affinity(element: int, affinity: int) -> void:
	affinities[element] = affinity

func get_affinity(element: int) -> int:
	return affinities.get(element, Affinity.NORMAL)

func apply_damage(dmg: int) -> void:
	if not alive:
		return
	hp = clamp(hp - dmg, 0, max_hp)
	if hp <= 0:
		alive = false
		is_knocked_down = false
		hide() # quick prototype “death”
