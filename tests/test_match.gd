extends TestCase
## Правила раунда: движение, бомбы, бонусы, смерть.

const NO_MOBS := [0, 0, 0, 0, 0, 0, 0]
const ALL_MOBS := [10, 10, 10, 10, 10, 10, 10]

var _events: Array[Dictionary] = []


func run() -> void:
	_test_map()
	_test_movement()
	_test_bombs()
	_test_deaths()
	_test_blocks()
	_test_mobs()
	_test_new_mobs()
	_test_shield()
	_test_mystery()


## Пустая карта 13 x 13 без мобов, игрок 1 в углу и без неуязвимости.
func _arena() -> GameMatch:
	var m := GameMatch.new(13, 13, [1], NO_MOBS, 7)
	for i in m.grid.size():
		if m.grid[i] == Proto.SOFT:
			m.grid[i] = Proto.EMPTY
	m.players[1].pos = Vector2(1, 1)
	m.players[1].protect = 0.0
	_events.clear()
	m.event.connect(func(e: Dictionary) -> void: _events.append(e))
	return m


func _skip(m: GameMatch, sec: float) -> void:
	for i in roundi(sec / Proto.TICK):
		m.tick(Proto.TICK)


func _happened(type: String) -> bool:
	return _events.any(func(e: Dictionary) -> bool: return e.t == type)


func _test_map() -> void:
	var m := GameMatch.new(200, 200, range(1, 21), ALL_MOBS, 1)
	check(m.w == 201 and m.h == 201, "200x200 -> 201x201")
	check(m.mobs.size() == GameMatch.MAX_MOBS, "мобов не больше предела")
	check(m.tile(Vector2i(2, 2)) == Proto.HARD and m.tile(Vector2i(200, 7)) == Proto.HARD, "столбы и край")
	check(m.alive_ids().size() == 20, "20 игроков появились")
	var start := Time.get_ticks_usec()
	for i in 90:
		m.tick(Proto.TICK)
		for id in range(1, 21):
			m.state_near(m.players[id].pos)
	print("     худший случай, 20 игроков и ", m.mobs.size(), " мобов: ", (Time.get_ticks_usec() - start) / 90, " мкс на тик")
	check(m.mobs.values().all(func(mob: GameMatch.Mob) -> bool:
		return mob.kind == Proto.MOB_GHOST or m.tile(GameMatch.cell_of(mob.pos)) == Proto.EMPTY), "мобы не в стенах")
	var state := m.state_near(Vector2(50, 100))
	check(state.mobs.size() / 3 < m.mobs.size() / 3, "клиент получает только ближних мобов")
	check(GameMatch.new(11, 11, range(1, 21), ALL_MOBS, 1).alive_ids().size() == 20, "20 игроков на карте 11x11")


func _test_movement() -> void:
	var m := _arena()
	m.set_input(1, Vector2i.RIGHT)
	_skip(m, 10)
	check(m.players[1].pos == Vector2(11, 1), "стена останавливает")
	m.players[1].pos = Vector2(2.6, 1)
	m.set_input(1, Vector2i.DOWN)
	_skip(m, 1)
	check(m.players[1].pos.x == 3.0 and m.players[1].pos.y > 3.0, "доводка в проход")
	m.set_input(1, Vector2i(5, 5))
	check(m.players[1].dir == Vector2i.DOWN, "неверное направление отброшено")


func _test_bombs() -> void:
	var m := _arena()
	m.grid[m.index(Vector2i(4, 1))] = Proto.SOFT
	m.players[1].pos = Vector2(3, 1)
	m.place_bomb(1)
	m.place_bomb(1)
	check(m.bombs.size() == 1, "лимит бомб")
	m.set_input(1, Vector2i.DOWN)
	_skip(m, 1)
	m.set_input(1, Vector2i.UP)
	_skip(m, 1)
	check(m.players[1].pos.y > 1.4, "бомба не пускает обратно")
	m.players[1].pos = Vector2(5, 5)
	_skip(m, 1)
	check(m.is_alive(1) and m.bombs.is_empty() and _happened("explode"), "взрыв, игрок убежал")
	check(m.tile(Vector2i(4, 1)) == Proto.EMPTY and m.players[1].active_bombs == 0, "стена разрушена")

	m = _arena()
	m.players[1].bombs = 2
	m.place_bomb(1)
	_skip(m, 1)
	m.players[1].pos = Vector2(3, 1)
	m.place_bomb(1)
	m.players[1].pos = Vector2(9, 9)
	_skip(m, 1.6)
	check(m.bombs.is_empty(), "цепной взрыв")

	m = _arena()
	m.place_bomb(1)
	m.remove_player(1)
	_skip(m, 3)
	check(m.bombs.is_empty(), "бомба ушедшего игрока взрывается")


