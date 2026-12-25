extends TestCase
## Настоящий сервер в отдельном процессе и два клиента по WebSocket.

const PORT := 18080


class Client:
	var net := WsTransport.new("ws://127.0.0.1:%d" % PORT)
	var last: Dictionary[String, Dictionary] = {}
	var lost := false

	func _init() -> void:
		net.received.connect(func(msg: Dictionary) -> void: last[msg.t] = msg)
		net.closed.connect(func() -> void: lost = true)

	func has(type: String) -> bool:
		return last.has(type)


func run() -> void:
	var pid := OS.create_process(OS.get_executable_path(), ["--headless", "--path",
		ProjectSettings.globalize_path("res://"), "res://server/server.tscn", "--", "--port=%d" % PORT])
	await wait(2.5)
	await _test_old_client()
	await _play()
	await _test_spectator()
	OS.kill(pid)


func _connect(player_name: String) -> Client:
	var c := Client.new()
	root.add_child(c.net)
	await wait_for(func() -> bool: return c.net._is_open)
	c.net.send({"t": "hello", "version": Proto.VERSION, "name": player_name})
	check(await wait_for(c.has.bind("hello")), "%s подключился" % player_name)
	return c


func _test_old_client() -> void:
	var c := Client.new()
	root.add_child(c.net)
	await wait_for(func() -> bool: return c.net._is_open)
	c.net.send({"t": "hello", "version": 1, "name": "Старый"})
	check(await wait_for(c.has.bind("error")) and c.last.error.code == Proto.ERR_VERSION, "старому клиенту отказано")
	check(await wait_for(func() -> bool: return c.lost, 12), "сервер его отключил")


func _play() -> void:
	var a := await _connect("Аня")
	var b := await _connect("Боря")
	a.net.send({"t": "create"})
	await wait_for(a.has.bind("room"))
	a.net.send({"t": "settings", "settings": {"w": 201, "h": 201, "public": true}})
	await wait(0.2)
	b.net.send({"t": "list"})
	await wait_for(b.has.bind("rooms"))
	b.net.send({"t": "join", "code": b.last.rooms.rooms[0].code})
	check(await wait_for(func() -> bool: return a.last.room.members.size() == 2), "оба в комнате")
	a.net.send({"t": "start"})
	check(await wait_for(b.has.bind("match")) and b.last.match.grid.size() == 201 * 201, "большая карта дошла")
	check(await wait_for(b.has.bind("state")), "позиции приходят")
	var tick: int = b.last.state.tick
	await wait(2.0)
	var rate: float = (b.last.state.tick - tick) / 2.0
	check(rate > 25 and rate < 35, "сервер держит темп: %.0f тиков/с" % rate)
	b.net.send({"t": "bomb"})
	check(await wait_for(a.has.bind("bomb")), "бомбу видит другой игрок")
	b.net._ws.put_packet("мусор".to_utf8_buffer())
	b.net.close()
	check(await wait_for(a.has.bind("match_end")), "соперник вышел, раунд окончен")
	check(await wait_for(func() -> bool: return not a.last.room.playing), "возврат в лобби")
	check(not a.lost, "связь не терялась")
	a.net.close()


## Настоящий клиент заходит в идущую игру: из списка, потом выходит и заходит по коду.
func _test_spectator() -> void:
	var a := await _connect("Хозяин")
	a.net.send({"t": "create"})
	await wait_for(a.has.bind("room"))
	a.net.send({"t": "settings", "settings": {"rule": Proto.RULE_ALL, "public": true,
		"w": 201, "h": 201, "mobs": [10, 10, 10, 10, 10, 10, 10]}})
	a.net.send({"t": "start"})
	await wait_for(a.has.bind("state"))
	a.net.send({"t": "bomb"})
	await wait_for(a.has.bind("bomb"))

	var main: Node = load("res://client/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	Prefs.server_url = "ws://127.0.0.1:%d" % PORT
	main._play_online(main._open_join)
	await wait_for(func() -> bool: return main._screen is JoinScreen)
	var room_button := func() -> Array: return main._screen._list.get_children().filter(
		func(n: Node) -> bool: return n is Button)
	check(await wait_for(func() -> bool: return room_button.call().size() == 1), "идущая игра есть в списке")
	room_button.call()[0].pressed.emit()
	await _check_watching(main, "из списка")
	main._open_menu()
	main._play_online(main._open_join)
	await wait_for(func() -> bool: return main._screen is JoinScreen)
	for digit: String in a.last.room.code:
		main._screen._press(digit)
	await _check_watching(main, "по коду повторно")
	a.net.close()
	check(await wait_for(func() -> bool: return main._screen is LobbyScreen), "после раунда наблюдатель в лобби")
	check(main._screen._is_owner(), "и может начать следующий")
	main._open_menu()


func _check_watching(main: Node, how: String) -> void:
	check(await wait_for(func() -> bool: return main._screen is GameScreen), "вход в идущую игру " + how)
	var world: WorldView = main._screen.world
	check(await wait_for(func() -> bool: return world.spectating and not world.mobs.is_empty()), "наблюдатель видит мобов")
