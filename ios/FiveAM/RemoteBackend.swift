import Foundation
import Security

// MARK: - Настройки

enum AppConfig {
    /// Адрес нашего сервера (папка server/). nil — приложение работает на демо-данных.
    /// Пример: URL(string: "https://api.5am.ru")
    static let apiBaseURL: URL? = nil

    /// Запуск из UI-тестов (аргумент -uitest): без анимаций и без заставки.
    static let isUITest = ProcessInfo.processInfo.arguments.contains("-uitest")
}

// MARK: - Запись и вход через наш сервер → YCLIENTS

final class RemoteBackend: AuthService, BookingService, NotificationsService {
    private let api: APIClient
    private var barberCache: [String: Barber] = [:]

    init(baseURL: URL) {
        api = APIClient(baseURL: baseURL)
    }

    var isSignedIn: Bool { api.session != nil }

    // MARK: Вход

    func sendCode(phone: String) async throws {
        let _: OK = try await api.send("POST", "/v1/auth/code", body: ["phone": phone])
    }

    func verify(phone: String, code: String) async throws -> AuthResult {
        struct R: Decodable { let session: String; let name: String? }
        let r: R = try await api.send("POST", "/v1/auth/verify", body: ["phone": phone, "code": code])
        api.session = r.session
        return AuthResult(name: r.name)
    }

    func updateName(_ name: String) async throws {
        let _: OK = try await api.send("PUT", "/v1/me", body: ["name": name])
    }

    func signOut() { api.session = nil }

    // MARK: Каталог

    func loadCatalog() async throws -> BookingCatalog {
        struct R: Decodable {
            struct Cat: Decodable { let id: String; let title: String; let services: [Svc] }
            struct Svc: Decodable { let id: String; let name: String; let note: String?; let priceMin: Int; let priceMax: Int; let prices: [String: Int] }
            struct Staff: Decodable { let id: String; let name: String; let position: String; let about: String; let avatarURL: String? }
            let categories: [Cat]
            let staff: [Staff]
        }
        let r: R = try await api.send("GET", "/v1/catalog")
        let categories = r.categories.map { c in
            ServiceCategory(id: c.id, title: c.title, services: c.services.map {
                BarberService(id: $0.id, name: $0.name, note: $0.note, price: $0.priceMin, seniorPrice: $0.priceMax, prices: $0.prices)
            })
        }
        let barbers = r.staff.map {
            Barber(id: $0.id, name: $0.name, isSenior: $0.position.lowercased().contains("старш"),
                   since: "", tags: [], about: $0.about, position: $0.position,
                   photoURL: $0.avatarURL.flatMap { URL(string: $0) })
        }
        barberCache = Dictionary(uniqueKeysWithValues: barbers.map { ($0.id, $0) })
        return BookingCatalog(categories: categories, barbers: barbers)
    }

    // MARK: Свободное время

    func freeTimes(barberId: String, serviceId: String, date: Date) async throws -> [SlotTime] {
        struct R: Decodable { struct T: Decodable { let time: String; let datetime: String }; let times: [T] }
        let r: R = try await api.send("GET", "/v1/slots", query: [
            "staffId": staffId(barberId), "serviceId": serviceId, "date": Moscow.dayString(date)
        ])
        return r.times.map { SlotTime(time: $0.time, datetime: $0.datetime) }
    }

    func nearest(barberId: String, serviceId: String) async throws -> [TimeSlot] {
        struct R: Decodable { struct S: Decodable { let time: String; let datetime: String }; let slots: [S] }
        let r: R = try await api.send("GET", "/v1/nearest", query: ["staffId": staffId(barberId), "serviceId": serviceId])
        return r.slots.compactMap { s in
            guard let d = Moscow.parse(s.datetime) else { return nil }
            return TimeSlot(date: Moscow.calendar.startOfDay(for: d), slot: SlotTime(time: s.time, datetime: s.datetime))
        }
    }

    // MARK: Записи

    private struct RecordDTO: Decodable {
        let id: String
        let datetime: String
        let serviceId: String?
        let serviceName: String?
        let price: Int?
        let staffId: String?
        let staffName: String?
    }

    private func appointment(_ r: RecordDTO) -> Appointment? {
        guard let d = Moscow.parse(r.datetime) else { return nil }
        return Appointment(id: r.id, datetime: r.datetime, serviceId: r.serviceId ?? "", serviceName: r.serviceName ?? "",
                           barberId: r.staffId ?? "", barberName: r.staffName ?? "",
                           date: Moscow.calendar.startOfDay(for: d), time: Moscow.time(d), price: r.price ?? 0)
    }

    func book(serviceId: String, barberId: String, date: Date, slot: SlotTime) async throws -> Appointment {
        guard let datetime = slot.datetime else { throw ServiceError.server("Нет времени записи") }
        let r: RecordDTO = try await api.send("POST", "/v1/records", body: [
            "serviceId": serviceId, "staffId": staffId(barberId), "datetime": datetime
        ])
        guard let a = appointment(r) else { throw ServiceError.server("Не удалось прочитать запись") }
        return a
    }

