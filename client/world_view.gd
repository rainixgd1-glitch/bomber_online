class_name WorldView
extends Node2D
## Копия мира на клиенте: применяет события сервера и рисует видимую часть карты.

const TILE := 64.0
const TILE_SIZE := Vector2(TILE, TILE)

var my_id := 0
var names: Dictionary[int, String] = {}
var w := 0
var h := 0
var grid: PackedByteArray
var bombs: Dictionary[int, float] = {}   ## клетка -> сколько секунд стоит
var items: Dictionary[int, int] = {}     ## клетка -> вид бонуса
var flames: Dictionary[int, float] = {}  ## клетка -> сколько секунд ещё горит
var protect: Dictionary[int, float] = {} ## игрок -> сколько ещё неуязвим
var shields: Dictionary[int, float] = {} ## игрок -> сколько ещё работает щит
var players: Dictionary[int, Vector2] = {}
var mobs: Dictionary[int, Vector2] = {}
var mob_kinds: Dictionary[int, int] = {}
var spectating := false
var camera := Vector2.ZERO               ## центр экрана в пикселях мира

var _buffer := SnapshotBuffer.new()
var _time := 0.0


func setup(snapshot: Dictionary, id: int) -> void:
	my_id = id
	w = snapshot.w
	h = snapshot.h
	grid = snapshot.grid
	bombs.assign(snapshot.bombs)
	items.assign(snapshot.items)
	protect.assign(snapshot.protect)
	mob_kinds.assign(snapshot.mob_kinds)
	spectating = not protect.has(my_id)
	camera = Vector2(w, h) * TILE / 2.0


func apply(msg: Dictionary) -> void:
	match msg.t:
		"state":
			_buffer.push(msg)
		"bomb":
			bombs[msg.cell] = 0.0
		"block":
			grid[msg.cell] = Proto.SOFT
		"explode":
			_apply_explosion(msg)
		"pickup", "effect":
			items.erase(msg.cell)
		"shield":
			shields[msg.id] = msg.time
		"eaten":
			bombs.erase(msg.cell)
		"mob":
			mob_kinds[msg.id] = msg.kind
		"died":
			if msg.kind == "player" and msg.id == my_id:
				spectating = true


## Сдвиг камеры наблюдателя в пикселях.
func pan(offset: Vector2) -> void:
	if spectating:
		camera = _clamp_camera(camera + offset)


func _apply_explosion(msg: Dictionary) -> void:
	for c: int in msg.bombs:
		bombs.erase(c)
	for c: int in msg.walls:
		grid[c] = Proto.EMPTY
	for c: int in msg.burned:
		items.erase(c)
	items.merge(msg.items)
	for c: int in msg.flames:
		flames[c] = msg.time


func _process(delta: float) -> void:
	_time += delta
	for c in bombs:
		bombs[c] += delta
	_count_down(flames, delta)
	_count_down(protect, delta)
	_count_down(shields, delta)
	_buffer.advance(delta)
	players = _buffer.players()
	mobs = _buffer.mobs()
	if not spectating and players.has(my_id):
		camera = _to_px(players[my_id])
	camera = _clamp_camera(camera)
	position = (get_viewport_rect().size / 2.0 - camera).round()
	queue_redraw()


func _count_down(timers: Dictionary, delta: float) -> void:
	for key: int in timers.keys():
		timers[key] -= delta
		if timers[key] <= 0.0:
			timers.erase(key)


func _to_px(cell_pos: Vector2) -> Vector2:
	return (cell_pos + Vector2(0.5, 0.5)) * TILE


## У стен камера останавливается; если карта меньше экрана - стоит по центру.
func _clamp_camera(c: Vector2) -> Vector2:
	var half := get_viewport_rect().size / 2.0
	var world := Vector2(w, h) * TILE
	for i in 2:
		if world[i] <= half[i] * 2.0:
			c[i] = world[i] / 2.0
		else:
			c[i] = clampf(c[i], half[i], world[i] - half[i])
	return c


# --- Рисование ---

func _draw() -> void:
	var view := Rect2(-position, get_viewport_rect().size)
	var from := Vector2i((view.position / TILE).floor()).max(Vector2i.ZERO)
	var to := Vector2i((view.end / TILE).ceil()).min(Vector2i(w, h))
	draw_rect(Rect2(Vector2(from) * TILE, Vector2(to - from) * TILE), Color("3e7d46"))
	for y in range(from.y, to.y):
		for x in range(from.x, to.x):
			_draw_cell(y * w + x, Vector2(x, y) * TILE)
	for id in mobs:
		_draw_mob(_to_px(mobs[id]), mob_kinds.get(id, Proto.MOB_BASIC))
	for id in players:
		_draw_player(_to_px(players[id]), id)