func _test_deaths() -> void:
	var m := _arena()
	m.place_bomb(1)
	_skip(m, 2.6)
	check(not m.is_alive(1) and _happened("died") and m.players[1].kills == 0, "погиб на своей бомбе")
	m.place_bomb(1)
	check(m.bombs.is_empty(), "мёртвый не ставит бомбы")

	m = _arena()
	m.items[Vector2i(1, 1)] = Proto.ITEM_RANGE
	_skip(m, 0.1)
	check(m.players[1].blast == 3 and _happened("pickup"), "бонус подобран")
	_add_mob(m, Proto.MOB_BASIC, Vector2i(1, 1))
	_skip(m, 0.1)
	check(not m.is_alive(1), "моб убивает")


func _add_mob(m: GameMatch, kind: int, cell: Vector2i) -> GameMatch.Mob:
	var mob := GameMatch.Mob.new()
	mob.id = m._next_mob_id
	m._next_mob_id += 1
	mob.kind = kind
	mob.pos = cell
	mob.target = cell
	m.mobs[mob.id] = mob
	return mob


func _test_blocks() -> void:
	var m := _arena()
	var p := m.players[1]
	var cell := Vector2i(1, 1)
	m.place_block(1)
	check(m.tile(cell) == Proto.EMPTY, "без блоков ставить нечего")
	m.items[cell] = Proto.ITEM_BLOCK
	_skip(m, 0.1)
	check(p.blocks == 1, "блок подобран")
	_add_mob(m, Proto.MOB_BASIC, cell)
	m.place_block(1)
	check(m.tile(cell) == Proto.EMPTY and p.blocks == 1, "на моба блок не поставить")
	m.mobs.clear()
	p.pos = Vector2(1.3, 1)
	m.place_block(1)
	check(m.tile(cell) == Proto.SOFT and p.blocks == 0, "блок встал под игроком")
	m.place_bomb(1)
	check(m.bombs.is_empty(), "бомбу в блок не поставить")
	m.set_input(1, Vector2i.RIGHT)
	_skip(m, 1)
	check(p.pos.x > 3.0, "с блока можно сойти")
	m.set_input(1, Vector2i.LEFT)
	_skip(m, 3)
	check(p.pos == Vector2(2, 1), "обратно блок не пускает")

	m = _arena()
	p = m.players[1]
	var wall := Vector2i(2, 1)
	m.grid[m.index(wall)] = Proto.SOFT
	m.placed_blocks[wall] = true
	p.pos = Vector2(5, 1)
	p.blast = 8
	m.place_bomb(1)
	p.pos = Vector2(1, 1)
	_skip(m, 2.7)
	check(m.is_alive(1) and m.tile(wall) == Proto.EMPTY and m.items.is_empty(), "блок закрыл от взрыва и сломался без бонуса")


func _test_mobs() -> void:
	var kinds := {}
	for mob: GameMatch.Mob in GameMatch.new(100, 100, [], ALL_MOBS, 1).mobs.values():
		kinds[mob.kind] = true
	check(kinds.size() == Proto.MOB_KINDS, "на карте все виды мобов")

	var m := _arena()
	_add_mob(m, Proto.MOB_HUNTER, Vector2i(5, 3))
	_skip(m, 4.5)
	check(not m.is_alive(1), "охотник догнал стоящего игрока")

	m = _arena()
	for c: Vector2i in [Vector2i(2, 1), Vector2i(1, 2)]:
		m.grid[m.index(c)] = Proto.SOFT
	var hunter := _add_mob(m, Proto.MOB_HUNTER, Vector2i(3, 1))
	check(m._chase_dir(hunter) == Vector2i.ZERO, "за стеной охотник не гонится")
	m.grid[m.index(Vector2i(2, 1))] = Proto.EMPTY
	check(m._chase_dir(hunter) == Vector2i.LEFT, "путь открылся, гонится")
	hunter.target = Vector2i(11, 11)
	check(m._chase_dir(hunter) == Vector2i.ZERO, "далёкого игрока не чует")

	m = _arena()
	m.players[1].protect = 1000.0
	var ghost := _add_mob(m, Proto.MOB_GHOST, Vector2i(5, 5))
	var was_in_wall := false
	var inside := true
	for i in 3000:
		m.tick(Proto.TICK)
		var c := GameMatch.cell_of(ghost.pos)
		was_in_wall = was_in_wall or m.tile(c) == Proto.HARD
		inside = inside and c.x > 0 and c.y > 0 and c.x < 12 and c.y < 12
	check(was_in_wall and inside, "призрак ходит сквозь стены, но не за край")


