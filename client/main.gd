extends Node
## Корень клиента: держит связь с сервером и переключает экраны.

const ERRORS := {
	Proto.ERR_VERSION: "Игра устарела, скачайте новую версию",
	Proto.ERR_SERVER_OLD: "Сервер ещё не обновлён, перезапустите его на новом коде",
	Proto.ERR_NO_ROOM: "Комнаты с таким кодом нет",
	Proto.ERR_ROOM_FULL: "В комнате нет мест",
	Proto.ERR_SERVER_FULL: "На сервере слишком много комнат",
	Proto.ERR_NEED_PLAYERS: "Для игры до последнего выжившего нужно хотя бы два игрока",
}
const TOAST_TIME := 4.0

var _screen: Control
var _transport: Transport
var _room: Dictionary
var _solo := false
var _after_hello: Callable ## что сделать, когда сервер ответит
var _attempt := 0          ## отличает текущую попытку подключения от отменённых
var _ui := CanvasLayer.new()
var _toast := UI.label("", 28)
var _toast_timer := Timer.new()


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color("1f2a30"))
	Prefs.load_all()
	add_child(_ui)
	_ui.layer = 10
	_ui.add_child(_toast)
	_toast.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_toast.offset_top = -60
	_toast_timer.one_shot = true
	_toast_timer.timeout.connect(func() -> void: _toast.text = "")
	add_child(_toast_timer)
	_open_menu()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST: # кнопка «Назад» на Android
		if _screen is MenuScreen:
			get_tree().quit()
		else:
			_open_menu()


# --- Экраны ---

func _show(screen: Control) -> void:
	if _screen != null:
		_screen.queue_free()
	_screen = screen
	add_child(screen)


## В меню связи с сервером нет, поэтому выход в меню = выход из комнаты.
func _open_menu() -> void:
	_attempt += 1
	if _transport != null:
		_transport.close()
		_transport = null
	var menu := MenuScreen.new()
	menu.create_pressed.connect(_play_online.bind(_create_room))
	menu.join_pressed.connect(_play_online.bind(_open_join))
	menu.solo_pressed.connect(_play_solo)
	_show(menu)


func _open_join() -> void:
	var join := JoinScreen.new()
	join.send.connect(_send)
	join.exit_pressed.connect(_open_menu)
	_show(join)


func _open_lobby() -> void:
	var lobby := LobbyScreen.new()
	lobby.solo = _solo
	lobby.send.connect(_send)
	lobby.exit_pressed.connect(_open_menu)
	_show(lobby)


func _open_game(snapshot: Dictionary) -> void:
	var game := GameScreen.new()
	game.send.connect(_send)
	game.exit_pressed.connect(_open_menu)
	_show(game)
	game.start(snapshot, _room)


func _show_toast(text: String) -> void:
	_toast.text = text
	_toast_timer.start(TOAST_TIME)


# --- Связь ---

func _play_solo() -> void:
	_solo = true
	_connect_to(LocalTransport.new(), func() -> void:
		_create_room()
		_send({"t": "settings", "settings": {"rule": Proto.RULE_ALL}}))


func _play_online(after_hello: Callable) -> void:
	_solo = false
	_attempt += 1
	var attempt := _attempt
	_show_toast("Ищем сервер...")
	var locator := ServerLocator.new()
	add_child(locator)
	var url := await locator.locate()
	locator.queue_free()
	if attempt != _attempt:
		return # игрок уже нажал что-то другое
	if url == "":
		_show_toast("Сервер сейчас выключен")
		return
	_show_toast("Подключаемся...")
	_connect_to(WsTransport.new(url), after_hello)


func _connect_to(transport: Transport, after_hello: Callable) -> void:
	_attempt += 1
	if _transport != null:
		_transport.close()
	_transport = transport
	_after_hello = after_hello
	transport.opened.connect(func() -> void:
		_send({"t": "hello", "version": Proto.VERSION, "name": Prefs.player_name}))
	transport.received.connect(_on_message)
	transport.closed.connect(_on_closed)
	add_child(transport)


func _create_room() -> void:
	_send({"t": "create"})


func _send(msg: Dictionary) -> void:
	if _transport != null:
		_transport.send(msg)


func _on_closed() -> void:
	_open_menu()
	_show_toast("Нет связи с сервером")


func _on_message(msg: Dictionary) -> void:
	match msg.t:
		"hello":
			_toast.text = ""
			_after_hello.call()
		"error":
			if msg.code in [Proto.ERR_VERSION, Proto.ERR_SERVER_OLD]:
				_open_menu() # сервер нас не пустит
			_show_toast(ERRORS.get(msg.code, "Ошибка: %s" % msg.code))
		"rooms":
			if _screen is JoinScreen:
				_screen.show_rooms(msg.rooms)
		"room":
			_on_room(msg)
		"match":
			_open_game(msg)
		_:
			if _screen is GameScreen:
				_screen.apply(msg)


func _on_room(room: Dictionary) -> void:
	_room = room
	if room.playing:
		if _screen is GameScreen:
			_screen.set_members(room)
		return # сам матч откроется по сообщению "match"
	if not _screen is LobbyScreen:
		_open_lobby()
	_screen.update(room)