func _draw_cell(cell: int, corner: Vector2) -> void:
	var center := corner + TILE_SIZE / 2.0
	match grid[cell]:
		Proto.HARD: _draw_hard_wall(corner)
		Proto.SOFT: _draw_soft_wall(corner)
	if items.has(cell):
		_draw_item(center, items[cell])
	if bombs.has(cell):
		_draw_bomb(center, bombs[cell])
	if flames.has(cell):
		draw_rect(Rect2(corner, TILE_SIZE), Color("ff7a1a", 0.9))
		draw_rect(Rect2(corner, TILE_SIZE).grow(-12), Color("ffe45c"))


func _draw_hard_wall(corner: Vector2) -> void:
	draw_rect(Rect2(corner, TILE_SIZE), Color("59616b"))
	draw_rect(Rect2(corner + Vector2(4, 4), TILE_SIZE - Vector2(8, 12)), Color("87919d"))


func _draw_soft_wall(corner: Vector2) -> void:
	var seam := Color("6f3c20")
	draw_rect(Rect2(corner, TILE_SIZE).grow(-1), Color("a9623a"))
	for brick_row in 4:
		var top := corner + Vector2(0, brick_row * 16)
		var x := 32.0 if brick_row % 2 == 0 else 16.0
		draw_line(top + Vector2(x, 0), top + Vector2(x, 16), seam, 3.0)
		if brick_row > 0:
			draw_line(top + Vector2(1, 0), top + Vector2(TILE - 1, 0), seam, 3.0)


func _draw_item(center: Vector2, kind: int) -> void:
	draw_rect(Rect2(center - Vector2(22, 22), Vector2(44, 44)), Color("fff3c4"))
	match kind:
		Proto.ITEM_BOMB:
			draw_circle(center, 13, Color("263238"))
		Proto.ITEM_RANGE:
			draw_circle(center, 14, Color("f4511e"))
			draw_circle(center, 7, Color("ffeb3b"))
		Proto.ITEM_SPEED:
			draw_colored_polygon(PackedVector2Array([center + Vector2(-11, -13),
				center + Vector2(14, 0), center + Vector2(-11, 13)]), Color("1e88e5"))
		Proto.ITEM_BLOCK:
			draw_rect(Rect2(center - Vector2(13, 13), Vector2(26, 26)), Color("a9623a"))
			draw_line(center - Vector2(13, 0), center + Vector2(13, 0), Color("6f3c20"), 3.0)
		Proto.ITEM_SHIELD:
			draw_shield_icon(self, center, 15)
		Proto.ITEM_MYSTERY:
			draw_string(ThemeDB.fallback_font, center + Vector2(-20, 13), "?",
				HORIZONTAL_ALIGNMENT_CENTER, 40, 38, Color("6a1b9a"))


func _draw_bomb(center: Vector2, age: float) -> void:
	var fuse_end := center + Vector2(17, -27)
	draw_line(center, fuse_end, Color("d7ccc8"), 4.0)
	draw_circle(center, 23.0 + 3.0 * sin(age * (6.0 + age * 4.0)), Color("1b1f23"))
	draw_circle(center + Vector2(-8, -8), 5, Color("78828c"))
	draw_circle(fuse_end, 5, Color("ff7043"))


