class_name GameControls
extends Control
## Слева плавающий джойстик, справа бомба, блок и щит. На ПК: стрелки/WASD, пробел, E, Q.
## В режиме наблюдателя любое касание двигает камеру.

signal dir_changed(dir: Vector2i)
signal bomb_pressed
signal block_pressed
signal shield_pressed
signal panned(offset: Vector2)

const TOP_BAR := 90.0 ## здесь кнопки интерфейса
const DEAD_ZONE := 18.0
const RADIUS := 90.0
const PAN_SPEED := 900.0
const BOMB_RADIUS := 80.0
const SMALL_RADIUS := 62.0 ## кнопки блока и щита

var spectating := false:
	set(v):
		spectating = v
		_stick_finger = -1
		queue_redraw()

var blocks := 0: ## кнопка блока видна, только когда есть что ставить
	set(v):
		blocks = v
		queue_redraw()
var has_shield := false:
	set(v):
		has_shield = v
		queue_redraw()
var bomb_locked := false: ## дебаф: кнопка бомбы серая
	set(v):
		bomb_locked = v
		queue_redraw()

var _stick_finger := -1
var _origin := Vector2.ZERO
var _knob := Vector2.ZERO
var _pan_finger := -1
var _dir := Vector2i.ZERO


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_touch_down(event)
		else:
			if event.index == _stick_finger:
				_stick_finger = -1
			if event.index == _pan_finger:
				_pan_finger = -1
		queue_redraw()
	elif event is InputEventScreenDrag:
		if event.index == _stick_finger:
			_knob = (event.position - _origin).limit_length(RADIUS)
			queue_redraw()
		elif event.index == _pan_finger and spectating:
			panned.emit(-event.relative)
	elif event is InputEventKey and event.pressed and not event.echo and not spectating:
		if event.keycode == KEY_SPACE:
			bomb_pressed.emit()
		elif event.keycode == KEY_E:
			block_pressed.emit()
		elif event.keycode == KEY_Q:
			shield_pressed.emit()


func _touch_down(event: InputEventScreenTouch) -> void:
	if event.position.y < TOP_BAR:
		return
	if spectating:
		if _pan_finger < 0:
			_pan_finger = event.index
	elif event.position.x < size.x / 2.0:
		if _stick_finger < 0:
			_stick_finger = event.index
			_origin = event.position
			_knob = Vector2.ZERO
	elif blocks > 0 and event.position.distance_to(_block_center()) <= SMALL_RADIUS:
		block_pressed.emit()
	elif has_shield and event.position.distance_to(_shield_center()) <= SMALL_RADIUS:
		shield_pressed.emit()
	else:
		bomb_pressed.emit()


## Блок слева от бомбы, щит над ней, друг на друга не заходят.
func _bomb_center() -> Vector2:
	return Vector2(size.x - 170, size.y - 170)


func _block_center() -> Vector2:
	return _bomb_center() + Vector2(-170, 40)


func _shield_center() -> Vector2:
	return _bomb_center() + Vector2(40, -170)


func _process(delta: float) -> void:
	var dir := _read_dir()
	if spectating:
		if dir != Vector2i.ZERO:
			panned.emit(Vector2(dir) * PAN_SPEED * delta)
		return
	if dir != _dir:
		_dir = dir
		dir_changed.emit(dir)


func _read_dir() -> Vector2i:
	if _stick_finger >= 0:
		if _knob.length() < DEAD_ZONE:
			return Vector2i.ZERO
		if absf(_knob.x) > absf(_knob.y):
			return Vector2i(int(signf(_knob.x)), 0)
		return Vector2i(0, int(signf(_knob.y)))
	if _key(KEY_LEFT, KEY_A): return Vector2i.LEFT
	if _key(KEY_RIGHT, KEY_D): return Vector2i.RIGHT
	if _key(KEY_UP, KEY_W): return Vector2i.UP
	if _key(KEY_DOWN, KEY_S): return Vector2i.DOWN
	return Vector2i.ZERO


func _key(a: Key, b: Key) -> bool:
	return Input.is_key_pressed(a) or Input.is_key_pressed(b)


func _draw() -> void:
	if spectating:
		return
	var active := _stick_finger >= 0
	var base := _origin if active else Vector2(180, size.y - 170)
	draw_circle(base, RADIUS, Color(1, 1, 1, 0.15))
	draw_circle(base + (_knob if active else Vector2.ZERO), 40, Color(1, 1, 1, 0.4))
	_draw_bomb_button()
	if blocks > 0:
		_draw_block_button()
	if has_shield:
		draw_circle(_shield_center(), SMALL_RADIUS, Color(1, 1, 1, 0.2))
		WorldView.draw_shield_icon(self, _shield_center(), 30)


func _draw_bomb_button() -> void:
	var center := _bomb_center()
	draw_circle(center, BOMB_RADIUS, Color(1, 1, 1, 0.2))
	draw_circle(center, 42, Color(0.1, 0.12, 0.14, 0.25 if bomb_locked else 0.8))
	draw_line(center + Vector2(26, -32), center + Vector2(42, -54), Color("ff7043"), 8.0)
	if bomb_locked:
		draw_line(center + Vector2(-50, -50), center + Vector2(50, 50), Color("e53935"), 10.0)


func _draw_block_button() -> void:
	var center := _block_center()
	draw_circle(center, SMALL_RADIUS, Color(1, 1, 1, 0.2))
	draw_rect(Rect2(center - Vector2(28, 28), Vector2(56, 56)), Color("a9623a"))
	draw_string_outline(ThemeDB.fallback_font, center + Vector2(-28, 12), str(blocks),
		HORIZONTAL_ALIGNMENT_CENTER, 56, 34, 8, Color.BLACK)
	draw_string(ThemeDB.fallback_font, center + Vector2(-28, 12), str(blocks),
		HORIZONTAL_ALIGNMENT_CENTER, 56, 34)
