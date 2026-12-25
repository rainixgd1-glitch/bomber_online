extends TestCase
## Клиент целиком в одиночной игре: меню, лобби, касания, смерть, возврат в лобби.

var _main: Node


func run() -> void:
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP # без экрана окно крошечное, задаём 1280 x 720
	_main = load("res://client/main.tscn").instantiate()
	root.add_child(_main)
	await process_frame
	await process_frame
	_check_fits("меню")
	_main._open_join()
	_main._screen.show_rooms([{"code": "12345", "owner": "W".repeat(16), "players": 1, "max_players": 20,
		"w": 201, "h": 201, "rule": Proto.RULE_ALL}])
	await process_frame
	await process_frame
	_check_fits("вход по коду")
	await _test_lobby()
	await _test_game()


func _check_fits(what: String) -> void:
	var view := root.get_visible_rect()
	var content: Control = _main._screen.get_child(0).get_child(0)
	check(view.encloses(content.get_global_rect()), "%s помещается: %s в %s" % [what, content.size, view.size])


func _touch(index: int, pos: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = index
	e.position = pos
	e.pressed = pressed
	root.push_input(e, true)


func _drag(index: int, pos: Vector2, relative: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = index
	e.position = pos
	e.relative = relative
	root.push_input(e, true)


func _test_lobby() -> void:
	_main._play_solo()
	check(await wait_for(func() -> bool: return _main._screen is LobbyScreen), "лобби открылось")
	_main._screen.solo = false # проверяем самый полный вариант лобби
	_main._screen.update(_main._room)
	await process_frame
	await process_frame
	_check_fits("лобби")
	_main._send({"t": "settings", "settings": {"w": 100, "h": 200}})
	check(_main._room.settings.w == 101 and _main._room.settings.h == 201, "размер изменён")


func _test_game() -> void:
	_main._send({"t": "start"})
	var game: GameScreen = _main._screen
	var world := game.world
	var server: GameMatch = _main._transport.manager.rooms.values()[0].match_
	await wait(0.4)
	check(world.w == 101 and world.grid == server.grid, "карта получена")
	check(world.players.has(1) and game.controls.size == root.get_visible_rect().size, "игрок виден")

	var p := server.players[1]
	var start := p.pos
	var cell := GameMatch.cell_of(p.pos)
	var dir := Vector2i.ZERO
	for d in Proto.DIRS:
		if server.tile(cell + d) == Proto.EMPTY:
			dir = d
	_touch(0, Vector2(200, 500), true)
	_drag(0, Vector2(200, 500) + Vector2(dir) * 80, Vector2(dir) * 80)
	await wait(0.4)
	check(p.pos != start, "джойстик двигает игрока")
	_touch(0, Vector2(200, 500), false)
	_touch(1, Vector2(1100, 550), true)
	_touch(1, Vector2(1100, 550), false)
	await wait(0.3)
	check(world.players[1].distance_to(p.pos) < 0.05, "клиент догнал сервер")
	check(world.bombs.size() == 1, "кнопка ставит бомбу")
	p.protect = 0.0
	check(await wait_for(func() -> bool: return world.spectating, 4), "смерть -> наблюдатель")
	print("     ", game._notice.text.replace("\n", " / "), " | ", game._stats.text)
	check(world.grid == server.grid and world.items.size() == server.items.size(), "мир совпадает после взрыва")
	world.camera = Vector2(3000, 3000)
	_touch(0, Vector2(600, 400), true)
	_drag(0, Vector2(500, 400), Vector2(-100, 0))
	check(world.camera.x == 3100.0, "камера наблюдателя")
	world.pan(Vector2(-99999, -99999))
	check(world.camera == root.get_visible_rect().size / 2.0, "камера не выходит за край")
	check(await wait_for(func() -> bool: return _main._screen is LobbyScreen), "после раунда снова лобби")
	_main._open_menu()
	await process_frame
	check(_main._transport == null, "выход в меню закрывает связь")
