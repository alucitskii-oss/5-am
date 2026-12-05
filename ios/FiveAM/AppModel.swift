import SwiftUI

/// Состояние приложения. Экраны читают его через @EnvironmentObject.
@MainActor
final class AppModel: ObservableObject {

    // MARK: Сервисы
    private let mockBackend: MockBackend?
    private let mockPayment = MockPayment()
    private let mockCatalog = MockCatalog()
    let auth: AuthService
    let booking: BookingService
    let notifications: NotificationsService
    var catalog: CatalogService { mockCatalog }
    var payment: PaymentService { mockPayment }
    /// Работаем на демо-данных (сервер не указан) — тогда в профиле есть блок «Для показа».
    var isDemo: Bool { mockBackend != nil }

    init() {
        if let url = AppConfig.apiBaseURL {
            let remote = RemoteBackend(baseURL: url)
            auth = remote
            booking = remote
            notifications = remote
            mockBackend = nil
        } else {
            let mock = MockBackend()
            auth = mock
            booking = mock
            notifications = mock
            mockBackend = mock
        }
        if auth.isSignedIn {
            stage = .main
            Task { await refreshAfterLogin() }
        }
    }

    // MARK: Вход
    enum Stage { case splash, onboarding, main }
    @Published var stage: Stage = .splash
    @Published var isReturning = false      // клиент уже был в 5:am (YClients узнал по номеру)
    @Published var phoneDigits = ""         // 10 цифр без +7
    @Published var name = ""
    @Published var birthday = ""
    @Published var authBusy = false

    // MARK: Внешний вид
    @Published var skin: String = UserDefaults.standard.string(forKey: "skin") ?? "dark" {
        didSet { UserDefaults.standard.set(skin, forKey: "skin") }
    }
    var palette: Palette { skin == "light" ? .ivory : .dark }

    // MARK: Навигация
    @Published var tab: Tab = .home
    @Published var paths: [Tab: [Route]] = [:]

    // MARK: Лояльность
    @Published var balance = 300
    var visitsCount: Int { isReturning ? 3 : 0 }
    let visitsToNext = 5

    // MARK: Запись
    @Published var categories: [ServiceCategory] = []
    @Published var barbers: [Barber] = []
    @Published var catalogFailed = false
    @Published var appointment: Appointment?
    @Published var history: [Appointment] = []   // прошлые визиты
    @Published var visitFinished = false         // визит прошёл — можно оплатить в приложении
    @Published var rescheduleFrom: Appointment?
    @Published var wasRescheduled = false
    @Published var draftBarberId = Barber.anyId
    @Published var draftServiceId = "s1"
    @Published var draftDay = 0
    @Published var draftSlot: SlotTime?
    @Published var dayTimes: [SlotTime] = []
    @Published var timesLoading = false
    @Published var timesFailed = false
    @Published var nearestByBarber: [String: [TimeSlot]] = [:]
    @Published var bookingBusy = false
    @Published var slotConflict = false

    // MARK: Корзина
    @Published var cart: [CartLine] = []
    @Published var chairMode = false

    // MARK: Оплата
    @Published var payContext: PayContext?
    @Published var payUsePoints = false
    @Published var payTipIndex = 1
    @Published var payMethod: PayMethod = .sbp
    @Published var payBusy = false
    @Published var lastPayment: PayResult?
    private var orderCounter = 27
    let tipPercents = [0, 5, 10, 15]

    // MARK: Чат и уведомления
    @Published var messages: [ChatMessage] = [
        ChatMessage(mine: false, text: "Здравствуйте! Если есть вопрос по записи или заказу — пишите, ответим.", time: "10:02")
    ]
    @Published var unreadChat = true
    @Published var notify: [String: Bool] = ["visits": true, "coffee": true, "chat": true, "points": true, "promo": false]

    // MARK: Показ ошибок
    @Published var faults = DemoFaults() {
        didSet {
            mockBackend?.faults = faults
            mockPayment.faults = faults
        }
    }
    @Published var toast: String?

    let address = "3-я Тверская-Ямская, 7"
    let addressFull = "3-я Тверская-Ямская ул., 7, Москва"
    let mapURL = URL(string: "https://yandex.ru/maps/213/moscow/house/3_ya_tverskaya_yamskaya_ulitsa_7/Z04Ycw5mTU0OQFtvfXt2cHhjZw==/")!
    let phoneText = "+7 (915) 079-54-64"
    let phoneURL = URL(string: "tel:+79150795464")!

    // MARK: - Навигация

