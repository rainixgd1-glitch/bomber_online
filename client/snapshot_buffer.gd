class_name SnapshotBuffer
extends RefCounted
## Сглаживает движение: рисует мир чуть в прошлом, между двумя полученными снимками.
## Так неровная доставка пакетов не видна как рывки.

const DELAY := 2.5      ## на сколько тиков отстаём от сервера
const CATCH_UP := 2.0   ## как быстро часы подстраиваются под сервер
const MAX_DRIFT := 15.0 ## при большем расхождении прыгаем сразу


class Snapshot:
	var tick: int
	var players: Dictionary[int, Vector2]
	var mobs: Dictionary[int, Vector2]


var _snapshots: Array[Snapshot] = []
var _clock := 0.0 ## в тиках сервера


func push(state: Dictionary) -> void:
	var s := Snapshot.new()
	s.tick = state.tick
	s.players = _unpack(state.players)
	s.mobs = _unpack(state.mobs)
	_snapshots.append(s)


func advance(delta: float) -> void:
	if _snapshots.is_empty():
		return
	_clock += delta / Proto.TICK
	var drift := _snapshots[-1].tick - DELAY - _clock
	if absf(drift) > MAX_DRIFT:
		_clock += drift
	else:
		_clock += drift * minf(delta * CATCH_UP, 1.0)
	while _snapshots.size() > 2 and _snapshots[1].tick <= _clock:
		_snapshots.pop_front()


func players() -> Dictionary[int, Vector2]:
	return _blend(func(s: Snapshot) -> Dictionary[int, Vector2]: return s.players)


func mobs() -> Dictionary[int, Vector2]:
	return _blend(func(s: Snapshot) -> Dictionary[int, Vector2]: return s.mobs)


func _blend(pick: Callable) -> Dictionary[int, Vector2]:
	var result: Dictionary[int, Vector2] = {}
	if _snapshots.is_empty():
		return result
	var a := _snapshots[0]
	var b := _snapshots[mini(1, _snapshots.size() - 1)]
	var weight := clampf((_clock - a.tick) / maxf(b.tick - a.tick, 1.0), 0.0, 1.0)
	var from: Dictionary[int, Vector2] = pick.call(a)
	var to: Dictionary[int, Vector2] = pick.call(b)
	for id in to:
		result[id] = from.get(id, to[id]).lerp(to[id], weight)
	return result


func _unpack(data: PackedFloat32Array) -> Dictionary[int, Vector2]:
	var result: Dictionary[int, Vector2] = {}
	for i in range(0, data.size(), 3):
		result[int(data[i])] = Vector2(data[i + 1], data[i + 2])
	return result
