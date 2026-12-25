class_name GameMatch
extends RefCounted
## Один раунд: карта, игроки, мобы, бомбы. Вся игровая логика живёт здесь.
## Ничего не знает о сценах, графике, сети и комнатах.

signal event(msg: Dictionary) ## событие, которое должны узнать все в комнате

const SOFT_CHANCE := 0.45
const ITEM_CHANCE := 0.3
const CHUNK := 6               ## сторона участка карты, в котором решаем, быть ли мобу
const MAX_MOBS := 1000         ## защита сервера: лишних убираем случайно, поровну из всех видов
const PLAYER_SPAWN_DIST := 8.0 ## желаемое расстояние между игроками в начале
const MOB_SAFE_DIST := 4.0     ## ближе к игроку мобы в начале не появляются
const MOB_SPEEDS: Dictionary[int, float] = {
	Proto.MOB_BASIC: 1.5,
	Proto.MOB_FAST: 3.0,
	Proto.MOB_HUNTER: 1.5,
	Proto.MOB_GHOST: 0.6,
	Proto.MOB_BOMBER: 1.5,
	Proto.MOB_SLIME: 1.2,
	Proto.MOB_EATER: 1.5,
	Proto.MOB_SLIME_SMALL: 2.0,
}
const HUNT_STEPS := 8          ## длина пути, на которой охотник чует игрока
const EATER_STEPS := 5         ## то же для пожирателя и бомб
const BOMBER_BLAST := 2
const MOB_HIT_DIST := 0.6
const FUSE := 2.5
const FLAME_TIME := 0.45
const PROTECT_TIME := 3.0
const MAX_BOMBS := 8
const MAX_RANGE := 8
const MAX_SPEED := 7.0
const MAX_BLOCKS := 9
const SHIELD_TIME := 3.0
const SLOW_FACTOR := 0.5
const DEBUFF_CHANCE := 0.5 ## шанс, что в неизвестном предмете дебаф
const DEBUFF_TIMES: Dictionary[int, float] = {
	Proto.FX_AUTO_BOMB: 3.0,
	Proto.FX_SLOW: 6.0,
	Proto.FX_NO_BOMB: 10.0,
}
const ITEM_WEIGHTS: Array[float] = [1.0, 1.0, 1.0, 1.0, 0.6, 1.4] ## порядок как в Proto
const BUCKET := 8.0 ## сторона ячейки, по которым разложены мобы для быстрого поиска


class Player:
	var id: int
	var pos: Vector2
	var dir := Vector2i.ZERO
	var facing := Vector2i.DOWN ## последнее направление, туда ставится блок
	var alive := true
	var protect := PROTECT_TIME
	var bombs := 1
	var blast := 2
	var speed := 4.0
	var blocks := 0
	var has_shield := false
	var effects: Dictionary[int, float] = {} ## дебаф -> осталось секунд
	var active_bombs := 0
	var kills := 0


class Mob:
	var id: int
	var kind := Proto.MOB_BASIC
	var pos: Vector2
	var dir := Vector2i.ZERO
	var target: Vector2i
	var fireproof := 0.0 ## сколько ещё не горит


class Bomb:
	var owner: int
	var blast: int
	var fuse := FUSE
	var from_player := true ## занимает место в лимите бомб владельца


var w: int
var h: int
var grid: PackedByteArray
var players: Dictionary[int, Player] = {}
var mobs: Dictionary[int, Mob] = {}
var bombs: Dictionary[Vector2i, Bomb] = {}
var items: Dictionary[Vector2i, int] = {}
var placed_blocks: Dictionary[Vector2i, bool] = {} ## блоки игроков, бонусов не дают
var flames: Dictionary[Vector2i, Array] = {} ## клетка -> [осталось секунд, владелец]
var rng := RandomNumberGenerator.new()
var _tick := 0
var _next_mob_id := 1
var _buckets: Dictionary[Vector2i, Array] = {} ## мобы по ячейкам, обновляется каждый тик


func _init(width: int, height: int, player_ids: Array, mob_levels: Array, rng_seed := -1) -> void:
	w = Proto.fix_size(width)
	h = Proto.fix_size(height)
	if rng_seed >= 0:
		rng.seed = rng_seed
	else:
		rng.randomize()
	_generate_walls()
	for id: int in player_ids:
		_spawn_player(id)
	_spawn_mobs(mob_levels)


# --- Команды игроков ---

func set_input(id: int, dir: Vector2i) -> void:
	if is_alive(id) and (dir == Vector2i.ZERO or dir in Proto.DIRS):
		players[id].dir = dir
		if dir != Vector2i.ZERO:
			players[id].facing = dir


func place_bomb(id: int) -> void:
	if not is_alive(id) or players[id].effects.has(Proto.FX_NO_BOMB):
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


