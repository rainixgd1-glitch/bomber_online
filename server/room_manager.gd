class_name RoomManager
extends RefCounted
## Весь сервер без сети: принимает сообщения игроков и раздаёт их по комнатам.
## Одинаково работает на настоящем сервере и внутри клиента в одиночной игре.

signal outgoing(peer_id: int, msg: Dictionary)

const MAX_ROOMS := 50
const LIST_LIMIT := 30

var rooms: Dictionary[String, Room] = {}
var _names: Dictionary[int, String] = {}    ## игроки, которые поздоровались
var _room_of: Dictionary[int, Room] = {}
var _time_left := 0.0


## Вызывать каждый кадр: сама делит время на тики фиксированной длины.
func advance(delta: float) -> void:
	_time_left = minf(_time_left + delta, 0.25) # после паузы не догоняем всё пропущенное
	while _time_left >= Proto.TICK:
		_time_left -= Proto.TICK
		for room: Room in rooms.values():
			room.tick(Proto.TICK)


func handle(id: int, msg: Dictionary) -> void:
	msg.t = Proto.read(msg, "t", "")
	if msg.t == "hello":
		_hello(id, msg)
	elif not _names.has(id):
		return
	elif _room_of.has(id):
		_room_of[id].handle(id, msg)
	else:
		match msg.t:
			"list": _send_list(id)
			"create": _create(id)
			"join": _join(id, Proto.read(msg, "code", ""))


## Прошёл ли игрок проверку версии.
func is_accepted(id: int) -> bool:
	return _names.has(id)


func disconnect_peer(id: int) -> void:
	_names.erase(id)
	if not _room_of.has(id):
		return
	var room := _room_of[id]
	_room_of.erase(id)
	room.remove_member(id)
	if room.members.is_empty():
		rooms.erase(room.code)


func _hello(id: int, msg: Dictionary) -> void:
	var version: int = Proto.read(msg, "version", 0)
	if version != Proto.VERSION:
		_error(id, Proto.ERR_VERSION if version < Proto.VERSION else Proto.ERR_SERVER_OLD)
		return
	var wanted: String = Proto.read(msg, "name", "")
	wanted = wanted.strip_escapes().strip_edges().left(Proto.NAME_LENGTH)
	_names[id] = wanted if wanted != "" else "Игрок %d" % id
	outgoing.emit(id, {"t": "hello"})


## Сначала комнаты, которые ждут игроков, потом идущие игры: их можно смотреть.
func _send_list(id: int) -> void:
	var waiting := []
	var playing := []
	for room: Room in rooms.values():
		if room.settings.public and not room.is_full():
			(waiting if room.match_ == null else playing).append(room.summary())
	outgoing.emit(id, {"t": "rooms", "rooms": (waiting + playing).slice(0, LIST_LIMIT)})


func _create(id: int) -> void:
	if rooms.size() >= MAX_ROOMS:
		_error(id, Proto.ERR_SERVER_FULL)
		return
	var room := Room.new(_new_code())
	room.outgoing.connect(outgoing.emit)
	rooms[room.code] = room
	_enter(id, room)


func _join(id: int, code: String) -> void:
	if not rooms.has(code):
		_error(id, Proto.ERR_NO_ROOM)
	elif rooms[code].is_full():
		_error(id, Proto.ERR_ROOM_FULL)
	else:
		_enter(id, rooms[code])


func _enter(id: int, room: Room) -> void:
	_room_of[id] = room
	room.add_member(id, _names[id])


func _new_code() -> String:
	while true:
		var code := ""
		for i in Proto.CODE_LENGTH:
			code += str(randi_range(0, 9))
		if not rooms.has(code):
			return code
	return ""


func _error(id: int, code: String) -> void:
	outgoing.emit(id, {"t": "error", "code": code})
