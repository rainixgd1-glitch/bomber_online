@abstract
class_name TestCase
extends SceneTree
## Основа тестов. Запуск: godot --headless --path . --script tests/<файл>.gd

var _fails := 0


func _initialize() -> void:
	await run()
	print("ИТОГ: ", "OK" if _fails == 0 else "ошибок %d" % _fails)
	quit(mini(_fails, 1))


@abstract func run() -> void


func check(ok: bool, what: String) -> void:
	print("ok   " if ok else "FAIL ", what)
	if not ok:
		_fails += 1


func wait(sec: float) -> void:
	await create_timer(sec).timeout


## Ждёт условия, но не дольше limit секунд.
func wait_for(condition: Callable, limit := 8.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(limit * 1000)
	while not condition.call():
		if Time.get_ticks_msec() > deadline:
			return false
		await process_frame
	return true