func use_shield(id: int) -> void:
	if not is_alive(id) or not players[id].has_shield:
		return
	players[id].has_shield = false
	players[id].protect = maxf(players[id].protect, SHIELD_TIME)
	event.emit({"t": "shield", "id": id, "time": SHIELD_TIME})


## Ставит разрушаемый блок в соседнюю клетку, куда смотрит игрок.
func place_block(id: int) -> void:
	if not is_alive(id) or players[id].blocks == 0:
		return
	var p := players[id]
	var own := cell_of(p.pos)
	var c := own + p.facing
	if not _can_put_block(c, id):
		return
	if (p.pos - Vector2(own)).dot(p.facing) > 0.0:
		p.pos = own # уже шагнул к этой клетке, возвращаем, чтобы не застрял в блоке
	p.blocks -= 1
	grid[index(c)] = Proto.SOFT
	placed_blocks[c] = true
	event.emit({"t": "block", "cell": index(c), "id": id, "blocks": p.blocks})


func _can_put_block(c: Vector2i, owner_id: int) -> bool:
	if tile(c) != Proto.EMPTY or bombs.has(c) or items.has(c) or flames.has(c):
		return false
	for p: Player in players.values():
		if p.alive and p.id != owner_id and p.pos.distance_to(c) < 1.0:
			return false
	for m: Mob in mobs.values():
		if m.kind != Proto.MOB_GHOST and m.pos.distance_to(c) < 1.0:
			return false
	return true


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
	var mob_kinds := {}
	for m: Mob in mobs.values():
		mob_kinds[m.id] = m.kind
	return {"t": "match", "mob_kinds": mob_kinds, "w": w, "h": h, "grid": grid,
		"protect": protect, "bombs": bomb_ages, "items": item_kinds}


## Позиции рядом с точкой: слать каждому всю карту слишком дорого.
func state_near(center: Vector2) -> Dictionary:
	return {"t": "state", "tick": _tick, "mobs_left": mobs.size(),
		"players": _pack(players.values().filter(func(p: Player) -> bool: return p.alive), center),
		"mobs": _pack(_mobs_near(center, Proto.VIEW_RADIUS), center)}


# --- Шаг симуляции ---

func tick(dt: float) -> void:
	_tick += 1
	for p: Player in players.values():
		if p.alive:
			_update_player(p, dt)
	for m: Mob in mobs.values():
		m.fireproof = maxf(m.fireproof - dt, 0.0)
		_move_mob(m, MOB_SPEEDS[m.kind] * dt)
	_fill_buckets()
	_update_flames(dt)
	_update_bombs(dt)
	_check_deaths()


func _update_player(p: Player, dt: float) -> void:
	p.protect = maxf(p.protect - dt, 0.0)
	for fx: int in p.effects.keys():
		p.effects[fx] -= dt
		if p.effects[fx] <= 0.0:
			p.effects.erase(fx)
	if p.dir != Vector2i.ZERO:
		var speed := p.speed * (SLOW_FACTOR if p.effects.has(Proto.FX_SLOW) else 1.0)
		p.pos = _step(p.pos, p.dir, speed * dt)
	_try_pickup(p)
	if p.effects.has(Proto.FX_AUTO_BOMB):
		place_bomb(p.id)


# --- Карта ---

func tile(c: Vector2i) -> int:
	if c.x < 0 or c.y < 0 or c.x >= w or c.y >= h:
		return Proto.HARD
	return grid[c.y * w + c.x]


func index(c: Vector2i) -> int:
	return c.y * w + c.x


static func cell_of(pos: Vector2) -> Vector2i:
	return Vector2i(roundi(pos.x), roundi(pos.y))


func _generate_walls() -> void:
	grid.resize(w * h)
	for y in h:
		for x in w:
			var v := Proto.EMPTY
			if x == 0 or y == 0 or x == w - 1 or y == h - 1 or (x % 2 == 0 and y % 2 == 0):
				v = Proto.HARD
			elif rng.randf() < SOFT_CHANCE:
				v = Proto.SOFT
			grid[y * w + x] = v


## Для каждого участка карты и каждого вида мобов уровень / 10 - это вероятность,
## что здесь появится один такой моб. Поэтому число мобов само растёт с картой.
func _spawn_mobs(levels: Array) -> void:
	var found: Array[Mob] = []
	for top in range(1, h - 1, CHUNK):
		for left in range(1, w - 1, CHUNK):
			var free := _free_cells(Rect2i(left, top, CHUNK, CHUNK))
			for kind in Proto.MOB_KINDS:
				if free.is_empty() or rng.randf() * Proto.MOB_LEVEL_MAX >= levels[kind]:
					continue
				var k := rng.randi_range(0, free.size() - 1)
				var c: Vector2i = free.pop_at(k)
				if _distance_to_players(c) >= MOB_SAFE_DIST:
					found.append(_new_mob(kind, c))
	while found.size() > MAX_MOBS:
		var k := rng.randi_range(0, found.size() - 1)
		found[k] = found[-1]
		found.pop_back()
	for m in found:
		mobs[m.id] = m


