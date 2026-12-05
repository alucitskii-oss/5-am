import Foundation

// Слой данных. Экраны работают только с этими протоколами.
// Реализации:
//   MockBackend    — демо-данные для показа (AppConfig.apiBaseURL == nil)
//   RemoteBackend  — наш сервер (папка server/), который ходит в YCLIENTS
// Остаётся на демо: CatalogService (меню кофейни и штуки) и PaymentService — до выбора кассы и провайдера.

enum ServiceError: LocalizedError {
    case offline, slotTaken, paymentDeclined, kassaUnavailable, badCode, unauthorized, server(String)

    var errorDescription: String? {
        switch self {
        case .offline: return "Нет соединения. Проверьте интернет и попробуйте ещё раз"
        case .slotTaken: return "Это время только что заняли"
        case .paymentDeclined: return "Банк отклонил платёж. Деньги не списаны"
        case .kassaUnavailable: return "Онлайн-заказ временно недоступен"
        case .badCode: return "Неверный код"
        case .unauthorized: return "Нужно войти заново"
        case .server(let m): return m
        }
    }
}

/// Переключатели для показа ошибок клиенту (в профиле → «Для показа»).
struct DemoFaults: Equatable {
    var offline = false
    var paymentDeclined = false
    var slotTaken = false
    var kassaDown = false
}

/// Вход по номеру телефона. В рабочей версии — СМС-код YCLIENTS.
protocol AuthService {
    func sendCode(phone: String) async throws
    func verify(phone: String, code: String) async throws -> AuthResult
    func updateName(_ name: String) async throws
    func signOut()
    var isSignedIn: Bool { get }
}

/// Запись в барбершоп. В рабочей версии — YCLIENTS через наш сервер.
protocol BookingService {
    func loadCatalog() async throws -> BookingCatalog
    /// Свободное время мастера на день. barberId == Barber.anyId — любой мастер.
    func freeTimes(barberId: String, serviceId: String, date: Date) async throws -> [SlotTime]
    func nearest(barberId: String, serviceId: String) async throws -> [TimeSlot]
    func book(serviceId: String, barberId: String, date: Date, slot: SlotTime) async throws -> Appointment
    func reschedule(_ appointment: Appointment, date: Date, slot: SlotTime) async throws -> Appointment
    func cancel(_ appointment: Appointment) async throws
    /// Все записи клиента: и будущие, и прошлые.
    func myAppointments() async throws -> [Appointment]
    /// Баланс карты лояльности; nil — карты нет.
    func loyaltyBalance() async throws -> Int?
}

/// Лента и настройки уведомлений, регистрация устройства для пушей.
struct NotificationFeed {
    let items: [InboxItem]
    let settings: [String: Bool]
}

protocol NotificationsService {
    func registerDevice(token: String, sandbox: Bool) async throws
    func unregisterDevice(token: String) async throws
    /// nil — демо: ленту собирает само приложение.
    func feed() async throws -> NotificationFeed?
    func updateSettings(_ settings: [String: Bool]) async throws
    func markRead() async throws
}

protocol CatalogService {
    func drinks() -> [Drink]
    func optionGroups(for drink: Drink) -> [DrinkOptionGroup]
    func goods() -> [Good]
}

protocol PaymentService {
    func pay(amount: Int, method: PayMethod) async throws
}

/// Московский календарь — им пользуются и экраны, и демо-данные.
enum Moscow {
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Moscow") ?? .current
        c.locale = Locale(identifier: "ru_RU")
        return c
    }()

    static func dayString(_ d: Date) -> String {
        let f = DateFormatter()
        f.calendar = calendar
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = calendar.timeZone
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    static func time(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = calendar.timeZone
        f.dateFormat = "HH:mm"
        return f.string(from: d)
    }

    /// «2026-12-07T10:00:00+03:00» → Date
    static func parse(_ iso: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        if let d = f.date(from: iso) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: iso)
    }
}

// MARK: - Демо-данные

/// Демо-реализация входа и записи.
/// Цены — временно с карточки Chop x Chop на Яндекс Картах (мастер / старший мастер). Заменить на прайс 5:am.
final class MockBackend: AuthService, BookingService, NotificationsService {
    var faults = DemoFaults()
    private var taken: Set<String> = []
    private var records: [Appointment] = []
    private(set) var isSignedIn = false
    private var returning = false

    static let slotTimes = ["09:00", "10:00", "11:00", "12:00", "13:00", "14:00", "15:00",
                            "16:00", "17:00", "18:00", "19:00", "20:00", "21:00"]

    // MARK: Вход

    func sendCode(phone: String) async throws {
        try await Task.sleep(nanoseconds: 300_000_000)
        if faults.offline { throw ServiceError.offline }
    }

