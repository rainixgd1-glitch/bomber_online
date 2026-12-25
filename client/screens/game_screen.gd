class_name GameScreen
extends Control
## Экран раунда: мир, управление и надписи поверх.

signal send(msg: Dictionary)
signal exit_pressed

const FOUND_TIME := 2.5
const VIEW_INTERVAL := 0.2 ## как часто наблюдатель сообщает, куда смотрит

var world := WorldView.new()
var controls := GameControls.new()
var _stats := UI.label("")
var _notice := UI.label("", 34)
var _effects_label := UI.label("", 28)
var _effects: Dictionary[int, float] = {} ## мои дебафы -> осталось секунд
var _found := ""        ## что оказалось в неизвестном предмете
var _found_time := 0.0
var _my := {"bombs": 1, "range": 2, "speed": 4.0, "kills": 0}
var _mobs_left := 0
var _view_timer := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	add_child(world)
	add_child(controls)
	add_child(_stats)
	_stats.position = Vector2(60, 16)
	add_child(_effects_label)
	_effects_label.set_anchors_and_offsets_preset(PRESET_TOP_WIDE)
	_effects_label.offset_top = 180
	_effects_label.add_theme_color_override("font_color", Color("ffcc80"))
	add_child(_notice)
	_notice.set_anchors_and_offsets_preset(PRESET_TOP_WIDE)
	_notice.offset_top = 90
	var exit := UI.button("Выйти", exit_pressed.emit, 130)
	add_child(exit)
	exit.set_anchors_and_offsets_preset(PRESET_TOP_RIGHT)
	exit.position -= Vector2(60, -10)

	controls.dir_changed.connect(func(dir: Vector2i) -> void: send.emit({"t": "input", "dir": dir}))
	controls.bomb_pressed.connect(func() -> void: send.emit({"t": "bomb"}))
	controls.block_pressed.connect(func() -> void: send.emit({"t": "block"}))
	controls.shield_pressed.connect(func() -> void: send.emit({"t": "shield"}))
	controls.panned.connect(world.pan)


func start(snapshot: Dictionary, room: Dictionary) -> void:
	world.setup(snapshot, room.you)
	set_members(room)
	if world.spectating:
		_spectate("Раунд уже идёт, вы сыграете в следующем")


func set_members(room: Dictionary) -> void:
	world.names.clear()
	for m: Dictionary in room.members:
		world.names[m.id] = m.name


func apply(msg: Dictionary) -> void:
	world.apply(msg)
	match msg.t:
		"state":
			_mobs_left = msg.mobs_left
		"pickup":
			if msg.id == world.my_id:
				_my.merge({"bombs": msg.bombs, "range": msg.range, "speed": msg.speed}, true)
				controls.blocks = msg.blocks
				controls.has_shield = msg.shield
				if msg.mystery:
					_found = "В предмете: " + UI.item_name(msg.kind)
					_found_time = FOUND_TIME
		"effect":
			if msg.id == world.my_id:
				_effects[msg.kind] = msg.time
		"shield":
			if msg.id == world.my_id:
				controls.has_shield = false
		"block":
			if msg.id == world.my_id:
				controls.blocks = msg.blocks
		"died":
			_on_died(msg)
		"match_end":
			_on_match_end(msg.winner)
	_stats.text = "Бомбы: %d   Огонь: %d   Скорость: %.1f   Убито: %d   Мобов: %d" % [
		_my.bombs, _my.range, _my.speed, _my.kills, _mobs_left]


func _on_died(msg: Dictionary) -> void:
	if msg.kind == "player" and msg.id == world.my_id:
		if msg.by == world.my_id:
			_spectate("Вы подорвались на своей бомбе")
		elif msg.by == 0:
			_spectate("Вас поймал моб")
		else:
			_spectate("Вас взорвал %s" % world.names.get(msg.by, "другой игрок"))
	elif msg.by == world.my_id:
		_my.kills += 1


func _on_match_end(winner: int) -> void:
	var result := "Раунд окончен"
	if winner == world.my_id:
		result = "Вы победили!"
	elif winner != 0:
		result = "Победитель: %s" % world.names.get(winner, "?")
	if world.spectating: # причину смерти оставляем на экране
		result = _notice.text.get_slice("\n", 0) + "\n" + result
	_notice.text = result


func _spectate(reason: String) -> void:
	controls.spectating = true
	_effects.clear()
	_found_time = 0.0
	_notice.text = reason + "\nВы наблюдатель: двигайте камеру пальцем"


func _process(delta: float) -> void:
	_update_effects(delta)
	_view_timer += delta
	if world.spectating and _view_timer >= VIEW_INTERVAL:
		_view_timer = 0.0
		send.emit({"t": "view", "pos": world.camera / WorldView.TILE})


func _update_effects(delta: float) -> void:
	_found_time -= delta
	var lines: Array[String] = []
	if _found_time > 0.0:
		lines.append(_found)
	for fx: int in _effects.keys():
		_effects[fx] -= delta
		if _effects[fx] <= 0.0:
			_effects.erase(fx)
		else:
			lines.append("%s: %d" % [UI.effect_name(fx), ceili(_effects[fx])])
	_effects_label.text = "\n".join(lines)
	var locked := _effects.has(Proto.FX_NO_BOMB)
	if controls.bomb_locked != locked:
		controls.bomb_locked = locked
