class_name GameMatch
extends RefCounted
## Один раунд: карта, игроки, мобы, бомбы. Вся игровая логика живёт здесь.
## Ничего не знает о сценах, графике, сети и комнатах.

signal event(msg: Dictionary) ## событие, которое должны узнать все в комнате

const SOFT_CHANCE := 0.45
const ITEM_CHANCE := 0.3
const CELLS_PER_MOB := 60
const MAX_MOBS := 300
const MOB_SPEED := 1.5
const MOB_HIT_DIST := 0.6
const FUSE := 2.5
const FLAME_TIME := 0.45
const PROTECT_TIME := 3.0
const MAX_BOMBS := 8
const MAX_RANGE := 8
const MAX_SPEED := 7.0


class Player:
	var id: int
	var pos: Vector2
	var dir := Vector2i.ZERO
	var alive := true
	var protect := PROTECT_TIME
	var bombs := 1
	var blast := 2
	var speed := 4.0
	var active_bombs := 0
	var kills := 0


class Mob:
	var id: int
	var pos: Vector2
	var dir := Vector2i.ZERO
	var target: Vector2i


class Bomb:
	var owner: int
	var blast: int
	var fuse := FUSE


var w: int
var h: int
var grid: PackedByteArray
var players: Dictionary[int, Player] = {}
var mobs: Dictionary[int, Mob] = {}
var bombs: Dictionary[Vector2i, Bomb] = {}
var items: Dictionary[Vector2i, int] = {}
var flames: Dictionary[Vector2i, Array] = {} ## клетка -> [осталось секунд, владелец]
var rng := RandomNumberGenerator.new()
var _tick := 0


func _init(width: int, height: int, player_ids: Array, rng_seed := -1) -> void:
	w = Proto.fix_size(width)
	h = Proto.fix_size(height)
	if rng_seed >= 0:
		rng.seed = rng_seed
	else:
		rng.randomize()
	_generate()
	for id: int in player_ids:
		_spawn_player(id)


# --- Команды игроков ---

func set_input(id: int, dir: Vector2i) -> void:
	if is_alive(id) and (dir == Vector2i.ZERO or dir in Proto.DIRS):
		players[id].dir = dir


func place_bomb(id: int) -> void:
	if not is_alive(id):
		return
	var p := players[id]
	var c := cell_of(p.pos)
	if p.active_bombs >= p.bombs or bombs.has(c) or tile(c) != Proto.EMPTY:
		return
	var b := Bomb.new()
	b.owner = id
	b.blast = p.blast
	bombs[c] = b
	p.active_bombs += 1
	event.emit({"t": "bomb", "cell": index(c), "owner": id, "fuse": b.fuse})


## Игрок отключился. Его бомбы остаются на карте.
func remove_player(id: int) -> void:
	players.erase(id)


func is_alive(id: int) -> bool:
	return players.has(id) and players[id].alive


func alive_ids() -> Array[int]:
	return players.keys().filter(is_alive)


# --- Что видят клиенты ---

## Полный снимок для тех, кто только что вошёл в матч.
func snapshot() -> Dictionary:
	var protect := {}
	for id in alive_ids():
		protect[id] = players[id].protect
	var bomb_ages := {}
	for c in bombs:
		bomb_ages[index(c)] = FUSE - bombs[c].fuse
	var item_kinds := {}
	for c in items:
		item_kinds[index(c)] = items[c]
	return {"t": "match", "w": w, "h": h, "grid": grid,
		"protect": protect, "bombs": bomb_ages, "items": item_kinds}


## Позиции рядом с точкой: слать каждому всю карту слишком дорого.
func state_near(center: Vector2) -> Dictionary:
	return {"t": "state", "tick": _tick, "mobs_left": mobs.size(),
		"players": _pack(players.values().filter(func(p: Player) -> bool: return p.alive), center),
		"mobs": _pack(mobs.values(), center)}


# --- Шаг симуляции ---

func tick(dt: float) -> void:
	_tick += 1
	for p: Player in players.values():
		if p.alive:
			p.protect = maxf(p.protect - dt, 0.0)
			if p.dir != Vector2i.ZERO:
				p.pos = _step(p.pos, p.dir, p.speed * dt)
			_try_pickup(p)
	for m: Mob in mobs.values():
		_move_mob(m, MOB_SPEED * dt)
	_update_flames(dt)
	_update_bombs(dt)
	_check_deaths()


