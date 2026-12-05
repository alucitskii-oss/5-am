import Foundation

// MARK: - Барбершоп

struct ServiceCategory: Identifiable, Hashable {
    let id: String
    let title: String
    let services: [BarberService]
}

struct BarberService: Identifiable, Hashable {
    let id: String
    let name: String
    let note: String?
    let price: Int          // мастер (в YCLIENTS — минимальная цена)
    let seniorPrice: Int    // старший мастер (в YCLIENTS — максимальная цена)
    var prices: [String: Int] = [:]   // точная цена по id мастера, если YCLIENTS её отдал
}

struct Barber: Identifiable, Hashable {
    let id: String
    let name: String
    let isSenior: Bool
    let since: String
    let tags: [String]
    let about: String
    var position: String = ""     // должность из YCLIENTS
    var photoURL: URL? = nil

    var levelTitle: String { position.isEmpty ? (isSenior ? "Старший мастер" : "Мастер") : position }
    static let anyId = "any"
}

/// Свободное время на конкретный день.
struct SlotTime: Hashable {
    let time: String          // «10:00»
    let datetime: String?     // как пришло из YCLIENTS, с часовым поясом; передаём обратно при записи
}

/// Окно в другой день (ближайшие окна мастера, конфликт записи).
struct TimeSlot: Hashable {
    let date: Date
    let slot: SlotTime
}

struct BookingCatalog {
    var categories: [ServiceCategory]
    var barbers: [Barber]
}

struct AuthResult {
    let name: String?        // YCLIENTS знает клиента — значит, он уже был в 5:am
}

struct Appointment: Hashable {
    var id: String = ""      // номер записи в YCLIENTS
    var datetime: String? = nil
    var serviceId: String
    var serviceName: String
    var barberId: String
    var barberName: String
    var date: Date
    var time: String
    var price: Int
}

struct PastVisit: Identifiable, Hashable {
    let id = UUID()
    let dateText: String
    let serviceId: String
    let serviceName: String
    let barberId: String
    let barberName: String
    let price: Int
}

// MARK: - Кофейня и штуки

enum ItemKind: Hashable { case drink, good }

struct Drink: Identifiable, Hashable {
    let id: String
    let name: String
    let ml: Int
    let price: Int
    let image: String
    let note: String
    let isHot: Bool
    let withMilk: Bool
}

struct DrinkOption: Hashable {
    let title: String
    let extra: Int
}

struct DrinkOptionGroup: Identifiable, Hashable {
    let id: String
    let title: String
    let options: [DrinkOption]
}

struct Good: Identifiable, Hashable {
    enum Category: String, CaseIterable { case merch = "Мерч", care = "Уход" }
    let id: String
    let name: String
    let spec: String
    let price: Int
    let category: Category
    let image: String?      // рендер из брендбука, если есть
    let symbol: String      // SF Symbol-заглушка, если рендера нет
    let sizes: [String]     // пусто — без выбора
    let sizeLabel: String
    let fit: String?
    let about: String
}

struct CartLine: Identifiable, Hashable {
    var id: String { itemId + "|" + options.joined(separator: "·") }
    let kind: ItemKind
    let itemId: String
    let name: String
    let options: [String]
    let unitPrice: Int
    var qty: Int
}

// MARK: - Оплата

enum PayContext: Hashable {
    case coffee, chair, goods, visit

    var title: String {
        switch self {
        case .coffee: return "Кофейня"
        case .chair: return "Кофе к креслу"
        case .goods: return "Штуки"
        case .visit: return "Визит"
        }
    }
}

enum PayMethod: String, CaseIterable { case sbp, card }

struct PayResult: Hashable {
    let context: PayContext
    let total: Int
    let spentPoints: Int
    let earnedPoints: Int
    let tip: Int
    let orderNumber: Int
    let summary: String
    var rating: Int = 0
}

// MARK: - Чат и уведомления

struct ChatMessage: Identifiable, Hashable {
    let id = UUID()
    let mine: Bool
    let text: String
    let time: String
}

struct InboxItem: Identifiable, Hashable {
    let id = UUID()
    let kind: String
    let time: String
    let text: String
    let isNew: Bool
    let target: Route
    var action: String = ""   // куда вести по нажатию для уведомлений с сервера: visits, pay_visit, chat…
}

// MARK: - Маршруты

enum Tab: Hashable, CaseIterable {
    case home, barber, coffee, goods, chat

    var title: String {
        switch self {
        case .home: return "Главная"
        case .barber: return "Барбершоп"
        case .coffee: return "Кофейня"
        case .goods: return "Штуки"
        case .chat: return "Чат"
        }
    }

    var symbol: String {
        switch self {
        case .home: return "house"
        case .barber: return "scissors"
        case .coffee: return "cup.and.saucer"
        case .goods: return "bag"
        case .chat: return "bubble.left"
        }
    }
}

enum Route: Hashable {
    case loyalty, profile, visits, place, inbox, policy, deleteAccount, deleted
    case master(String)
    case drink(String)
    case product(String)
    case booked
    case pay(PayContext)
    case paid
    case payFailed
}
