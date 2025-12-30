extends Node

@onready var protag = $"../Arena/Protag" as Unit
@onready var enemy = $"../Arena/Enemy" as Unit
@onready var king = $"../Arena/King" as Unit

@onready var command_ui = $"../UI/CommandUI" as Control
@onready var prompt_label = $"../UI/CommandUI/Bar/Prompt" as Label
@onready var commands_label = $"../UI/CommandUI/Bar/Commands" as Label
@onready var target_label = $"../UI/CommandUI/Bar/Target" as Label
@onready var feedback_label = $"../UI/CommandUI/Bar/Feedback" as Label

@onready var holdup_ui = $"../UI/HoldUpUI" as Control
@onready var holdup_text = $"../UI/HoldUpUI/Panel/HoldUpText" as Label
@onready var holdup_commands = $"../UI/HoldUpUI/Panel/HoldUpCommands" as Label

enum Phase { PLAYER_INPUT, ENEMY_ACT, HOLD_UP, BUSY, VICTORY, DEFEAT }

var units: Array[Unit] = []
var turn_index = 0
var current: Unit

var phase: int = Phase.BUSY

var selected_target_index = 0
var player_targets: Array[Unit] = []

var one_more_used_this_turn = false


func _ready() -> void:
	randomize()

	# Affinities (hardcoded)
	protag.set_affinity(Unit.Element.ICE, Unit.Affinity.WEAK)
	protag.set_affinity(Unit.Element.FIRE, Unit.Affinity.RESIST)

	enemy.set_affinity(Unit.Element.FIRE, Unit.Affinity.WEAK)

	king.set_affinity(Unit.Element.FIRE, Unit.Affinity.WEAK)
	king.set_affinity(Unit.Element.ICE, Unit.Affinity.BLOCK)

	units = [protag, king, enemy]
	_sort_turns()

	_setup_ui()
	_start_turn()


# ✅ Restart works regardless of phase (Victory/Defeat included)
func _unhandled_input(event: InputEvent) -> void:
	if phase == Phase.VICTORY or phase == Phase.DEFEAT:
		if event is InputEventKey and event.pressed and not event.echo:
			if event.keycode == KEY_R:
				_restart_battle()


func _restart_battle() -> void:
	# Safety: if hit-stop messed with time_scale, reset it
	Engine.time_scale = 1.0
	get_tree().reload_current_scene()


func _setup_ui() -> void:
	prompt_label.text = ""
	commands_label.text = ""
	target_label.text = ""
	feedback_label.text = ""
	holdup_ui.visible = false


func _process(_dt: float) -> void:
	if phase == Phase.PLAYER_INPUT:
		_handle_player_input()
	elif phase == Phase.HOLD_UP:
		_handle_holdup_input()


func _handle_player_input() -> void:
	# Target cycle
	if Input.is_action_just_pressed("ui_left"):
		_cycle_target(-1)
	if Input.is_action_just_pressed("ui_right"):
		_cycle_target(1)

	# Actions (A/S/D)
	if Input.is_key_pressed(KEY_A) and Input.is_key_label_pressed(KEY_A):
		_player_attack_phys()
	elif Input.is_key_pressed(KEY_S) and Input.is_key_label_pressed(KEY_S):
		_player_cast_agi()
	elif Input.is_key_pressed(KEY_D) and Input.is_key_label_pressed(KEY_D):
		_player_guard()


func _handle_holdup_input() -> void:
	# F = All Out, G = Break
	if Input.is_key_pressed(KEY_F) and Input.is_key_label_pressed(KEY_F):
		_all_out_attack()
	elif Input.is_key_pressed(KEY_G) and Input.is_key_label_pressed(KEY_G):
		_break_formation()


func _sort_turns() -> void:
	units = units.filter(func(u): return u.alive)
	units.sort_custom(func(a: Unit, b: Unit) -> bool:
		return a.agility > b.agility
	)


func _start_turn() -> void:
	_sort_turns()
	if units.size() == 0:
		_end_battle(true)
		return

	turn_index %= units.size()
	current = units[turn_index]

	one_more_used_this_turn = false
	feedback_label.text = ""

	# Knockdown skip
	if current.is_knocked_down:
		current.is_knocked_down = false
		_show_feedback("%s is down! Turn skipped." % current.unit_name)
		turn_index += 1
		_start_turn()
		return

	if current == protag:
		_enter_player_input()
	else:
		phase = Phase.ENEMY_ACT
		_enemy_take_action()


func _enter_player_input() -> void:
	phase = Phase.PLAYER_INPUT
	protag.guarding = false

	player_targets = _living_enemies()
	selected_target_index = clamp(selected_target_index, 0, max(0, player_targets.size() - 1))

	prompt_label.text = "What will you do?"
	commands_label.text = "A: Attack   S: Agi (5 SP)   D: Guard   ←/→: Target"
	_update_target_ui()


func _update_target_ui() -> void:
	if player_targets.size() == 0:
		target_label.text = "Target: (none)"
		return
	var t = player_targets[selected_target_index]
	target_label.text = "Target: %s  (HP %d/%d)%s" % [
		t.unit_name, t.hp, t.max_hp, (" [DOWN]" if t.is_knocked_down else "")
	]


func _cycle_target(dir: int) -> void:
	if player_targets.size() == 0:
		return
	selected_target_index = (selected_target_index + dir) % player_targets.size()
	_update_target_ui()


func _player_guard() -> void:
	if phase != Phase.PLAYER_INPUT:
		return
	protag.guarding = true
	_show_feedback("GUARD!")
	_end_player_action(false)