func _draw_mob(center: Vector2, kind: int) -> void:
	match kind:
		Proto.MOB_BASIC:
			draw_circle(center, 24, Color("d32f2f"))
			_draw_mob_face(center, Color.WHITE)
		Proto.MOB_FAST: # маленький, с хвостами скорости
			for y: float in [-10.0, 0.0, 10.0]:
				draw_line(center + Vector2(-30, y), center + Vector2(-14, y), Color("ffe082"), 3.0)
			draw_circle(center, 19, Color("fb8c00"))
			_draw_mob_face(center, Color.WHITE)
		Proto.MOB_HUNTER: # рога и жёлтые глаза
			for side: float in [-1.0, 1.0]:
				draw_colored_polygon(PackedVector2Array([center + Vector2(8 * side, -20),
					center + Vector2(22 * side, -10), center + Vector2(22 * side, -32)]), Color("4a148c"))
			draw_circle(center, 24, Color("7b1fa2"))
			_draw_mob_face(center, Color("ffeb3b"))
		Proto.MOB_GHOST: # полупрозрачный, виден поверх стен
			var body := Color("e1f5fe", 0.75)
			draw_circle(center + Vector2(0, -4), 22, body)
			draw_rect(Rect2(center + Vector2(-22, -4), Vector2(44, 26)), body)
			_draw_mob_face(center, Color("90caf9"))
		Proto.MOB_BOMBER: # чёрный с горящим фитилём
			draw_line(center + Vector2(0, -20), center + Vector2(8, -32), Color("d7ccc8"), 4.0)
			draw_circle(center + Vector2(8, -32), 4.0 + 2.0 * sin(_time * 12.0), Color("ff7043"))
			draw_circle(center, 24, Color("37474f"))
			_draw_mob_face(center, Color("ff8a65"))
		Proto.MOB_SLIME:
			_draw_slime(center, 1.0)
		Proto.MOB_SLIME_SMALL:
			_draw_slime(center, 0.6)
		Proto.MOB_EATER: # большая зубастая пасть
			draw_circle(center, 25, Color("00897b"))
			draw_rect(Rect2(center + Vector2(-16, 4), Vector2(32, 12)), Color.BLACK)
			for x: float in [-16.0, -5.0, 6.0]:
				draw_colored_polygon(PackedVector2Array([center + Vector2(x, 4),
					center + Vector2(x + 10, 4), center + Vector2(x + 5, 12)]), Color.WHITE)
			_draw_eyes(center + Vector2(0, -4), Color.WHITE)


func _draw_slime(center: Vector2, size: float) -> void:
	var squash := 1.0 + 0.08 * sin(_time * 6.0)
	draw_set_transform(center, 0.0, Vector2(squash, 2.0 - squash) * size)
	draw_circle(Vector2(0, -2), 22, Color("9ccc65"))
	draw_rect(Rect2(-24, 4, 48, 18), Color("9ccc65"))
	_draw_mob_face(Vector2.ZERO, Color.WHITE)
	draw_set_transform(Vector2.ZERO)


func _draw_mob_face(center: Vector2, eyes: Color) -> void:
	_draw_eyes(center, eyes)
	draw_line(center + Vector2(-9, 11), center + Vector2(9, 11), Color.BLACK, 3.0)


func _draw_eyes(center: Vector2, eyes: Color) -> void:
	for side: float in [-1.0, 1.0]:
		draw_circle(center + Vector2(9 * side, -5), 7, eyes)
		draw_circle(center + Vector2(9 * side, -4), 3, Color.BLACK)


func _draw_player(center: Vector2, id: int) -> void:
	var font := ThemeDB.fallback_font
	var at := center + Vector2(-100, -34)
	var title: String = names.get(id, "")
	draw_string_outline(font, at, title, HORIZONTAL_ALIGNMENT_CENTER, 200, 18, 6, Color.BLACK)
	draw_string(font, at, title, HORIZONTAL_ALIGNMENT_CENTER, 200, 18)
	if shields.has(id):
		draw_circle(center, 33, Color("4dd0e1", 0.35))
		draw_arc(center, 33, 0, TAU, 32, Color("b2ebf2"), 3.0)
	elif protect.has(id) and fmod(_time, 0.24) < 0.1:
		return # мигает, пока неуязвим
	draw_circle(center, 25, Color.WHITE if id == my_id else Color.BLACK)
	draw_circle(center, 21, player_color(id))
	for side: float in [-1.0, 1.0]:
		draw_circle(center + Vector2(7 * side, -3), 4, Color("1b1f23"))


## Значок щита, общий для бонуса на карте и кнопки.
static func draw_shield_icon(canvas: CanvasItem, center: Vector2, r: float) -> void:
	canvas.draw_colored_polygon(PackedVector2Array([center + Vector2(-r, -r), center + Vector2(r, -r),
		center + Vector2(r, r * 0.2), center + Vector2(0, r * 1.1), center + Vector2(-r, r * 0.2)]), Color("00acc1"))


## Золотое сечение разносит соседние id по цветовому кругу.
static func player_color(id: int) -> Color:
	return Color.from_hsv(fmod(id * 0.618034, 1.0), 0.6, 0.95)