    /// Для показа: 0000 — неверный код, 1111 — постоянный клиент, остальные — новый.
    func verify(phone: String, code: String) async throws -> AuthResult {
        try await Task.sleep(nanoseconds: 400_000_000)
        if faults.offline { throw ServiceError.offline }
        if code == "0000" { throw ServiceError.badCode }
        isSignedIn = true
        returning = code == "1111"
        records = returning ? Self.history() : []
        return AuthResult(name: returning ? "Алексей" : nil)
    }

    func updateName(_ name: String) async throws {}

    func signOut() {
        isSignedIn = false
        records = []
    }

    // MARK: Каталог

    func loadCatalog() async throws -> BookingCatalog {
        BookingCatalog(categories: categories(), barbers: barbers())
    }

    func categories() -> [ServiceCategory] {
        [
            ServiceCategory(id: "cuts", title: "Стрижки", services: [
                BarberService(id: "s1", name: "Стрижка", note: nil, price: 3100, seniorPrice: 3500),
                BarberService(id: "s2", name: "Удлинённая стрижка", note: nil, price: 3100, seniorPrice: 3500),
                BarberService(id: "s3", name: "Под машинку", note: "1–2 насадки, мытьё головы", price: 1700, seniorPrice: 1900),
                BarberService(id: "s4", name: "Детская стрижка", note: "От 5 до 12 лет", price: 2500, seniorPrice: 2700)
            ]),
            ServiceCategory(id: "beard", title: "Борода", services: [
                BarberService(id: "s5", name: "Стрижка бороды", note: nil, price: 1700, seniorPrice: 1900)
            ]),
            ServiceCategory(id: "combo", title: "Комплексы", services: [
                BarberService(id: "s6", name: "Стрижка + борода", note: nil, price: 4800, seniorPrice: 5400),
                BarberService(id: "s7", name: "Машинка + борода", note: nil, price: 3400, seniorPrice: 3800)
            ]),
            ServiceCategory(id: "style", title: "Укладка", services: [
                BarberService(id: "s8", name: "Укладка", note: nil, price: 1700, seniorPrice: 1900)
            ])
        ]
    }

    func barbers() -> [Barber] {
        [
            Barber(id: "artem", name: "Артём", isSenior: true, since: "В 5:am с открытия",
                   tags: ["Классика", "Кроп", "Борода"],
                   about: "Классические мужские стрижки и аккуратные бороды. Любит чистые линии и короткие формы."),
            Barber(id: "danya", name: "Даня", isSenior: false, since: "В 5:am второй год",
                   tags: ["Фейд", "Текстура"],
                   about: "Фейды и текстурные стрижки. Подскажет форму, если пришли без фото."),
            Barber(id: "ilya", name: "Илья", isSenior: false, since: "В 5:am первый год",
                   tags: ["Удлинённые", "Укладка"],
                   about: "Удлинённые стрижки и укладка. Объяснит, как укладываться дома."),
            Barber(id: "mark", name: "Марк", isSenior: true, since: "В 5:am с открытия",
                   tags: ["Борода", "Машинка", "Детские"],
                   about: "Бороды любой формы и стрижки под машинку. Спокойно стрижёт детей.")
        ]
    }

    // MARK: Свободное время

    /// Демо-занятость: стабильная для дня, слота и мастера.
    private func isBusy(barberId: String, day: Int, slot: Int) -> Bool {
        if taken.contains("\(barberId)|\(day)|\(slot)") { return true }
        let ids = [Barber.anyId] + barbers().map(\.id)
        let m = ids.firstIndex(of: barberId) ?? 0
        return (day * 7 + slot * 13 + m * 5) % 9 < 4
    }

    private func dayIndex(_ date: Date) -> Int {
        let start = Moscow.calendar.startOfDay(for: Date())
        return Moscow.calendar.dateComponents([.day], from: start, to: Moscow.calendar.startOfDay(for: date)).day ?? 0
    }

    private func isPast(day: Int, slot: Int) -> Bool {
        guard day == 0 else { return day < 0 }
        let hour = Moscow.calendar.component(.hour, from: Date())
        return (Int(Self.slotTimes[slot].prefix(2)) ?? 0) <= hour
    }

    func freeTimes(barberId: String, serviceId: String, date: Date) async throws -> [SlotTime] {
        try await Task.sleep(nanoseconds: 150_000_000)
        if faults.offline { throw ServiceError.offline }
        let day = dayIndex(date)
        return Self.slotTimes.indices
            .filter { !isBusy(barberId: barberId, day: day, slot: $0) && !isPast(day: day, slot: $0) }
            .map { SlotTime(time: Self.slotTimes[$0], datetime: nil) }
    }

