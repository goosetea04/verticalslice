extends Node2D

@onready var player: CharacterBody2D = $Player
@onready var interact_area: Area2D = $Player/InteractArea
@onready var hint: Label = $UI/InteractHint

@export var battle_scene: PackedScene

var current_enemy: Area2D = null

func _ready() -> void:
	hint.visible = false

func _process(_dt: float) -> void:
	_find_nearby_enemy()

	if current_enemy != null:
		hint.visible = true
		hint.text = "X: Engage"
		# Optional: position hint above enemy
		hint.global_position = current_enemy.global_position + Vector2(-30, -60)
	else:
		hint.visible = false

	if current_enemy != null and Input.is_action_just_pressed("interact"):
		_start_battle(current_enemy)

func _find_nearby_enemy() -> void:
	current_enemy = null
	var overlaps = interact_area.get_overlapping_areas()
	for a in overlaps:
		if a.is_in_group("Enemies"):
			current_enemy = a
			return

func _start_battle(enemy: Area2D) -> void:
	# Hide/disable overworld visuals (quick approach)
	$Enemies.visible = false
	player.set_physics_process(false)
	hint.visible = false

	# Instantiate battle scene
	var battle = battle_scene.instantiate()
	add_child(battle)

	# OPTIONAL: pass info (enemy type) into battle
	if battle.has_method("set_encounter"):
		battle.call("set_encounter", enemy.name)