func _player_attack_phys() -> void:
	if phase != Phase.PLAYER_INPUT:
		return
	var t = _current_target()
	if t == null:
		return
	_execute_attack(protag, t, Unit.Element.PHYS, 16, 0)


func _player_cast_agi() -> void:
	if phase != Phase.PLAYER_INPUT:
		return
	if protag.sp < 5:
		_show_feedback("Not enough SP!")
		return
	var t = _current_target()
	if t == null:
		return
	_execute_attack(protag, t, Unit.Element.FIRE, 18, 5)


func _enemy_take_action() -> void:
	if not protag.alive:
		_end_battle(false)
		return

	# tiny AI
	var element = Unit.Element.PHYS
	var power = 16
	if current == king:
		element = Unit.Element.ICE
		power = 18

	# brief pause for “feel”
	await get_tree().create_timer(0.35).timeout
	_execute_attack(current, protag, element, power, 0)


func _execute_attack(attacker: Unit, target: Unit, element: int, base_power: int, sp_cost: int) -> void:
	phase = Phase.BUSY

	# spend SP if needed
	if sp_cost > 0:
		attacker.sp -= sp_cost

	# Core damage
	var atk = attacker.strength if element == Unit.Element.PHYS else attacker.magic
	var raw = max(1, (atk + base_power) - target.endurance)
	var dmg = int(raw * randf_range(0.9, 1.1))

	# Guard reduces damage
	if target.guarding:
		dmg = int(dmg * 0.5)

	# Affinity effects
	var affinity = target.get_affinity(element)
	var weak_hit = false
	var tag = ""

	match affinity:
		Unit.Affinity.WEAK:
			dmg = int(dmg * 1.5)
			weak_hit = true
			tag = "WEAK!"
		Unit.Affinity.RESIST:
			dmg = int(dmg * 0.5)
			tag = "RESIST"
		Unit.Affinity.BLOCK:
			dmg = 0
			tag = "BLOCK"
		Unit.Affinity.ABSORB:
			# not used yet
			pass
		_:
			pass

	# “hit-stop” micro freeze for Persona feel
	if weak_hit:
		_hit_stop(0.06)

	# Apply
	if dmg == 0:
		_show_feedback("%s" % tag)
	else:
		target.apply_damage(dmg)
		var feedback_text = ""
		if tag != "":
			feedback_text = "%s %d" % [tag, dmg]
		else:
			feedback_text = "%d" % dmg
		_show_feedback(feedback_text)

	# Knockdown
	if weak_hit and target.alive and not target.guarding:
		target.is_knocked_down = true

	# End checks
	if _all_enemies_dead():
		_end_battle(true)
		return
	if not protag.alive:
		_end_battle(false)
		return

	# Hold up check (player only)
	if attacker == protag and _all_enemies_down():
		_enter_hold_up()
		return

	# One More (player only, weak, once per turn)
	if attacker == protag and weak_hit and not one_more_used_this_turn:
		one_more_used_this_turn = true
		await get_tree().create_timer(0.15).timeout
		_show_feedback("ONE MORE!")
		await get_tree().create_timer(0.25).timeout
		_enter_player_input()
		return

	# normal end of action
	if attacker == protag:
		_end_player_action(false)
	else:
		turn_index += 1
		_start_turn()


func _end_player_action(_one_more: bool) -> void:
	turn_index += 1
	_start_turn()


func _enter_hold_up() -> void:
	phase = Phase.HOLD_UP
	holdup_ui.visible = true
	holdup_text.text = "HOLD UP!"
	holdup_commands.text = "F: All-Out Attack   G: Break"
	prompt_label.text = ""
	commands_label.text = ""
	target_label.text = ""


func _all_out_attack() -> void:
	holdup_ui.visible = false
	phase = Phase.BUSY

	_show_feedback("ALL-OUT ATTACK!")
	_hit_stop(0.08)

	for e in _living_enemies():
		var dmg = 25 + int(protag.strength * 0.7)
		e.apply_damage(dmg)

	# reset down
	for e in _living_enemies():
		e.is_knocked_down = false

	if _all_enemies_dead():
		_end_battle(true)
		return

	turn_index += 1
	_start_turn()


func _break_formation() -> void:
	holdup_ui.visible = false
	_show_feedback("You break formation…")
	turn_index += 1
	_start_turn()


func _living_enemies() -> Array[Unit]:
	var arr: Array[Unit] = []
	for e in [king, enemy]:
		if e.alive:
			arr.append(e)
	return arr


func _current_target() -> Unit:
	player_targets = _living_enemies()
	if player_targets.size() == 0:
		return null
	selected_target_index = clamp(selected_target_index, 0, player_targets.size() - 1)
	return player_targets[selected_target_index]


func _all_enemies_dead() -> bool:
	return (not enemy.alive) and (not king.alive)


func _all_enemies_down() -> bool:
	var enemies = _living_enemies()
	if enemies.size() == 0:
		return false
	for e in enemies:
		if not e.is_knocked_down:
			return false
	return true


func _end_battle(victory: bool) -> void:
	phase = Phase.VICTORY if victory else Phase.DEFEAT
	holdup_ui.visible = false
	prompt_label.text = "VICTORY!" if victory else "DEFEAT..."
	commands_label.text = "Press R to Restart"
	target_label.text = ""
	feedback_label.text = ""


func _show_feedback(t: String) -> void:
	feedback_label.text = t


func _hit_stop(seconds: float) -> void:
	# tiny freeze frame
	var old = Engine.time_scale
	Engine.time_scale = 0.0
	await get_tree().create_timer(seconds, true, false, true).timeout
	Engine.time_scale = old