    func reschedule(_ appointment: Appointment, date: Date, slot: SlotTime) async throws -> Appointment {
        guard let datetime = slot.datetime else { throw ServiceError.server("Нет времени записи") }
        let _: OK = try await api.send("PUT", "/v1/records/\(appointment.id)", body: ["datetime": datetime])
        var a = appointment
        a.date = Moscow.calendar.startOfDay(for: date)
        a.time = slot.time
        a.datetime = datetime
        return a
    }

    func cancel(_ appointment: Appointment) async throws {
        let _: OK = try await api.send("DELETE", "/v1/records/\(appointment.id)")
    }

    func myAppointments() async throws -> [Appointment] {
        struct R: Decodable { let records: [RecordDTO] }
        let r: R = try await api.send("GET", "/v1/records")
        return r.records.compactMap(appointment)
    }

    func loyaltyBalance() async throws -> Int? {
        struct R: Decodable { struct C: Decodable { let balance: Double }; let cards: [C] }
        let r: R = try await api.send("GET", "/v1/loyalty")
        return r.cards.first.map { Int($0.balance) }
    }

    // MARK: Уведомления

    func registerDevice(token: String, sandbox: Bool) async throws {
        let _: OK = try await api.send("POST", "/v1/devices", body: ["token": token, "env": sandbox ? "sandbox" : "production"])
    }

    func unregisterDevice(token: String) async throws {
        let _: OK = try await api.send("DELETE", "/v1/devices/\(token)")
    }

    func feed() async throws -> NotificationFeed? {
        struct R: Decodable {
            struct Item: Decodable { let id: String; let title: String; let body: String; let target: String; let createdAt: Double; let read: Bool }
            let items: [Item]
            let settings: [String: Bool]
        }
        let r: R = try await api.send("GET", "/v1/notifications")
        let items = r.items.map {
            InboxItem(kind: $0.title, time: Self.ago(Date(timeIntervalSince1970: $0.createdAt / 1000)),
                      text: $0.body, isNew: !$0.read, target: .inbox, action: $0.target)
        }
        return NotificationFeed(items: items, settings: r.settings)
    }

    func updateSettings(_ settings: [String: Bool]) async throws {
        let data = try JSONSerialization.data(withJSONObject: settings)
        let _: OK = try await api.sendRaw("PUT", "/v1/notifications/settings", body: data)
    }

    func markRead() async throws {
        let _: OK = try await api.send("POST", "/v1/notifications/read", body: [:])
    }

    /// «5 мин назад», «вчера», «3 декабря»
    private static func ago(_ d: Date) -> String {
        let s = Date().timeIntervalSince(d)
        if s < 60 { return "сейчас" }
        if s < 3600 { return "\(Int(s / 60)) мин назад" }
        if Moscow.calendar.isDateInToday(d) { return Moscow.time(d) }
        if Moscow.calendar.isDateInYesterday(d) { return "вчера" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.timeZone = Moscow.calendar.timeZone
        f.dateFormat = "d MMMM"
        return f.string(from: d)
    }

    /// «Любой мастер» в YCLIENTS — 0.
    private func staffId(_ barberId: String) -> String { barberId == Barber.anyId ? "0" : barberId }
}

private struct OK: Decodable {}

// MARK: - HTTP

final class APIClient {
    let baseURL: URL
    private let keychainKey = "fiveam.session"

    init(baseURL: URL) { self.baseURL = baseURL }

    /// Сессия нашего сервера. Хранится в связке ключей, а не в UserDefaults.
    var session: String? {
        get { Keychain.read(keychainKey) }
        set {
            if let newValue { Keychain.save(newValue, for: keychainKey) } else { Keychain.delete(keychainKey) }
        }
    }

    func send<T: Decodable>(_ method: String, _ path: String,
                            query: [String: String] = [:], body: [String: String]? = nil) async throws -> T {
        let data = try body.map { try JSONSerialization.data(withJSONObject: $0) }
        return try await sendRaw(method, path, query: query, body: data)
    }

    func sendRaw<T: Decodable>(_ method: String, _ path: String,
                               query: [String: String] = [:], body: Data?) async throws -> T {
        var comps = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        if !query.isEmpty {
            comps?.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = comps?.url else { throw ServiceError.server("Неверный адрес") }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let session { req.setValue("Bearer \(session)", forHTTPHeaderField: "Authorization") }
        req.httpBody = body

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: req)
        } catch {
            throw ServiceError.offline
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw mapError(status: status, data: data) }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw ServiceError.server("Сервер прислал неожиданный ответ")
        }
    }

    private func mapError(status: Int, data: Data) -> ServiceError {
        struct E: Decodable { struct Inner: Decodable { let code: String; let message: String }; let error: Inner }
        let e = try? JSONDecoder().decode(E.self, from: data)
        switch (status, e?.error.code) {
        case (409, _), (_, "slot_taken"): return .slotTaken
        case (_, "bad_code"): return .badCode
        case (401, _):
            session = nil
            return .unauthorized
        default: return .server(e?.error.message ?? "Ошибка сервера (\(status))")
        }
    }
}

// MARK: - Связка ключей

enum Keychain {
    private static func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.fiveam.client",
         kSecAttrAccount as String: key]
    }

    static func save(_ value: String, for key: String) {
        delete(key)
        var q = query(key)
        q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(q as CFDictionary, nil)
    }

    static func read(_ key: String) -> String? {
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(_ key: String) {
        SecItemDelete(query(key) as CFDictionary)
    }
}
