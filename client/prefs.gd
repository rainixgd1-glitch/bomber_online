class_name Prefs
## Настройки игрока, которые сохраняются между запусками.

const PATH := "user://prefs.cfg"
const SECTION := "player"

static var player_name := ""
static var server_url := "" ## пусто = найти сервер автоматически


static func load_all() -> void:
	var file := ConfigFile.new()
	file.load(PATH)
	player_name = file.get_value(SECTION, "name", "Игрок %d" % randi_range(100, 999))
	server_url = file.get_value(SECTION, "server_url", "")


static func save_all() -> void:
	var file := ConfigFile.new()
	file.set_value(SECTION, "name", player_name)
	file.set_value(SECTION, "server_url", server_url)
	file.save(PATH)
