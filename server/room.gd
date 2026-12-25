class_name Room
extends RefCounted
## Комната: участники, настройки и текущий раунд.
## Пока match_ == null, комната в лобби и ждёт, когда владелец начнёт игру.

signal outgoing(peer_id: int, msg: Dictionary)

const END_DELAY := 4.0 ## сколько показывать итог раунда перед возвратом в лобби


class Member:
	var id: int
	var name: String
	var kills := 0           ## за прошлый раунд
	var view := Vector2.ZERO ## центр обзора в клетках


var code: String
var owner_id := 0
var members: Dictionary[int, Member] = {} ## в порядке входа
var settings := {
	"public": false,
	"w": 31,
	"h": 31,
	"max_players": 8,
	"rule": Proto.RULE_LAST,
	"mobs": [2, 1, 1, 1, 1, 1, 1], ## уровни видов мобов, порядок как в Proto
}
var match_: GameMatch
var _winner_name := ""
var _back_to_lobby_in := -1.0 ## отрицательное = раунд ещё идёт


func _init(room_code: String) -> void:
	code = room_code


# --- Участники ---

func is_full() -> bool:
	return members.size() >= int(settings.max_players)


func add_member(id: int, member_name: String) -> void:
	var m := Member.new()
	m.id = id
	m.name = member_name
	members[id] = m
	if owner_id == 0:
		owner_id = id
	_broadcast_info()
	if match_ != null: # опоздавший смотрит раунд как наблюдатель
		m.view = Vector2(match_.w, match_.h) / 2.0
		outgoing.emit(id, match_.snapshot())


func remove_member(id: int) -> void:
	members.erase(id)
	if match_ != null:
		match_.remove_player(id)
	if owner_id == id:
		owner_id = members.keys()[0] if not members.is_empty() else 0
	_broadcast_info()


# --- Сообщения участников ---

func handle(id: int, msg: Dictionary) -> void:
	match msg.t:
		"settings":
			if id == owner_id and match_ == null:
				_change_settings(Proto.read(msg, "settings", {}))
		"start":
			if id == owner_id and match_ == null:
				_start()
		"input":
			if match_ != null:
				match_.set_input(id, Proto.read(msg, "dir", Vector2i.ZERO))
		"bomb":
			if match_ != null:
				match_.place_bomb(id)
		"block":
			if match_ != null:
				match_.place_block(id)
		"shield":
			if match_ != null:
				match_.use_shield(id)
		"view":
			var pos: Vector2 = Proto.read(msg, "pos", Vector2.ZERO)
			if pos.is_finite():
				members[id].view = pos


func _change_settings(wanted: Dictionary) -> void:
	var s := settings
	s.public = Proto.read(wanted, "public", s.public)
	s.w = Proto.fix_size(Proto.read(wanted, "w", s.w))
	s.h = Proto.fix_size(Proto.read(wanted, "h", s.h))
	s.max_players = clampi(Proto.read(wanted, "max_players", s.max_players), members.size(), Proto.PLAYERS_LIMIT)
	var rule: String = Proto.read(wanted, "rule", s.rule)
	if rule in [Proto.RULE_LAST, Proto.RULE_ALL]:
		s.rule = rule
	var levels: Array = Proto.read(wanted, "mobs", s.mobs)
	if levels.size() == Proto.MOB_KINDS and levels.all(func(v: Variant) -> bool: return v is int):
		s.mobs = levels.map(func(v: int) -> int: return clampi(v, 0, Proto.MOB_LEVEL_MAX))
	_broadcast_info()


# --- Раунд ---

func tick(dt: float) -> void:
	if match_ == null:
		return
	match_.tick(dt)
	for m: Member in members.values():
		if match_.is_alive(m.id):
			m.view = match_.players[m.id].pos
		outgoing.emit(m.id, match_.state_near(m.view))
	if _back_to_lobby_in < 0.0:
		if _is_round_over():
			_finish()
	else:
		_back_to_lobby_in -= dt
		if _back_to_lobby_in <= 0.0:
			match_ = null
			_broadcast_info()


func _start() -> void:
	if settings.rule == Proto.RULE_LAST and members.size() < 2:
		outgoing.emit(owner_id, {"t": "error", "code": Proto.ERR_NEED_PLAYERS})
		return
	_back_to_lobby_in = -1.0
	_winner_name = ""
	match_ = GameMatch.new(settings.w, settings.h, members.keys(), settings.mobs)
	match_.event.connect(_broadcast)
	_broadcast_info()
	_broadcast(match_.snapshot())


func _is_round_over() -> bool:
	var alive := match_.alive_ids().size()
	return alive == 0 or (alive == 1 and settings.rule == Proto.RULE_LAST)


func _finish() -> void:
	_back_to_lobby_in = END_DELAY
	var alive := match_.alive_ids()
	var winner: int = alive[0] if alive.size() == 1 else 0
	if winner != 0:
		_winner_name = members[winner].name
	for m: Member in members.values():
		m.kills = match_.players[m.id].kills if match_.players.has(m.id) else 0
	_broadcast({"t": "match_end", "winner": winner})


# --- Рассылка ---

func _broadcast(msg: Dictionary) -> void:
	for id in members:
		outgoing.emit(id, msg)


func _broadcast_info() -> void:
	var list := []
	for m: Member in members.values():
		list.append({"id": m.id, "name": m.name, "kills": m.kills})
	for id in members:
		outgoing.emit(id, {"t": "room", "code": code, "you": id, "owner": owner_id,
			"playing": match_ != null, "settings": settings, "members": list, "winner": _winner_name})


## Строка для списка публичных комнат.
func summary() -> Dictionary:
	return {"code": code, "owner": members[owner_id].name, "players": members.size(),
		"max_players": settings.max_players, "w": settings.w, "h": settings.h,
		"rule": settings.rule, "playing": match_ != null}
