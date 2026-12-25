class_name JoinScreen
extends Control
## Вход в комнату: слева ввод кода, справа список публичных комнат.
## Своя цифровая клавиатура нужна потому, что системная в мобильных браузерах ненадёжна.

signal send(msg: Dictionary)
signal exit_pressed

const REFRESH := 2.0

var _code := ""
var _code_label := UI.label("", 52)
var _list := UI.column([])


func _ready() -> void:
	var keys := GridContainer.new()
	keys.columns = 3
	for key: String in ["1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", "←"]:
		if key == "":
			keys.add_child(Control.new())
		else:
			keys.add_child(UI.button(key, _press.bind(key), 110))
	_list.alignment = BoxContainer.ALIGNMENT_BEGIN
	UI.fill_centered(self, UI.column([
		UI.row([
			UI.column([UI.label("Код комнаты"), _code_label, keys]),
			UI.column([UI.label("Публичные комнаты"), UI.scroll(_list, Vector2(700, 440))]),
		]),
		UI.button("Назад", exit_pressed.emit, 200),
	]))
	_press("")
	show_rooms([])
	var timer := Timer.new()
	timer.wait_time = REFRESH
	timer.timeout.connect(_refresh)
	add_child(timer)
	timer.start()
	_refresh.call_deferred()


func show_rooms(rooms: Array) -> void:
	UI.clear(_list)
	if rooms.is_empty():
		_list.add_child(UI.label("Пока нет публичных комнат", 24))
	for room: Dictionary in rooms:
		var text := "%s   %d/%d   %d×%d   %s" % [room.owner, room.players, room.max_players,
			room.w, room.h, "смотреть игру" if room.playing else UI.rule_name(room.rule)]
		_list.add_child(UI.button(text, _join.bind(room.code), 670))


func _refresh() -> void:
	send.emit({"t": "list"})


func _join(code: String) -> void:
	send.emit({"t": "join", "code": code})


func _press(key: String) -> void:
	if key == "←":
		_code = _code.left(-1)
	elif _code.length() < Proto.CODE_LENGTH:
		_code += key
	_code_label.text = _code.rpad(Proto.CODE_LENGTH, "·")
	if _code.length() == Proto.CODE_LENGTH:
		_join(_code)
		_code = ""


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.is_pressed():
		return
	if event.keycode == KEY_BACKSPACE:
		_press("←")
	elif String.chr(event.unicode).is_valid_int():
		_press(String.chr(event.unicode))