# --- Карта ---

func tile(c: Vector2i) -> int:
	if c.x < 0 or c.y < 0 or c.x >= w or c.y >= h:
		return Proto.HARD
	return grid[c.y * w + c.x]


func index(c: Vector2i) -> int:
	return c.y * w + c.x


static func cell_of(pos: Vector2) -> Vector2i:
	return Vector2i(roundi(pos.x), roundi(pos.y))


func _generate() -> void:
	grid.resize(w * h)
	var free: Array[Vector2i] = []
	for y in h:
		for x in w:
			var v := Proto.EMPTY
			if x == 0 or y == 0 or x == w - 1 or y == h - 1 or (x % 2 == 0 and y % 2 == 0):
				v = Proto.HARD
			elif rng.randf() < SOFT_CHANCE:
				v = Proto.SOFT
			else:
				free.append(Vector2i(x, y))
			grid[y * w + x] = v
	var count := mini(clampi(w * h / CELLS_PER_MOB, 2, MAX_MOBS), free.size())
	for i in count:
		var k := rng.randi_range(i, free.size() - 1)
		var c := free[k]
		free[k] = free[i]
		var m := Mob.new()
		m.id = i + 1
		m.pos = c
		m.target = c
		mobs[m.id] = m


func _spawn_player(id: int) -> void:
	var spawn := _find_spawn()
	# Расчищаем место, чтобы можно было поставить первую бомбу и уйти.
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var c := spawn + Vector2i(dx, dy)
			if absi(dx) + absi(dy) <= 2 and tile(c) == Proto.SOFT:
				grid[index(c)] = Proto.EMPTY
	var p := Player.new()
	p.id = id
	p.pos = spawn
	players[id] = p


## Случайный перекрёсток подальше от мобов, игроков и бомб.
func _find_spawn() -> Vector2i:
	var best := Vector2i.ONE
	var best_dist := -1.0
	for attempt in 40:
		var c := Vector2i(rng.randi_range(0, (w - 3) / 2), rng.randi_range(0, (h - 3) / 2)) * 2 + Vector2i.ONE
		var dist := INF
		for m: Mob in mobs.values():
			dist = minf(dist, m.pos.distance_to(c))
		for p: Player in players.values():
			if p.alive:
				dist = minf(dist, p.pos.distance_to(c))
		for b in bombs:
			dist = minf(dist, Vector2(b).distance_to(c))
		if dist >= 6.0:
			return c
		if dist > best_dist:
			best_dist = dist
			best = c
	return best


# --- Движение ---

## own - клетка, где объект уже стоит: со своей бомбы можно сойти.
func _walkable(c: Vector2i, own: Vector2i) -> bool:
	return tile(c) == Proto.EMPTY and (c == own or not bombs.has(c))


## Плавный шаг. Если игрок не дошёл до поворота, сначала доводим его до прохода.
func _step(pos: Vector2, dir: Vector2i, dist: float) -> Vector2:
	var a := 0 if dir.x != 0 else 1
	var b := 1 - a
	var own := cell_of(pos)
	if pos[b] != roundf(pos[b]):
		var near := roundi(pos[b])
		var far := near + (1 if pos[b] > near else -1)
		var lane := -1
		for l: int in [near, far]:
			var via := own
			via[b] = l
			if _walkable(via, own) and _walkable(via + dir, own):
				lane = l
				break
		if lane < 0:
			return pos
		var side := minf(absf(lane - pos[b]), dist)
		pos[b] = move_toward(pos[b], lane, side)
		dist -= side
	while dist > 0.00001:
		var next := floorf(pos[a]) + 1.0 if dir[a] > 0 else ceilf(pos[a]) - 1.0
		var c := cell_of(pos)
		own = c
		c[a] = int(next)
		if not _walkable(c, own):
			break
		var part := minf(absf(next - pos[a]), dist)
		pos[a] = move_toward(pos[a], next, part)
		dist -= part
	return pos


func _move_mob(m: Mob, dist: float) -> void:
	var own := cell_of(m.pos)
	if not _walkable(m.target, own):
		m.target = own # путь перекрыли бомбой
	m.pos = m.pos.move_toward(m.target, dist)
	if m.pos != Vector2(m.target):
		return
	var options: Array[Vector2i] = []
	for d in Proto.DIRS:
		if _walkable(m.target + d, m.target):
			options.append(d)
	if options.is_empty():
		return
	if options.size() > 1:
		options.erase(-m.dir) # назад только из тупика
	if not (m.dir in options and rng.randf() < 0.6):
		m.dir = options[rng.randi_range(0, options.size() - 1)]
	m.target += m.dir


