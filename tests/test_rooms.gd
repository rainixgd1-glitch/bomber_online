extends TestCase
## Комнаты: вход, права владельца, настройки, начало и конец раунда.

var _manager: RoomManager
var _inbox: Dictionary[int, Array] = {}


func run() -> void:
	_manager = RoomManager.new()
	_manager.outgoing.connect(func(id: int, msg: Dictionary) -> void:
		_inbox.get_or_add(id, []).append(msg.duplicate(true)))
	_test_entering()
	_test_settings()
	_test_round()
	_test_leaving()


func _say(id: int, type: String, fields := {}) -> void:
	_manager.handle(id, fields.merged({"t": type}))


func _last(id: int, type: String) -> Dictionary:
	var found: Array = _inbox.get(id, []).filter(func(m: Dictionary) -> bool: return m.t == type)
	return found[-1] if not found.is_empty() else {}


func _enter(id: int, code: String) -> void:
	_say(id, "hello", {"version": Proto.VERSION, "name": "P%d" % id})
	_say(id, "join", {"code": code})


func _skip(sec: float) -> void:
	for i in roundi(sec / Proto.TICK) + 1:
		_manager.advance(Proto.TICK)


func _room() -> Room:
	return _manager.rooms.values()[0]


func _test_entering() -> void:
	_say(1, "create")
	check(_manager.rooms.is_empty(), "без hello нельзя")
	_say(9, "hello", {"version": -1})
	check(_last(9, "error").code == Proto.ERR_VERSION, "чужая версия отклонена")
	_say(9, "create")
	check(not _manager.is_accepted(9) and _manager.rooms.is_empty(), "устаревший клиент не допущен")
	_say(9, "hello", {"version": Proto.VERSION + 1})
	check(_last(9, "error").code == Proto.ERR_SERVER_OLD, "клиент новее сервера")
	_say(1, "hello", {"version": Proto.VERSION, "name": "  " + "x".repeat(50)})
	_say(1, "create")
	var info := _last(1, "room")
	check(info.code.length() == Proto.CODE_LENGTH and info.owner == 1, "комната создана")
	check(info.members[0].name.length() == Proto.NAME_LENGTH, "имя обрезано")
	_enter(2, "нет")
	check(_last(2, "error").code == Proto.ERR_NO_ROOM, "неверный код")
	_say(2, "list")
	check(_last(2, "rooms").rooms.is_empty(), "приватной комнаты нет в списке")
	_say(1, "settings", {"settings": {"public": true}})
	_say(2, "list")
	check(_last(2, "rooms").rooms.size() == 1, "публичная есть в списке")
	_say(1, "start")
	check(_last(1, "error").code == Proto.ERR_NEED_PLAYERS and _room().match_ == null, "одному до последнего нельзя")
	_say(2, "join", {"code": info.code})
	check(_last(1, "room").members.size() == 2, "владелец видит вошедшего")


func _test_settings() -> void:
	_say(2, "settings", {"settings": {"w": 99}})
	check(_room().settings.w == 31, "чужой не меняет настройки")
	_say(2, "start")
	check(_room().match_ == null, "чужой не начинает игру")
	_say(1, "settings", {"settings": {"w": 12, "h": "x", "max_players": 1, "rule": "?"}})
	var s := _room().settings
	check(s.w == 13 and s.h == 31 and s.max_players == 2 and s.rule == Proto.RULE_LAST, "настройки проверяются")
	_say(1, "settings", {"settings": {"mobs": [99, -5, 0, 0, 0, 0, 3]}})
	check(s.mobs == [10, 0, 0, 0, 0, 0, 3], "уровни мобов ограничены 0-10")
	_say(1, "settings", {"settings": {"mobs": [1, "x"]}})
	check(s.mobs.size() == 7, "неверный список мобов отброшен")
	_enter(3, _room().code)
	check(_last(3, "error").code == Proto.ERR_ROOM_FULL, "нет мест")
	_say(1, "settings", {"settings": {"max_players": 99}})
	check(s.max_players == Proto.PLAYERS_LIMIT, "не больше 20")


func _test_round() -> void:
	_say(1, "start")
	check(not _last(2, "match").is_empty(), "раунд начался у всех")
	_enter(3, _room().code)
	check(not _last(3, "match").is_empty() and not _room().match_.is_alive(3), "опоздавший наблюдает")
	_say(4, "hello", {"version": Proto.VERSION, "name": "P4"})
	_say(4, "list")
	check(_last(4, "rooms").rooms[0].playing, "идущая игра помечена в списке")
	_say(3, "view", {"pos": Vector2(NAN, 0)})
	_skip(0.1)
	check(_last(3, "state").has("players"), "наблюдатель получает позиции")
	_room().match_.players[2].alive = false
	_skip(0.1)
	check(_last(1, "match_end").winner == 1, "победил последний")
	_skip(Room.END_DELAY)
	var info := _last(3, "room")
	check(not info.playing and info.winner != "", "все вернулись в лобби")

	_say(1, "settings", {"settings": {"rule": Proto.RULE_ALL}})
	_say(1, "start")
	_inbox.clear()
	for id: int in [1, 2]:
		_room().match_.players[id].alive = false
	_skip(0.1)
	check(_last(1, "match_end").is_empty(), "до смерти всех: раунд продолжается")
	_room().match_.players[3].alive = false
	_skip(0.1)
	check(_last(1, "match_end").winner == 0, "до смерти всех: конец")
	_skip(Room.END_DELAY)


func _test_leaving() -> void:
	_manager.disconnect_peer(1)
	check(_last(2, "room").owner == 2, "владение перешло следующему")
	_say(2, "start")
	_manager.disconnect_peer(2)
	_skip(0.1)
	_manager.disconnect_peer(3)
	check(_manager.rooms.is_empty(), "пустая комната удалена")