    func nearest(barberId: String, serviceId: String) async throws -> [TimeSlot] {
        var out: [TimeSlot] = []
        let start = Moscow.calendar.startOfDay(for: Date())
        for d in 0..<5 {
            guard let date = Moscow.calendar.date(byAdding: .day, value: d, to: start) else { continue }
            for t in try await freeTimes(barberId: barberId, serviceId: serviceId, date: date) {
                out.append(TimeSlot(date: date, slot: t))
                if out.count == 4 { return out }
            }
        }
        return out
    }

    // MARK: Записи

    func book(serviceId: String, barberId: String, date: Date, slot: SlotTime) async throws -> Appointment {
        try await Task.sleep(nanoseconds: 400_000_000)
        if faults.offline { throw ServiceError.offline }
        let key = "\(barberId)|\(dayIndex(date))|\(Self.slotTimes.firstIndex(of: slot.time) ?? -1)"
        if faults.slotTaken && !taken.contains(key) {
            taken.insert(key)
            throw ServiceError.slotTaken
        }
        let all = barbers()
        let barber = all.first { $0.id == barberId }
            ?? all.filter { !$0.isSenior }[(dayIndex(date) + slot.time.count) % 2]
        let service = categories().flatMap(\.services).first { $0.id == serviceId }
        let a = Appointment(id: "demo-\(records.count + 1)", serviceId: serviceId, serviceName: service?.name ?? "",
                            barberId: barber.id, barberName: barber.name, date: date, time: slot.time,
                            price: barber.isSenior ? (service?.seniorPrice ?? 0) : (service?.price ?? 0))
        records.append(a)
        return a
    }

    func reschedule(_ appointment: Appointment, date: Date, slot: SlotTime) async throws -> Appointment {
        try await Task.sleep(nanoseconds: 400_000_000)
        if faults.offline { throw ServiceError.offline }
        var a = appointment
        a.date = date
        a.time = slot.time
        records.removeAll { $0.id == appointment.id }
        records.append(a)
        return a
    }

    func cancel(_ appointment: Appointment) async throws {
        if faults.offline { throw ServiceError.offline }
        records.removeAll { $0.id == appointment.id }
    }

    func myAppointments() async throws -> [Appointment] { records }

    func loyaltyBalance() async throws -> Int? { returning ? 1240 : 300 }

    // MARK: Уведомления (в демо лента собирается в приложении)

    func registerDevice(token: String, sandbox: Bool) async throws {}
    func unregisterDevice(token: String) async throws {}
    func feed() async throws -> NotificationFeed? { nil }
    func updateSettings(_ settings: [String: Bool]) async throws {}
    func markRead() async throws {}

    /// Прошлые визиты постоянного клиента для показа.
    private static func history() -> [Appointment] {
        let cal = Moscow.calendar
        let today = cal.startOfDay(for: Date())
        func ago(_ days: Int) -> Date { cal.date(byAdding: .day, value: -days, to: today) ?? today }
        return [
            Appointment(id: "h1", serviceId: "s6", serviceName: "Стрижка + борода", barberId: "artem", barberName: "Артём", date: ago(28), time: "11:00", price: 5400),
            Appointment(id: "h2", serviceId: "s1", serviceName: "Стрижка", barberId: "artem", barberName: "Артём", date: ago(56), time: "18:00", price: 3500),
            Appointment(id: "h3", serviceId: "s5", serviceName: "Стрижка бороды", barberId: "danya", barberName: "Даня", date: ago(84), time: "10:00", price: 1700)
        ]
    }
}

final class MockCatalog: CatalogService {
    func drinks() -> [Drink] {
        [
            Drink(id: "d1", name: "Эспрессо", ml: 100, price: 180, image: "cup3", note: "Двойной · наша обжарка", isHot: true, withMilk: false),
            Drink(id: "d2", name: "Американо", ml: 340, price: 220, image: "cup5", note: "Эспрессо и горячая вода", isHot: true, withMilk: false),
            Drink(id: "d3", name: "Капучино", ml: 250, price: 280, image: "cup2", note: "Плотная пена", isHot: true, withMilk: true),
            Drink(id: "d4", name: "Флэт уайт", ml: 250, price: 300, image: "cup1", note: "Двойной эспрессо, мало пены", isHot: true, withMilk: true),
            Drink(id: "d5", name: "Раф", ml: 340, price: 340, image: "cup6", note: "Сливки и ваниль", isHot: true, withMilk: true),
            Drink(id: "d6", name: "Фильтр", ml: 340, price: 250, image: "cup4", note: "Зерно недели", isHot: true, withMilk: false),
            Drink(id: "d7", name: "Айс латте", ml: 500, price: 320, image: "iced", note: "Молоко на выбор", isHot: false, withMilk: true),
            Drink(id: "d8", name: "Колд брю", ml: 500, price: 300, image: "iced", note: "16 часов настаивания", isHot: false, withMilk: false)
        ]
    }

