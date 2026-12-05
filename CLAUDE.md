# CLAUDE.md — 5:am

Клиентское приложение барбершопа и кофейни 5:am (Москва, 3-я Тверская-Ямская, 7): запись через YCLIENTS, кофейня, мерч, лояльность, уведомления.

## Структура

| Папка | Что | Как проверить |
|---|---|---|
| `ios/` | iOS-приложение, SwiftUI, iOS 17+, только iPhone. Проект описан в `ios/project.yml` (XcodeGen), `.xcodeproj` в git нет | `cd ios && xcodegen generate`, затем ⌘U в Xcode; на GitHub — workflow «iOS — сборка и тесты» |
| `server/` | Node 22, без зависимостей: прослойка к YCLIENTS + сервис уведомлений (APNs) | `cd server && npm test` |
| `prototype/` | HTML-прототип всех экранов — источник правды по дизайну и текстам | Открыть `index.html` в браузере |
| `docs/` | Решения, интеграция YCLIENTS, уведомления, тест-план | — |

## Правила

- Язык интерфейса, комментариев в коде и документации — русский. Тексты интерфейса сверять с `prototype/index.html`.
- Дизайн: премиальный минимализм. Палитра в `ios/FiveAM/Theme.swift`; бордовый `#3A1E21` только на карте лояльности. Шрифт заголовков — SF Pro Expanded Heavy капсом, текста — SF Pro. Не добавлять бейджи, цветные плашки, эмодзи.
- Экраны работают только с протоколами из `Services.swift` (`AuthService`, `BookingService`, `NotificationsService`, `CatalogService`, `PaymentService`). Новые данные — через протокол, с демо-реализацией в `MockBackend` и рабочей в `RemoteBackend`.
- `AppConfig.apiBaseURL == nil` — демо-режим (блок «Для показа» в профиле). С адресом — рабочий сервер.
- Даты и время — по Москве (`Moscow` в `Services.swift`, `Europe/Moscow` на сервере).
- Сервер без сторонних зависимостей: только встроенные модули Node. Типы — TypeScript, который Node запускает без сборки (никаких `enum`, `namespace`, параметров-свойств конструктора; импорты типов через `import type`).
- Всё, что касается YCLIENTS, — только в `server/src/yclients.ts`. Места, не проверенные на живом филиале, помечены `СВЕРИТЬ`.
- Каждое изменение сервера — с тестом в `server/test/` на подставном YCLIENTS/APNs.
- Ключи (YCLIENTS, APNs .p8, ADMIN_TOKEN) — только в переменных окружения сервера. Не коммитить `.env`, `*.p8`, `server/data/`.

## Известные грабли

- Файлы, цели и настройки проекта меняются в `ios/project.yml`, не в Xcode: `.xcodeproj` пересоздаётся.
- Модуль приложения называется `FiveAM` (`@testable import FiveAM`), на экране — «5:am» (`CFBundleDisplayName`).
- Картинки товаров — `ios/FiveAM/Resources/*.jpg`, грузятся через `Bundle.main` (`ProductImage` в `Theme.swift`).
- Язык Swift 5 (`SWIFT_VERSION: 5.0`): переход на строгую многопоточность Swift 6 — отдельной задачей.
- Каждое изменение логики в `AppModel` — с тестом в `ios/FiveAMTests`. Новые кнопки, на которые опираются UI-тесты, — с `accessibilityIdentifier`.
- Широкие картинки в карточках: `Color.clear.overlay { Image… }.clipped()`, иначе фото раздвигает сетку.
- Отступ под плавающим меню задаётся в `TabStack` через `safeAreaInset` — не добавлять ручные отступы на экранах.
- Пуши: нужен платный Apple Developer и `CODE_SIGN_ENTITLEMENTS` в `project.yml`.
- В этой среде нет Xcode — Swift-код проверяется сборкой на GitHub (workflow «iOS — сборка и тесты») или у человека в Xcode.

## Статус

Готово: все экраны, запись/перенос/отмена/мои записи/баланс через сервер → YCLIENTS, сервис уведомлений.
Не сделано: оплата визита и её отметка в YCLIENTS, касса кофейни, баллы за кофе и мерч, удаление аккаунта на сервере, админка барбершопа, Android/RuStore.
Подробнее — `docs/`.