func _test_new_mobs() -> void:
	var few := GameMatch.new(100, 100, [], [1, 0, 0, 0, 0, 0, 0], 1).mobs.size()
	var many := GameMatch.new(100, 100, [], [10, 0, 0, 0, 0, 0, 0], 1).mobs.size()
	var small_map := GameMatch.new(31, 31, [], [10, 0, 0, 0, 0, 0, 0], 1).mobs.size()
	print("     обычных мобов на 101x101: уровень 1 = ", few, ", уровень 10 = ", many, "; на 31x31 = ", small_map)
	check(few * 5 < many and small_map * 5 < many, "число мобов зависит от уровня и карты")

	var m := _arena()
	m.players[1].pos = Vector2(5, 1)
	_add_mob(m, Proto.MOB_BOMBER, Vector2i(3, 1))
	m.flames[Vector2i(3, 1)] = [0.1, 1]
	_skip(m, 0.2)
	check(not m.is_alive(1), "подрывник взорвался и убил рядом стоящего")
	check(m.players[1].active_bombs == 0, "его взрыв не трогает лимит бомб")

	m = _arena()
	_add_mob(m, Proto.MOB_SLIME, Vector2i(5, 5))
	m.flames[Vector2i(5, 5)] = [GameMatch.FLAME_TIME, 1]
	_skip(m, 0.5)
	check(m.mobs.size() == 2 and m.players[1].kills == 1, "слизень разделился, дети не сгорели сразу")
	for mob: GameMatch.Mob in m.mobs.values():
		mob.fireproof = 0.0
		m.flames[GameMatch.cell_of(mob.pos)] = [0.1, 1]
	_skip(m, 0.1)
	check(m.mobs.is_empty(), "маленькие слизни умирают насовсем")

	m = _arena()
	m.place_bomb(1)
	m.players[1].pos = Vector2(9, 9)
	_add_mob(m, Proto.MOB_EATER, Vector2i(3, 1))
	_skip(m, 2)
	check(_happened("eaten") and m.bombs.is_empty() and m.players[1].active_bombs == 0, "пожиратель съел бомбу")
	_skip(m, 1)
	check(not _happened("explode"), "съеденная бомба не взорвалась")


func _test_shield() -> void:
	var m := _arena()
	var p := m.players[1]
	m.use_shield(1)
	check(p.protect == 0.0, "без щита включать нечего")
	m.items[Vector2i(1, 1)] = Proto.ITEM_SHIELD
	_skip(m, 0.1)
	m.items[Vector2i(1, 1)] = Proto.ITEM_SHIELD
	_skip(m, 0.1)
	check(p.has_shield and m.items.size() == 1, "второй щит остался лежать")
	m.items.clear()
	m.use_shield(1)
	_add_mob(m, Proto.MOB_BASIC, Vector2i(1, 1)).target = Vector2i(1, 1)
	m.flames[Vector2i(1, 1)] = [GameMatch.FLAME_TIME, 1]
	_skip(m, 0.4)
	check(m.is_alive(1) and not p.has_shield, "щит спас и потратился")
	m.mobs.clear()
	_skip(m, 2.7)
	m.flames[Vector2i(1, 1)] = [GameMatch.FLAME_TIME, 1]
	_skip(m, 0.1)
	check(not m.is_alive(1), "через 3 секунды щит кончился")


func _test_mystery() -> void:
	var m := _arena()
	var got := {"pickup": 0, "effect": 0}
	for i in 100:
		m.players[1].effects.clear()
		_events.clear()
		m.items[Vector2i(1, 1)] = Proto.ITEM_MYSTERY
		m._try_pickup(m.players[1])
		got[_events[0].t] += 1
	check(got.pickup > 20 and got.effect > 20, "в неизвестном предмете бывает и хорошее, и плохое")

	m = _arena()
	var p := m.players[1]
	p.effects = {Proto.FX_NO_BOMB: 10.0}
	m.place_bomb(1)
	check(m.bombs.is_empty(), "блокировка бомб")
	_skip(m, 10.1)
	m.place_bomb(1)
	check(m.bombs.size() == 1, "блокировка прошла")

	m = _arena()
	m.players[1].effects = {Proto.FX_AUTO_BOMB: 3.0}
	_skip(m, 0.1)
	check(m.bombs.size() == 1, "бомба поставилась сама")

	m = _arena()
	m.players[1].effects = {Proto.FX_SLOW: 6.0}
	m.set_input(1, Vector2i.RIGHT)
	_skip(m, 1)
	check(absf(m.players[1].pos.x - 3.0) < 0.1, "замедление вдвое")