    /// Доплаты — примерные, утвердить с кофейней.
    func optionGroups(for d: Drink) -> [DrinkOptionGroup] {
        var groups: [DrinkOptionGroup] = []
        if d.isHot && d.id != "d1" {
            groups.append(DrinkOptionGroup(id: "size", title: "Объём", options: [
                DrinkOption(title: "Стандарт \(d.ml) мл", extra: 0),
                DrinkOption(title: "\(d.ml + 100) мл", extra: 60)
            ]))
        }
        if d.withMilk {
            groups.append(DrinkOptionGroup(id: "milk", title: "Молоко", options: [
                DrinkOption(title: "Обычное", extra: 0), DrinkOption(title: "Овсяное", extra: 60),
                DrinkOption(title: "Миндальное", extra: 60), DrinkOption(title: "Безлактозное", extra: 40)
            ]))
        }
        groups.append(DrinkOptionGroup(id: "syrup", title: "Сироп", options: [
            DrinkOption(title: "Без сиропа", extra: 0), DrinkOption(title: "Ваниль", extra: 40),
            DrinkOption(title: "Карамель", extra: 40), DrinkOption(title: "Солёная карамель", extra: 40)
        ]))
        if d.isHot {
            groups.append(DrinkOptionGroup(id: "strength", title: "Крепость", options: [
                DrinkOption(title: "Как обычно", extra: 0), DrinkOption(title: "+ эспрессо", extra: 70),
                DrinkOption(title: "Без кофеина", extra: 0)
            ]))
        }
        return groups
    }

    func goods() -> [Good] {
        let tees = ["S", "M", "L", "XL", "XXL"]
        return [
            Good(id: "g1", name: "Футболка oversize", spec: "Бордовая · терновый венец", price: 4900, category: .merch,
                 image: "tee1", symbol: "tshirt", sizes: tees, sizeLabel: "Размер", fit: "Оверсайз — берите свой обычный размер",
                 about: "Плотный хлопок 240 г/м². Спереди небольшой логотип, на спине — терновый венец."),
            Good(id: "g2", name: "Футболка oversize", spec: "Кремовая · шипы", price: 4900, category: .merch,
                 image: "tee2", symbol: "tshirt", sizes: tees, sizeLabel: "Размер", fit: "Оверсайз — берите свой обычный размер",
                 about: "Плотный хлопок 240 г/м². Спереди логотип, на спине — вертикальная линия шипов."),
            Good(id: "g3", name: "Кепка 9FIFTY", spec: "Бордовая · Classic logo", price: 3500, category: .merch,
                 image: "cap1", symbol: "crown", sizes: [], sizeLabel: "Размер", fit: "Один размер, регулируется застёжкой",
                 about: "Прямой козырёк, вышивка «5:am» спереди и BARBER COFFEE сзади."),
            Good(id: "g4", name: "Кепка 9FIFTY", spec: "Кремовая · Vertical logo", price: 3500, category: .merch,
                 image: "cap2", symbol: "crown", sizes: [], sizeLabel: "Размер", fit: "Один размер, регулируется застёжкой",
                 about: "Прямой козырёк, вертикальный логотип «5 : am»."),
            Good(id: "g5", name: "Помада для укладки", spec: "Сильная фиксация · 100 мл", price: 1900, category: .care,
                 image: nil, symbol: "circle.circle", sizes: [], sizeLabel: "", fit: nil,
                 about: "Сильная фиксация с матовым финишем. Мастер подскажет, сколько брать на вашу длину."),
            Good(id: "g6", name: "Масло для бороды", spec: "30 мл", price: 1700, category: .care,
                 image: nil, symbol: "drop", sizes: [], sizeLabel: "", fit: nil,
                 about: "Смягчает бороду и кожу под ней. 2–3 капли после душа."),
            Good(id: "g7", name: "Шампунь для волос и бороды", spec: "250 мл", price: 1500, category: .care,
                 image: nil, symbol: "humidity", sizes: [], sizeLabel: "", fit: nil,
                 about: "Мягкий шампунь на каждый день."),
            Good(id: "g8", name: "Кофе в зёрнах", spec: "Эспрессо-бленд · 250 г", price: 1200, category: .merch,
                 image: nil, symbol: "cup.and.saucer", sizes: ["В зёрнах", "Под эспрессо", "Под фильтр"], sizeLabel: "Помол",
                 fit: "Смелем в кофейне перед выдачей", about: "Наш эспрессо-бленд — тот же, что варим в кофейне.")
        ]
    }
}

final class MockPayment: PaymentService {
    var faults = DemoFaults()

    func pay(amount: Int, method: PayMethod) async throws {
        try await Task.sleep(nanoseconds: 1_200_000_000)
        let f = faults
        if f.offline { throw ServiceError.offline }
        if f.paymentDeclined { throw ServiceError.paymentDeclined }
    }
}