# --- Бомбы и бонусы ---

func _update_flames(dt: float) -> void:
	for c: Vector2i in flames.keys():
		flames[c][0] -= dt
		if flames[c][0] <= 0.0:
			flames.erase(c)


func _update_bombs(dt: float) -> void:
	var queue: Array[Vector2i] = []
	for c in bombs:
		bombs[c].fuse -= dt
		if bombs[c].fuse <= 0.0 or flames.has(c):
			queue.append(c)
	if queue.is_empty():
		return

	# Стены и бонусы меняем после всей цепочки: в этом тике они ещё держат огонь.
	var exploded := {}
	var fire := {}
	var walls := {}
	var burned := {}
	while not queue.is_empty():
		var c: Vector2i = queue.pop_back()
		if exploded.has(c):
			continue
		exploded[c] = true
		var bomb := bombs[c]
		fire[c] = bomb.owner
		for d in Proto.DIRS:
			for i in range(1, bomb.blast + 1):
				var n := c + d * i
				var v := tile(n)
				if v == Proto.HARD:
					break
				if v == Proto.SOFT:
					walls[n] = true
					break
				fire[n] = bomb.owner
				if items.has(n):
					burned[n] = true
				if bombs.has(n):
					queue.append(n)

	for c: Vector2i in exploded:
		var owner: Player = players.get(bombs[c].owner)
		if owner != null:
			owner.active_bombs -= 1
		bombs.erase(c)
	for c: Vector2i in fire:
		flames[c] = [FLAME_TIME, fire[c]]
	for c: Vector2i in burned:
		items.erase(c)
	var dropped := {}
	for c: Vector2i in walls:
		grid[index(c)] = Proto.EMPTY
		if rng.randf() < ITEM_CHANCE:
			items[c] = rng.randi_range(0, 2)
			dropped[index(c)] = items[c]
	event.emit({"t": "explode", "bombs": _indices(exploded), "flames": _indices(fire),
		"walls": _indices(walls), "burned": _indices(burned), "items": dropped, "time": FLAME_TIME})


func _try_pickup(p: Player) -> void:
	var c := cell_of(p.pos)
	if not items.has(c):
		return
	var kind := items[c]
	items.erase(c)
	match kind:
		Proto.ITEM_BOMB: p.bombs = mini(p.bombs + 1, MAX_BOMBS)
		Proto.ITEM_RANGE: p.blast = mini(p.blast + 1, MAX_RANGE)
		Proto.ITEM_SPEED: p.speed = minf(p.speed + 0.5, MAX_SPEED)
	event.emit({"t": "pickup", "id": p.id, "cell": index(c), "kind": kind,
		"bombs": p.bombs, "range": p.blast, "speed": p.speed})


func _check_deaths() -> void:
	for m: Mob in mobs.values():
		var c := cell_of(m.pos)
		if flames.has(c):
			mobs.erase(m.id)
			_add_kill(flames[c][1])
			event.emit({"t": "died", "kind": "mob", "id": m.id, "by": flames[c][1]})
	for p: Player in players.values():
		if not p.alive or p.protect > 0.0:
			continue
		var by := -1
		var c := cell_of(p.pos)
		if flames.has(c):
			by = flames[c][1]
		else:
			for m: Mob in mobs.values():
				if m.pos.distance_to(p.pos) < MOB_HIT_DIST:
					by = 0
					break
		if by >= 0:
			p.alive = false
			p.dir = Vector2i.ZERO
			if by != p.id:
				_add_kill(by)
			event.emit({"t": "died", "kind": "player", "id": p.id, "by": by})


func _add_kill(id: int) -> void:
	if players.has(id):
		players[id].kills += 1


# --- Упаковка ---

func _pack(list: Array, center: Vector2) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for e: Variant in list:
		var d: Vector2 = (e.pos - center).abs()
		if maxf(d.x, d.y) <= Proto.VIEW_RADIUS:
			out.append_array([e.id, e.pos.x, e.pos.y])
	return out


func _indices(cells: Dictionary) -> PackedInt32Array:
	var out := PackedInt32Array()
	for c: Vector2i in cells:
		out.append(index(c))
	return out
