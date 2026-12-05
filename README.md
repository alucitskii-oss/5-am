# 5:am

Клиентское приложение барбершопа, кофейни и мерча 5:am (Москва):
- запись через YCLIENTS;
- кофейня;
- «Штуки»;
- программа лояльности;
- уведомления.

| Папка | Что |
|---|---|
| [`ios/`](ios/README.md) | iOS-приложение на SwiftUI (Xcode-проект из `project.yml`) |
| [`server/`](server/README.md) | Сервер: прослойка к YCLIENTS и сервис уведомлений |
| [`prototype/`](prototype/index.html) | HTML-прототип всех экранов |
| [`docs/`](docs/) | [Бриф](docs/brief.md) · [Решения](docs/decisions.md) · [YCLIENTS](docs/yclients.md) · [Тестирование](docs/testing.md) |

## Быстрый старт
- **Приложение.** `brew install xcodegen`, затем `cd ios && xcodegen generate` и открыть `FiveAM.xcodeproj` в Xcode. Без адреса сервера приложение работает на демо-данных.
- **Сервер.** Нужен Node 22.18 или новее:
  ```bash
  cd server
  npm test
  cp .env.example .env    # заполнить переменные, затем: npm start
  ```

Правила для работы с кодом через Claude — в [`CLAUDE.md`](CLAUDE.md).