    func path(for tab: Tab) -> Binding<[Route]> {
        Binding(get: { self.paths[tab] ?? [] }, set: { self.paths[tab] = $0 })
    }

    func push(_ route: Route) {
        paths[tab, default: []].append(route)
    }

    func replaceTop(with route: Route) {
        var p = paths[tab] ?? []
        if !p.isEmpty { p.removeLast() }
        p.append(route)
        paths[tab] = p
    }

    func popToRoot() { paths[tab] = [] }

    func open(_ tab: Tab, _ route: Route? = nil) {
        self.tab = tab
        paths[tab] = route.map { [$0] } ?? []
    }

    var isAtRoot: Bool { (paths[tab] ?? []).isEmpty }

    func showToast(_ text: String) {
        withAnimation { toast = text }
        let current = text
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if self.toast == current { withAnimation { self.toast = nil } }
        }
    }

    // MARK: - Вход

    /// «Получить код» на экране телефона. true — код отправлен.
    func requestCode() async -> Bool {
        authBusy = true
        defer { authBusy = false }
        do {
            try await auth.sendCode(phone: "7" + phoneDigits)
            return true
        } catch {
            showToast(error.localizedDescription)
            return false
        }
    }

    /// Проверка кода. Ошибку «неверный код» возвращает наверх, остальные показывает тостом.
    func verifyCode(_ code: String) async throws {
        authBusy = true
        defer { authBusy = false }
        let r = try await auth.verify(phone: "7" + phoneDigits, code: code)
        isReturning = r.name != nil
        if let n = r.name, !n.isEmpty { name = n }
        if isReturning { finishOnboarding() }
    }

    func finishOnboarding() {
        if name.trimmingCharacters(in: .whitespaces).isEmpty { name = "Гость" }
        stage = .main
        tab = .home
        paths = [:]
        let n = name
        Task {
            try? await auth.updateName(n)
            await refreshAfterLogin()
        }
    }

    /// После входа: каталог, записи клиента, баланс.
    func refreshAfterLogin() async {
        await loadCatalog()
        await loadAppointments()
        if let b = try? await booking.loyaltyBalance() { balance = b }
        await loadFeed()
        await PushCenter.shared.registerIfAuthorized()
    }

    func signOut() {
        if let t = PushCenter.shared.token {
            let n = notifications
            Task { try? await n.unregisterDevice(token: t) }   // чтобы пуши не шли на телефон после выхода
        }
        serverFeed = nil
        auth.signOut()
        stage = .onboarding
        phoneDigits = ""
        appointment = nil
        history = []
        visitFinished = false
        cart = []
        paths = [:]
    }

    func deleteAccount() {
        // В рабочей версии: запрос на удаление на сервер (сервер удаляет данные и отвязывает клиента в YCLIENTS).
        signOut()
        name = ""
        birthday = ""
        balance = 0
    }

    // MARK: - Справочники

    var drinks: [Drink] { catalog.drinks() }
    var goods: [Good] { catalog.goods() }

    func service(_ id: String) -> BarberService? {
        categories.flatMap(\.services).first { $0.id == id }
    }

    func barber(_ id: String) -> Barber? { barbers.first { $0.id == id } }

    func loadCatalog() async {
        do {
            let c = try await booking.loadCatalog()
            categories = c.categories
            barbers = c.barbers
            catalogFailed = false
            if service(draftServiceId) == nil, let first = c.categories.first?.services.first {
                draftServiceId = first.id
            }
        } catch {
            catalogFailed = true
        }
    }

    func loadAppointments() async {
        guard let list = try? await booking.myAppointments() else { return }
        let now = Date()
        let upcoming = list.filter { startDate(of: $0) >= now }.sorted { startDate(of: $0) < startDate(of: $1) }
        history = list.filter { startDate(of: $0) < now }.sorted { startDate(of: $0) > startDate(of: $1) }
        if !visitFinished { appointment = upcoming.first }
    }

    var pastVisits: [PastVisit] {
        history.prefix(5).map {
            PastVisit(dateText: dayMonth($0.date), serviceId: $0.serviceId, serviceName: $0.serviceName,
                      barberId: $0.barberId, barberName: $0.barberName, price: $0.price)
        }
    }

    // MARK: - Даты и слоты

    private var moscow: Calendar { Moscow.calendar }

    var days: [Date] {
        let start = moscow.startOfDay(for: Date())
        return (0..<14).compactMap { moscow.date(byAdding: .day, value: $0, to: start) }
    }

    func dayShort(_ i: Int) -> String {
        if i == 0 { return "сегодня" }
        if i == 1 { return "завтра" }
        return weekdayShort(days[i])
    }

    /// «сегодня», «завтра» или «пт 12» для любой даты.
    func dayLabel(_ d: Date) -> String {
        if moscow.isDateInToday(d) { return "сегодня" }
        if moscow.isDateInTomorrow(d) { return "завтра" }
        return "\(weekdayShort(d)) \(dayNumber(d))"
    }

    func dayIndex(of d: Date) -> Int {
        let start = moscow.startOfDay(for: Date())
        let n = moscow.dateComponents([.day], from: start, to: moscow.startOfDay(for: d)).day ?? 0
        return min(max(n, 0), days.count - 1)
    }

    func weekdayShort(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.timeZone = moscow.timeZone
        f.dateFormat = "EEEEEE"
        return f.string(from: d).lowercased()
    }

    func dayNumber(_ d: Date) -> Int { moscow.component(.day, from: d) }

    func longDate(_ d: Date) -> String {
        if moscow.isDateInToday(d) { return "Сегодня, " + dayMonth(d) }
        if moscow.isDateInTomorrow(d) { return "Завтра, " + dayMonth(d) }
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.timeZone = moscow.timeZone
        f.dateFormat = "EEEE, d MMMM"
        let text = f.string(from: d)
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    func dayMonth(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.timeZone = moscow.timeZone
        f.dateFormat = "d MMMM"
        return f.string(from: d)
    }

    /// Начало записи как точная дата (для сортировки «будущие / прошлые»).
    func startDate(of a: Appointment) -> Date {
        if let iso = a.datetime, let d = Moscow.parse(iso) { return d }
        let parts = a.time.split(separator: ":").compactMap { Int($0) }
        return moscow.date(bySettingHour: parts.first ?? 0, minute: parts.count > 1 ? parts[1] : 0, second: 0, of: a.date) ?? a.date
    }

    /// Свободное время на выбранный день для выбранных мастера и услуги.
    func loadTimes() async {
        let key = (draftBarberId, draftServiceId, draftDay)
        timesLoading = true
        timesFailed = false
        do {
            let t = try await booking.freeTimes(barberId: draftBarberId, serviceId: draftServiceId, date: days[draftDay])
            guard key == (draftBarberId, draftServiceId, draftDay) else { return }   // пользователь уже выбрал другое
            dayTimes = t
            if let s = draftSlot, !t.contains(where: { $0.time == s.time }) { draftSlot = nil }
        } catch {
            guard key == (draftBarberId, draftServiceId, draftDay) else { return }
            dayTimes = []
            timesFailed = true
        }
        timesLoading = false
    }

    func loadNearest(for barberId: String) async {
        if let list = try? await booking.nearest(barberId: barberId, serviceId: draftServiceId) {
            nearestByBarber[barberId] = list
        }
    }

    /// Выбор окна из «ближайших» или из листа конфликта.
    func pick(_ s: TimeSlot) {
        draftDay = dayIndex(of: s.date)
        draftSlot = s.slot
    }

    var isOpenNow: Bool {
        let h = moscow.component(.hour, from: Date())
        return h >= 9 && h < 22
    }

    // MARK: - Запись

    /// Мастер для подписи до записи: выбранный или «любой свободный».
    var assignedBarberName: String {
        barber(draftBarberId)?.name ?? "Любой мастер"
    }

    func price(of service: BarberService, barberId: String) -> Int {
        if let p = service.prices[barberId] { return p }
        return (barber(barberId)?.isSenior ?? false) ? service.seniorPrice : service.price
    }

    var draftPrice: Int {
        guard let s = service(draftServiceId) else { return 0 }
        return price(of: s, barberId: draftBarberId)
    }

    func startReschedule() {
        guard let a = appointment else { return }
        rescheduleFrom = a
        draftBarberId = a.barberId.isEmpty ? Barber.anyId : a.barberId
        draftServiceId = a.serviceId
        draftDay = 0
        draftSlot = nil
        open(.barber)
    }

    func repeatVisit(serviceId: String, barberId: String) {
        rescheduleFrom = nil
        draftServiceId = serviceId
        draftBarberId = barber(barberId) == nil ? Barber.anyId : barberId
        draftSlot = nil
        open(.barber)
        showToast("Услуга и мастер как в прошлый раз — выберите время")
    }

    func confirmBooking() async {
        guard let slot = draftSlot, service(draftServiceId) != nil else { return }
        bookingBusy = true
        defer { bookingBusy = false }
        let date = days[draftDay]
        do {
            let a: Appointment
            if let old = rescheduleFrom {
                var moved = try await booking.reschedule(old, date: date, slot: slot)
                if moved.barberId != draftBarberId, let b = barber(draftBarberId) {
                    moved.barberId = b.id
                    moved.barberName = b.name
                }
                a = moved
            } else {
                a = try await booking.book(serviceId: draftServiceId, barberId: draftBarberId, date: date, slot: slot)
            }
            appointment = a
            visitFinished = false
            wasRescheduled = rescheduleFrom != nil
            rescheduleFrom = nil
            draftSlot = nil
            push(.booked)
            Task { await loadTimes() }
        } catch ServiceError.slotTaken {
            draftSlot = nil
            nearestByBarber[draftBarberId] = nil
            await loadNearest(for: draftBarberId)
            await loadTimes()
            slotConflict = true
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func cancelAppointment() {
        guard let a = appointment else { return }
        Task {
            do {
                try await booking.cancel(a)
                appointment = nil
                showToast("Запись отменена")
            } catch {
                showToast(error.localizedDescription)
            }
        }
    }

    // MARK: - Корзина

    func lines(_ kind: ItemKind) -> [CartLine] { cart.filter { $0.kind == kind } }
    func count(_ kind: ItemKind) -> Int { lines(kind).reduce(0) { $0 + $1.qty } }
    func total(_ kind: ItemKind) -> Int { lines(kind).reduce(0) { $0 + $1.qty * $1.unitPrice } }
    func qty(of itemId: String) -> Int { cart.filter { $0.itemId == itemId }.reduce(0) { $0 + $1.qty } }

    func add(kind: ItemKind, itemId: String, name: String, options: [String] = [], unitPrice: Int, qty: Int = 1) {
        if kind == .drink && faults.kassaDown {
            showToast(ServiceError.kassaUnavailable.localizedDescription)
            return
        }
        let line = CartLine(kind: kind, itemId: itemId, name: name, options: options, unitPrice: unitPrice, qty: qty)
        if let i = cart.firstIndex(where: { $0.id == line.id }) {
            cart[i].qty += qty
        } else {
            cart.append(line)
        }
    }

    func removeOne(itemId: String) {
        guard let i = cart.lastIndex(where: { $0.itemId == itemId }) else { return }
        cart[i].qty -= 1
        if cart[i].qty <= 0 { cart.remove(at: i) }
    }

    // MARK: - Оплата

    struct PayTotals {
        let subtotal: Int
        let points: Int
        let tip: Int
        var total: Int { subtotal - points + tip }
        var earned: Int { Int((Double(subtotal - points) * 0.05).rounded()) }
    }

    func payLines(_ ctx: PayContext) -> [CartLine] {
        switch ctx {
        case .coffee, .chair: return lines(.drink)
        case .goods: return lines(.good)
        case .visit:
            guard let a = appointment else { return [] }
            return [CartLine(kind: .good, itemId: "visit", name: a.serviceName,
                             options: [a.barberName], unitPrice: a.price, qty: 1)]
        }
    }

    func totals(_ ctx: PayContext) -> PayTotals {
        let sub = payLines(ctx).reduce(0) { $0 + $1.qty * $1.unitPrice }
        let pts = payUsePoints ? min(balance, Int(Double(sub) * 0.3)) : 0
        let tip = ctx == .visit ? Int((Double(sub) * Double(tipPercents[payTipIndex]) / 1000).rounded()) * 10 : 0
        return PayTotals(subtotal: sub, points: pts, tip: tip)
    }

    func startPay(_ ctx: PayContext) {
        if faults.offline { showToast(ServiceError.offline.localizedDescription); return }
        payContext = ctx
        payUsePoints = false
        payTipIndex = 1
        payMethod = .sbp
        push(.pay(ctx))
    }

    func pay() async {
        guard let ctx = payContext, !payBusy else { return }
        payBusy = true
        defer { payBusy = false }
        let t = totals(ctx)
        do {
            try await payment.pay(amount: t.total, method: payMethod)
            let summary = payLines(ctx).map { $0.name + ($0.qty > 1 ? " × \($0.qty)" : "") }.joined(separator: ", ")
            balance = balance - t.points + t.earned
            lastPayment = PayResult(context: ctx, total: t.total, spentPoints: t.points, earnedPoints: t.earned,
                                    tip: t.tip, orderNumber: orderCounter, summary: summary)
            orderCounter += 1
            switch ctx {
            case .coffee, .chair:
                cart.removeAll { $0.kind == .drink }
                if ctx == .chair { chairMode = false }
            case .goods:
                cart.removeAll { $0.kind == .good }
            case .visit:
                visitFinished = false
                appointment = nil
            }
            replaceTop(with: .paid)
        } catch ServiceError.paymentDeclined {
            replaceTop(with: .payFailed)
        } catch {
            showToast(error.localizedDescription)
        }
    }

    // MARK: - Чат

    func send(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        if faults.offline { showToast("Нет соединения — сообщение не отправлено"); return }
        messages.append(ChatMessage(mine: true, text: t, time: clock()))
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            self.messages.append(ChatMessage(mine: false, text: "Приняли! Администратор ответит в ближайшие минуты.", time: self.clock()))
        }
    }

    /// Текущее время по Москве, «17:14».
    func clock() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.timeZone = moscow.timeZone
        f.dateFormat = "HH:mm"
        return f.string(from: Date())
    }

    // MARK: - Уведомления

    /// Лента с сервера. nil — демо, лента собирается ниже из состояния приложения.
    @Published var serverFeed: [InboxItem]?

    var hasNews: Bool {
        if let serverFeed { return serverFeed.contains { $0.isNew } }
        return appointment != nil || visitFinished || unreadChat
    }

    var inbox: [InboxItem] { serverFeed ?? demoInbox }

    func loadFeed() async {
        guard let f = try? await notifications.feed() else { return }
        serverFeed = f.items
        for (k, v) in f.settings { notify[k] = v }
    }

    func markInboxRead() {
        PushCenter.shared.clearBadge()
        guard serverFeed != nil else { return }
        Task {
            try? await notifications.markRead()
            await loadFeed()
        }
    }

    func setNotify(_ key: String, _ on: Bool) {
        notify[key] = on
        let all = notify
        Task {
            if on { await PushCenter.shared.requestAuthorization() }
            try? await notifications.updateSettings(all)
        }
    }

    /// Разрешение на пуши — спрашиваем после первой записи, когда понятно, зачем они нужны.
    func askPushPermission() {
        Task { await PushCenter.shared.requestAuthorization() }
    }

    func pushTokenReceived(_ token: String) {
        guard auth.isSignedIn else { return }
        let n = notifications
        Task { try? await n.registerDevice(token: token, sandbox: PushCenter.isSandbox) }
    }

    /// Переход по нажатию на пуш или на пункт ленты.
    func openTarget(_ target: String) {
        guard stage == .main else { return }
        switch target {
        case "visits": open(.home, .visits)
        case "pay_visit":
            Task {
                await loadAppointments()
                if appointment == nil, let last = history.first { appointment = last }   // визит уже прошёл
                if appointment != nil {
                    visitFinished = true
                    open(.home)
                    startPay(.visit)
                } else {
                    open(.home, .visits)
                }
            }
        case "chat":
            unreadChat = false
            open(.chat)
        case "loyalty": open(.home, .loyalty)
        case "coffee": open(.coffee)
        case "goods": open(.goods)
        case "barber": open(.barber)
        default: open(.home)
        }
    }

    private var demoInbox: [InboxItem] {
        var items: [InboxItem] = []
        if let a = appointment, !visitFinished {
            items.append(InboxItem(kind: "Запись", time: "через 2 часа", text: "\(a.serviceName) — \(a.barberName), \(a.time). Ждём вас", isNew: true, target: .visits))
        }
        if visitFinished, let a = appointment {
            items.append(InboxItem(kind: "Оплата", time: "сейчас", text: "Визит завершён — оплатить \(Fmt.rub(a.price)) и оставить чаевые", isNew: true, target: .pay(.visit)))
        }
        if unreadChat {
            items.append(InboxItem(kind: "Чат", time: "10 мин назад", text: "Администратор: «Здравствуйте! Если есть вопрос — пишите»", isNew: true, target: .profile))
        }
        items.append(InboxItem(kind: "Баллы", time: "вчера", text: "На карте \(Fmt.number(balance)) баллов — можно оплатить до 30% чека", isNew: false, target: .loyalty))
        if isReturning {
            items.append(InboxItem(kind: "Пора подстричься", time: "2 дня назад", text: "4 недели с визита к Артёму — повторить запись?", isNew: false, target: .visits))
        }
        items.append(InboxItem(kind: "5:am", time: "1 декабря", text: "Новые футболки с терновым венцом — в «Штуках»", isNew: false, target: .profile))
        return items
    }
}
