class_name Proto
## Протокол и константы, общие для клиента и сервера.
##
## Сообщение - Dictionary с типом в поле "t", по сети идёт как var_to_bytes().
## Клетка - индекс y * w + x. Позиция - Vector2 в клетках, целое число = центр клетки.
##
## Клиент -> сервер. Это только просьбы, решает всегда сервер:
##   hello    {version, name}      первое сообщение после подключения
##   list     {}                   список публичных комнат
##   create   {}                   создать комнату
##   join     {code}               войти в комнату
##   settings {settings}           изменить настройки (только владелец)
##   start    {}                   начать игру (только владелец)
##   input    {dir: Vector2i}      направление, шлётся при изменении
##   bomb     {}                   поставить бомбу под собой
##   view     {pos}                куда смотрит наблюдатель
##
## Сервер -> клиент, лобби:
##   hello    {}
##   error    {code}               см. ERR_*
##   rooms    {rooms: [{code, owner, players, max_players, w, h, rule}]}
##   room     {code, you, owner, playing, settings, members: [{id, name, kills}], winner}
##
## Сервер -> клиент, матч:
##   match    {w, h, grid, protect, bombs, items}   полный снимок при входе
##   state    {tick, players, mobs, mobs_left}      то, что рядом; массивы [id, x, y, ...]
##   bomb     {cell, owner, fuse}
##   explode  {bombs, flames, walls, burned, items, time}
##   pickup   {id, cell, kind, bombs, range, speed}
##   died     {kind: "player" | "mob", id, by}      by: id игрока, 0 = моб
##   match_end {winner}                             id или 0

const VERSION := 1
const TICK := 1.0 / 30.0

# Клетки карты
const EMPTY := 0
const HARD := 1
const SOFT := 2

# Бонусы
const ITEM_BOMB := 0
const ITEM_RANGE := 1
const ITEM_SPEED := 2

# Правила окончания раунда
const RULE_LAST := "last" ## до последнего выжившего
const RULE_ALL := "all"   ## до смерти всех

# Ошибки
const ERR_VERSION := "version"
const ERR_NO_ROOM := "no_room"
const ERR_ROOM_FULL := "room_full"
const ERR_SERVER_FULL := "server_full"
const ERR_NEED_PLAYERS := "need_players"

const CODE_LENGTH := 5
const NAME_LENGTH := 16
const MIN_SIZE := 11
const MAX_SIZE := 201
const PLAYERS_LIMIT := 20
const VIEW_RADIUS := 22.0 ## в каком радиусе (в клетках) клиент видит объекты

const DIRS: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]


## Размер всегда нечётный, иначе сетка столбов не сойдётся с краем карты.
static func fix_size(v: int) -> int:
	return clampi(v, MIN_SIZE, MAX_SIZE) | 1


## Поле из чужого сообщения. Если типа нет или он другой, вернётся fallback.
static func read(msg: Dictionary, key: String, fallback: Variant) -> Variant:
	var value: Variant = msg.get(key)
	return value if typeof(value) == typeof(fallback) else fallback
