class_name ServerLocator
extends HTTPRequest
## Узнаёт текущий адрес сервера. У бесплатного туннеля он новый при каждом запуске,
## поэтому tools/server.sh записывает его в server.json в отдельной ветке репозитория.

const REPO := "rainixgd1-glitch/bomber_online" ## "владелец/репозиторий" на GitHub
const API := "https://api.github.com/repos/%s/contents/server.json?ref=server-address"


## Адрес wss://... или пустая строка, если сервер выключен.
func locate() -> String:
	if Prefs.server_url != "":
		return Prefs.server_url
	timeout = 10.0
	if REPO == "" or request(API % REPO) != OK:
		return ""
	var response: Array = await request_completed
	if response[1] != 200:
		return ""
	var file: Variant = JSON.parse_string(response[3].get_string_from_utf8())
	if not file is Dictionary:
		return ""
	var content: String = Proto.read(file, "content", "")
	var info: Variant = JSON.parse_string(Marshalls.base64_to_utf8(content.replace("\n", "")))
	return Proto.read(info, "url", "") if info is Dictionary else ""