func _free_cells(area: Rect2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			if tile(Vector2i(x, y)) == Proto.EMPTY:
				result.append(Vector2i(x, y))
	return result


func _new_mob(kind: int, c: Vector2i) -> Mob:
	var m := Mob.new()
	m.id = _next_mob_id
	_next_mob_id += 1
	m.kind = kind
	m.pos = c
	m.target = c
	return m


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


## Случайный перекрёсток подальше от других игроков.
func _find_spawn() -> Vector2i:
	var best := Vector2i.ONE
	var best_dist := -1.0
	for attempt in 40:
		var c := Vector2i(rng.randi_range(0, (w - 3) / 2), rng.randi_range(0, (h - 3) / 2)) * 2 + Vector2i.ONE
		var dist := _distance_to_players(c)
		if dist > best_dist:
			best_dist = dist
			best = c
		if dist >= PLAYER_SPAWN_DIST:
			break
	return best


func _distance_to_players(c: Vector2i) -> float:
	var dist := INF
	for p: Player in players.values():
		dist = minf(dist, p.pos.distance_to(c))
	return dist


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
	if not _mob_can_enter(m, m.target, own):
		m.target = own # путь перекрыли бомбой
	m.pos = m.pos.move_toward(m.target, dist)
	if m.pos != Vector2(m.target):
		return
	if m.kind == Proto.MOB_EATER and bombs.has(m.target):
		_remove_bomb(m.target)
		event.emit({"t": "eaten", "cell": index(m.target)})
	var chase := _chase_dir(m)
	if chase != Vector2i.ZERO:
		m.dir = chase
		m.target += chase
		return
	var options: Array[Vector2i] = []
	for d in Proto.DIRS:
		if _mob_can_enter(m, m.target + d, m.target):
			options.append(d)
	if options.is_empty():
		return
	if options.size() > 1:
		options.erase(-m.dir) # назад только из тупика
	if not (m.dir in options and rng.randf() < 0.6):
		m.dir = options[rng.randi_range(0, options.size() - 1)]
	m.target += m.dir


func _mob_can_enter(m: Mob, c: Vector2i, own: Vector2i) -> bool:
	match m.kind:
		Proto.MOB_GHOST:
			return c.x > 0 and c.y > 0 and c.x < w - 1 and c.y < h - 1
		Proto.MOB_EATER:
			return tile(c) == Proto.EMPTY
	return _walkable(c, own)


func _fill_buckets() -> void:
	_buckets.clear()
	for m: Mob in mobs.values():
		var key := Vector2i(m.pos / BUCKET)
		if _buckets.has(key):
			_buckets[key].append(m)
		else:
			_buckets[key] = [m]


## Живые мобы из ячеек вокруг точки. Может вернуть и чуть более далёких.
func _mobs_near(center: Vector2, radius: float) -> Array[Mob]:
	var result: Array[Mob] = []
	var from := Vector2i(((center - Vector2(radius, radius)) / BUCKET).floor())
	var to := Vector2i(((center + Vector2(radius, radius)) / BUCKET).floor())
	for y in range(from.y, to.y + 1):
		for x in range(from.x, to.x + 1):
			for m: Mob in _buckets.get(Vector2i(x, y), []):
				if mobs.has(m.id):
					result.append(m)
	return result


## Куда идти охотнику за игроком и пожирателю за бомбой. ZERO = просто бродить.
func _chase_dir(m: Mob) -> Vector2i:
	var goals := {}
	match m.kind:
		Proto.MOB_HUNTER:
			for p: Player in players.values():
				if p.alive and p.protect == 0.0:
					goals[cell_of(p.pos)] = true
			return _first_step(m, goals, HUNT_STEPS)
		Proto.MOB_EATER:
			goals.assign(bombs)
			return _first_step(m, goals, EATER_STEPS)
	return Vector2i.ZERO


## Первый шаг кратчайшего пути моба к ближайшей цели или ZERO, если дойти нельзя.
## Обычный поиск в ширину, но не дальше max_steps клеток.
func _first_step(m: Mob, goals: Dictionary, max_steps: int) -> Vector2i:
	var from := m.target
	var is_close := func(c: Vector2i) -> bool:
		return absi(c.x - from.x) + absi(c.y - from.y) <= max_steps
	if not goals.keys().any(is_close):
		return Vector2i.ZERO
	var step_to := {from: Vector2i.ZERO} ## клетка -> с какого шага начался путь к ней
	var wave: Array[Vector2i] = [from]
	for i in max_steps:
		var next_wave: Array[Vector2i] = []
		for c in wave:
			for d in Proto.DIRS:
				var n := c + d
				if step_to.has(n) or not _mob_can_enter(m, n, from):
					continue
				step_to[n] = d if c == from else step_to[c]
				if goals.has(n):
					return step_to[n]
				next_wave.append(n)
		wave = next_wave
	return Vector2i.ZERO


# --- Бомбы и бонусы ---

func _remove_bomb(c: Vector2i) -> void:
	var bomb := bombs[c]
	bombs.erase(c)
	if bomb.from_player and players.has(bomb.owner):
		players[bomb.owner].active_bombs -= 1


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
		_remove_bomb(c)
	for c: Vector2i in fire:
		flames[c] = [FLAME_TIME, fire[c]]
	for c: Vector2i in burned:
		items.erase(c)
	var dropped := {}
	for c: Vector2i in walls:
		grid[index(c)] = Proto.EMPTY
		if not placed_blocks.erase(c) and rng.randf() < ITEM_CHANCE:
			items[c] = rng.rand_weighted(ITEM_WEIGHTS)
			dropped[index(c)] = items[c]
	event.emit({"t": "explode", "bombs": _indices(exploded), "flames": _indices(fire),
		"walls": _indices(walls), "burned": _indices(burned), "items": dropped, "time": FLAME_TIME})


func _try_pickup(p: Player) -> void:
	var c := cell_of(p.pos)
	if not items.has(c):
		return
	var kind := items[c]
	if kind == Proto.ITEM_SHIELD and p.has_shield:
		return # второй щит взять нельзя, пусть лежит
	items.erase(c)
	var mystery := kind == Proto.ITEM_MYSTERY
	if mystery:
		if rng.randf() < DEBUFF_CHANCE:
			_add_debuff(p, c)
			return
		kind = rng.randi_range(Proto.ITEM_BOMB, Proto.ITEM_BLOCK if p.has_shield else Proto.ITEM_SHIELD)
	match kind:
		Proto.ITEM_BOMB: p.bombs = mini(p.bombs + 1, MAX_BOMBS)
		Proto.ITEM_RANGE: p.blast = mini(p.blast + 1, MAX_RANGE)
		Proto.ITEM_SPEED: p.speed = minf(p.speed + 0.5, MAX_SPEED)
		Proto.ITEM_BLOCK: p.blocks = mini(p.blocks + 1, MAX_BLOCKS)
		Proto.ITEM_SHIELD: p.has_shield = true
	event.emit({"t": "pickup", "id": p.id, "cell": index(c), "kind": kind, "mystery": mystery,
		"bombs": p.bombs, "range": p.blast, "speed": p.speed, "blocks": p.blocks, "shield": p.has_shield})


func _add_debuff(p: Player, c: Vector2i) -> void:
	var fx: int = DEBUFF_TIMES.keys()[rng.randi_range(0, DEBUFF_TIMES.size() - 1)]
	p.effects[fx] = DEBUFF_TIMES[fx]
	event.emit({"t": "effect", "id": p.id, "cell": index(c), "kind": fx, "time": DEBUFF_TIMES[fx]})


# --- Смерть ---

func _kill_mob(m: Mob, by: int) -> void:
	mobs.erase(m.id)
	_add_kill(by)
	event.emit({"t": "died", "kind": "mob", "id": m.id, "by": by})
	var c := cell_of(m.pos)
	match m.kind:
		Proto.MOB_BOMBER:
			if not bombs.has(c):
				var b := Bomb.new() # взорвётся в следующем тике
				b.owner = by
				b.blast = BOMBER_BLAST
				b.fuse = 0.0
				b.from_player = false
				bombs[c] = b
		Proto.MOB_SLIME:
			for i in 2:
				var small := _new_mob(Proto.MOB_SLIME_SMALL, c)
				small.fireproof = FLAME_TIME + 0.2 # иначе сгорит в том же огне
				mobs[small.id] = small
				event.emit({"t": "mob", "id": small.id, "kind": small.kind})


func _check_deaths() -> void:
	for m: Mob in mobs.values():
		var c := cell_of(m.pos)
		if flames.has(c) and m.fireproof == 0.0:
			_kill_mob(m, flames[c][1])
	for p: Player in players.values():
		if not p.alive or p.protect > 0.0:
			continue
		var by := -1
		var c := cell_of(p.pos)
		if flames.has(c):
			by = flames[c][1]
		else:
			for m in _mobs_near(p.pos, MOB_HIT_DIST):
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
