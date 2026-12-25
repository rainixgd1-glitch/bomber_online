# bomber_online

Онлайн-бомбермен на Godot 4.8 для браузера, Android и Windows.

Играть в браузере: https://rainixgd1-glitch.github.io/bomber_online/

## С чего читать код

1. `shared/proto.gd`: все сообщения между клиентом и сервером.
2. `server/game_match.gd`: правила одного раунда.
3. `server/room.gd`: комната, её настройки, начало и конец раунда.
4. `server/room_manager.gd`: все комнаты, вход по коду, список публичных.
5. `client/main.gd`: переключение экранов на стороне игрока.

| Папка | Что внутри |
|---|---|
| `shared/` | протокол и константы |
| `server/` | игровая логика и WebSocket-сервер |
| `net/` | способы связи: `LocalTransport` (одиночная игра) и `WsTransport` (онлайн) |
| `client/` | экраны, отрисовка, управление |
| `tests/` | тесты |
| `tools/` | установка и запуск сервера |

Клиент ничего не решает сам: он шлёт просьбы (идти, поставить бомбу), сервер
проверяет их и рассылает результат. В одиночной игре тот же сервер работает внутри клиента.

## Сервер

В Codespaces (Code → Codespaces → Create) или на любом Linux:

    tools/install.sh    # один раз, в Codespaces выполняется сам
    tools/server.sh

Скрипт открывает туннель и записывает его адрес в ветку `server-address`, откуда его
берут клиенты (репозиторий указан в `client/server_locator.gd`). Без туннеля, для проверки
на одном компьютере:

    godot --headless --path . res://server/server.tscn -- --port=8080

и в меню игры указать адрес `ws://127.0.0.1:8080`.

## Тесты

    godot --headless --path . --import
    godot --headless --path . --script tests/test_match.gd

Так же запускаются `test_rooms`, `test_client` и `test_online`.

## Сборки

`.github/workflows/build.yml` на каждый push в `main` собирает APK и Windows-версию
(вкладка Actions → сборка → Artifacts) и выкладывает веб-версию на GitHub Pages.
