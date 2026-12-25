extends TestCase
## Правила раунда: движение, бомбы, бонусы, смерть.

var _events: Array[Dictionary] = []


func run() -> void:
	_test_map()
	_test_movement()
	_test_bombs()
	_test_deaths()


## Пустая карта 13 x 13 без мобов, игрок 1 в углу и без неуязвимости.
func _arena() -> GameMatch:
	var m := GameMatch.new(13, 13, [1], 7)
	m.mobs.clear()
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
	var m := GameMatch.new(100, 200, range(1, 21), 1)
	check(m.w == 101 and m.h == 201, "100x200 -> 101x201")
	check(m.tile(Vector2i(2, 2)) == Proto.HARD and m.tile(Vector2i(100, 7)) == Proto.HARD, "столбы и край")
	check(m.alive_ids().size() == 20, "20 игроков появились")
	var start := Time.get_ticks_usec()
	_skip(m, 5)
	print("     тик большой карты: ", (Time.get_ticks_usec() - start) / 150, " мкс")
	check(m.mobs.values().all(func(mob: GameMatch.Mob) -> bool:
		return m.tile(GameMatch.cell_of(mob.pos)) == Proto.EMPTY), "мобы не в стенах")
	var state := m.state_near(Vector2(50, 100))
	check(state.mobs.size() / 3 < m.mobs.size() / 3, "клиент получает только ближних мобов")
	check(GameMatch.new(11, 11, range(1, 21), 1).alive_ids().size() == 20, "20 игроков на карте 11x11")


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
	var mob := GameMatch.Mob.new()
	mob.id = 1
	mob.pos = Vector2(1, 1)
	mob.target = Vector2i(1, 1)
	m.mobs[1] = mob
	_skip(m, 0.1)
	check(not m.is_alive(1), "моб убивает")
