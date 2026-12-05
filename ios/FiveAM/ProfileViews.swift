import SwiftUI

// MARK: - Профиль

struct ProfileView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                BackButton()
                HStack(spacing: 16) {
                    AvatarCircle(size: 72)
                        .accessibilityLabel("Фото профиля не добавлено")
                    VStack(alignment: .leading, spacing: 4) {
                        Title(text: model.name.isEmpty ? "Гость" : model.name)
                        Caption(text: "+7 \(PhoneFormat.pretty(model.phoneDigits.isEmpty ? "9161234567" : model.phoneDigits))")
                    }
                }
                .padding(.top, 24)

                VStack(spacing: 0) {
                    link("Статус и баллы", "«Ранний» · 5% баллами", .loyalty)
                    Row("Тема") {
                        HStack(spacing: 6) {
                            Pill(title: "Тёмная", selected: model.skin == "dark", height: 36) { model.skin = "dark" }
                            Pill(title: "Светлая", selected: model.skin == "light", height: 36) { model.skin = "light" }
                        }
                    }
                    Row("День рождения", subtitle: model.birthday.isEmpty ? "Не указан" : model.birthday)
                    link("Мои записи", visitsSubtitle, .visits)
                    link("Уведомления", "Что присылать", .inbox)
                    link("Адрес и контакты", "\(model.address) · 9:00–22:00", .place)
                    link("Политика конфиденциальности", nil, .policy)
                }
                .padding(.top, 36)

                if model.isDemo { DemoControls().padding(.top, 36) }

                VStack(spacing: 2) {
                    Button("Выйти") { model.signOut() }
                        .buttonStyle(PrimaryButton(kind: .ghost))
                        .foregroundStyle(p.ink)
                    Button { model.push(.deleteAccount) } label: {
                        Text("Удалить аккаунт").font(.ui(14)).foregroundStyle(p.err).frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 32)
                .padding(.bottom, 24)
            }
            .padding(.horizontal, 24)
        }
        .scrollIndicators(.hidden)
        .screen()
    }

    private var visitsSubtitle: String {
        guard let a = model.appointment else { return "Предстоящие и прошлые визиты" }
        return "\(model.longDate(a.date)), \(a.time)"
    }

    private func link(_ title: String, _ sub: String?, _ route: Route) -> some View {
        Button { model.push(route) } label: {
            Row(title, subtitle: sub) { Chevron() }
        }
        .buttonStyle(.plain)
    }
}

/// Переключатели для демонстрации клиенту: ошибки и сценарии.
/// В рабочей сборке этот блок убрать.
struct DemoControls: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Caption(text: "Для показа · уберём в рабочей версии").padding(.bottom, 4)
            toggle("Постоянный клиент", "Баллы, история и частые заказы", $model.isReturning)
            toggle("Визит завершён", "На главной появится оплата визита", Binding(
                get: { model.visitFinished && model.appointment != nil },
                set: { on in
                    if on && model.appointment == nil {
                        let s = model.service("s6")
                        model.appointment = Appointment(serviceId: "s6", serviceName: s?.name ?? "Стрижка + борода",
                                                        barberId: "artem", barberName: "Артём", date: model.days[0],
                                                        time: "10:00", price: s?.seniorPrice ?? 5400)
                    }
                    model.visitFinished = on
                }
            ))
            toggle("Нет интернета", "Запись, оплата и чат покажут ошибку", $model.faults.offline)
            toggle("Банк отклонит оплату", "Экран «Оплата не прошла»", $model.faults.paymentDeclined)
            toggle("Время займут", "Конфликт при записи", $model.faults.slotTaken)
            toggle("Касса кофейни недоступна", "Онлайн-заказ кофе отключится", $model.faults.kassaDown)
        }
    }

    private func toggle(_ title: String, _ sub: String, _ value: Binding<Bool>) -> some View {
        VStack(spacing: 0) {
            Hairline()
            Toggle(isOn: value) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.ui(16))
                    Text(sub).font(.ui(13)).foregroundStyle(p.muted)
                }
            }
            .tint(p.ink)
            .padding(.vertical, 14)
        }
    }
}

// MARK: - Мои записи

struct VisitsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                BackButton()
                Title(text: "Мои записи").padding(.top, 20)
                Caption(text: "Предстоящие").padding(.top, 20).padding(.bottom, 10)

                if let a = model.appointment {
                    VStack(alignment: .leading, spacing: 4) {
                        Caption(text: model.longDate(a.date))
                        Text(a.time).font(.display(36)).monospacedDigit()
                        Text("\(a.serviceName) — \(a.barberName)").font(.ui(16))
                        Caption(text: Fmt.rub(a.price))
                        HStack(spacing: 24) {
                            UnderlineLink(title: "Перенести") { model.startReschedule() }
                            UnderlineLink(title: "Отменить") { model.cancelAppointment() }
                        }
                        .padding(.top, 6)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 18)
                    .background(p.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                } else {
                    Button { model.open(.barber) } label: {
                        Row("Записей нет", subtitle: "Ближайшее свободное время — в разделе «Барбершоп»") {
                            Text("Записаться →").font(.ui(14))
                        }
                    }
                    .buttonStyle(.plain)
                }

                if !model.pastVisits.isEmpty {
                    Caption(text: "Прошлые визиты").padding(.top, 32).padding(.bottom, 4)
                    ForEach(model.pastVisits) { v in
                        Row(v.serviceName, subtitle: "\(v.dateText) · \(v.barberName) · \(Fmt.rub(v.price))") {
                            Pill(title: "Повторить", selected: false, height: 36) {
                                model.repeatVisit(serviceId: v.serviceId, barberId: v.barberId)
                            }
                        }
                    }
                } else {
                    Caption(text: "Здесь появятся прошлые визиты — их можно будет повторить в одно касание.")
                        .padding(.top, 32)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 40)
        }
        .screen()
        .task { await model.loadAppointments() }
        .refreshable { await model.loadAppointments() }
    }
}

// MARK: - Адрес и контакты

struct PlaceView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                MapSketch()
                    .frame(height: 300)
                    .overlay(alignment: .topLeading) { FloatingBack().padding(.leading, 20).padding(.top, 56) }
                    .overlay(alignment: .bottomTrailing) {
                        Text("схема · в рабочей версии — карта").font(.ui(11)).foregroundStyle(p.dim)
                            .padding(.trailing, 16).padding(.bottom, 12)
                    }

                VStack(alignment: .leading, spacing: 0) {
                    Title(text: model.address)
                    HStack(spacing: 4) {
                        Text("Москва ·")
                        Link("открыть в Яндекс Картах", destination: model.mapURL).underline()
                    }
                    .font(.ui(14))
                    .foregroundStyle(p.muted)
                    .padding(.top, 4)
                    HStack(spacing: 6) {
                        Circle().fill(model.isOpenNow ? p.ink : p.dim).frame(width: 6, height: 6)
                        Text(model.isOpenNow ? "Открыто · до 22:00" : "Закрыто · откроемся в 9:00")
                    }
                    .font(.ui(14))
                    .foregroundStyle(p.muted)
                    .padding(.top, 8)

                    HStack(spacing: 10) {
                        Button("Маршрут") { openURL(model.mapURL) }.buttonStyle(PrimaryButton())
                        Button("Позвонить") { openURL(model.phoneURL) }.buttonStyle(PrimaryButton(kind: .soft))
                    }
                    .padding(.top, 22)

                    Caption(text: "Часы работы").padding(.top, 28).padding(.bottom, 4)
                    Row("Ежедневно") { Text("9:00–22:00").monospacedDigit() }

                    Caption(text: "Контакты").padding(.top, 28).padding(.bottom, 4)
                    Button { openURL(model.phoneURL) } label: {
                        Row("Телефон", subtitle: model.phoneText) { Chevron() }
                    }
                    .buttonStyle(.plain)
                    Button { model.open(.chat) } label: {
                        Row("Написать администратору", subtitle: "Ответим в чате приложения") { Chevron() }
                    }
                    .buttonStyle(.plain)

                    Caption(text: "Как найти").padding(.top, 28)
                    Text("[Описание входа: с какой стороны дома, вывеска, ориентиры. Барбершоп и кофейня — в одном зале.]")
                        .font(.ui(15)).lineSpacing(4).padding(.top, 8)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 28)
                .padding(.top, 24)
                .padding(.bottom, 40)
            }
        }
        .ignoresSafeArea(edges: .top)
        .screen()
    }
}

/// Условная схема квартала с меткой 5:am (до подключения настоящей карты).
struct MapSketch: View {
    @Environment(\.palette) private var p

    var body: some View {
        Canvas { ctx, size in
            let sx = size.width / 390, sy = size.height / 300
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * sx, y: y * sy) }
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(p.surface))

            var big = Path()
            big.move(to: pt(-10, 210)); big.addLine(to: pt(400, 150))
            big.move(to: pt(120, -10)); big.addLine(to: pt(170, 310))
            big.move(to: pt(-10, 70)); big.addLine(to: pt(400, 40))
            big.move(to: pt(290, -10)); big.addLine(to: pt(250, 310))
            ctx.stroke(big, with: .color(p.line), style: StrokeStyle(lineWidth: 14, lineCap: .round))

            var small = Path()
            small.move(to: pt(-10, 120)); small.addLine(to: pt(120, 100))
            small.move(to: pt(175, 92)); small.addLine(to: pt(400, 70))
            small.move(to: pt(60, -10)); small.addLine(to: pt(80, 310))
            small.move(to: pt(200, 160)); small.addLine(to: pt(400, 260))
            small.move(to: pt(-10, 270)); small.addLine(to: pt(140, 240))
            ctx.stroke(small, with: .color(p.stroke), style: StrokeStyle(lineWidth: 5, lineCap: .round))

            for r in [CGRect(x: 190, y: 180, width: 46, height: 34), CGRect(x: 90, y: 140, width: 40, height: 44),
                      CGRect(x: 300, y: 90, width: 60, height: 40), CGRect(x: 20, y: 20, width: 70, height: 36)] {
                let rr = CGRect(x: r.minX * sx, y: r.minY * sy, width: r.width * sx, height: r.height * sy)
                ctx.fill(Path(roundedRect: rr, cornerRadius: 4), with: .color(p.bg.opacity(0.55)))
            }

            let c = pt(176, 118)
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 34, y: c.y - 34, width: 68, height: 68)), with: .color(p.ink.opacity(0.12)))
            let pin = Path(ellipseIn: CGRect(x: c.x - 20, y: c.y - 20, width: 40, height: 40))
            ctx.fill(pin, with: .color(Brand.bordeaux))
            ctx.stroke(pin, with: .color(Brand.beige), lineWidth: 2)
            ctx.draw(Text("5:am").font(.system(size: 12, weight: .bold)).foregroundColor(Brand.beige), at: c)
        }
        .accessibilityLabel("Схема: 5:am на 3-й Тверской-Ямской, 7")
    }
}

// MARK: - Уведомления

struct InboxView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p

    private let settings: [(String, String, String)] = [
        ("visits", "Записи", "Напоминание за 2 часа, переносы"),
        ("coffee", "Кофе к креслу", "Когда несут кофе"),
        ("chat", "Чат", "Ответы администратора"),
        ("points", "Баллы", "Начисления и сгорание"),
        ("promo", "Новости и акции", "Дропы мерча, события — не чаще раза в неделю")
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                BackButton()
                Title(text: "Уведомления").padding(.top, 20)

                VStack(spacing: 0) {
                    ForEach(model.inbox) { item in
                        Button { open(item) } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Hairline()
                                HStack {
                                    if item.isNew { Circle().fill(p.ink).frame(width: 6, height: 6) }
                                    Text(item.kind)
                                    Spacer()
                                    Text(item.time)
                                }
                                .font(.ui(12))
                                .foregroundStyle(p.muted)
                                .padding(.top, 16)
                                Text(item.text)
                                    .font(.ui(15))
                                    .foregroundStyle(item.isNew ? p.ink : p.muted)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.bottom, 16)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 20)

                Caption(text: "Что присылать").padding(.top, 36).padding(.bottom, 4)
                ForEach(settings.indices, id: \.self) { i in
                    let key = settings[i].0, title = settings[i].1, sub = settings[i].2
                    VStack(spacing: 0) {
                        Hairline()
                        Toggle(isOn: Binding(get: { model.notify[key] ?? false }, set: { model.setNotify(key, $0) })) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(title).font(.ui(16))
                                Text(sub).font(.ui(13)).foregroundStyle(p.muted)
                            }
                        }
                        .tint(p.ink)
                        .padding(.vertical, 14)
                    }
                }
                Text("Если уведомления выключены в настройках телефона, приложение подскажет, как их включить.")
                    .font(.ui(12)).foregroundStyle(p.muted).padding(.top, 16)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 40)
        }
        .screen()
        .task { await model.loadFeed() }
        .refreshable { await model.loadFeed() }
        .onDisappear { model.markInboxRead() }
    }

    private func open(_ item: InboxItem) {
        if !item.action.isEmpty {
            model.openTarget(item.action)
            return
        }
        switch item.kind {
        case "Чат":
            model.unreadChat = false
            model.open(.chat)
        case "Оплата":
            model.startPay(.visit)
        case "Пора подстричься":
            if let v = model.pastVisits.first { model.repeatVisit(serviceId: v.serviceId, barberId: v.barberId) }
        case "5:am":
            model.open(.goods)
        default:
            model.push(item.target)
        }
    }
}

// MARK: - Политика конфиденциальности

struct PolicyText: View {
    @Environment(\.palette) private var p

    private let sections: [(String, String)] = [
        ("1. Кто обрабатывает данные", "Оператор — [ООО/ИП «…»], ИНН [ ], адрес [ ], барбершоп и кофейня 5:am, 3-я Тверская-Ямская ул., 7, Москва. Обработка ведётся по Федеральному закону № 152-ФЗ «О персональных данных»."),
        ("2. Какие данные мы собираем", "Номер телефона, имя, дата рождения (по желанию), история записей, заказов и оплат, баллы программы лояльности, переписка в чате с администратором, технические данные устройства для уведомлений."),
        ("3. Зачем", "Чтобы вы могли войти в приложение, записываться к мастеру, заказывать кофе и товары, получать и тратить баллы, напоминания о записи и ответы администратора. Рекламные рассылки — только с вашего отдельного согласия."),
        ("4. Кому передаём", "Сервису онлайн-записи [YClients], платёжному провайдеру [ ] для оплаты и чеков, сервису уведомлений. Только в объёме, нужном для работы функции."),
        ("5. Где и сколько храним", "На серверах в России. Пока у вас есть аккаунт и [ ] после его удаления, если иной срок не требует закон — например, для бухгалтерских документов."),
        ("6. Ваши права", "Узнать, какие данные у нас есть, исправить их, отозвать согласие и удалить аккаунт — в профиле приложения или письмом на [почта]. Ответим в сроки, установленные законом."),
        ("7. Контакты", "[почта], [телефон]. Дата редакции: [ ].")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Title(text: "Политика конфиденциальности")
            WarningBox(title: "Черновик для юриста",
                       text: "Текст-шаблон. Реквизиты в квадратных скобках заполнит клиент, финальную редакцию согласует юрист.",
                       tone: p.stroke)
                .padding(.top, 16)
            ForEach(sections.indices, id: \.self) { i in
                let title = sections[i].0, text = sections[i].1
                Text(title).font(.ui(16, .semibold)).padding(.top, 24)
                Text(text).font(.ui(15)).foregroundStyle(p.muted).lineSpacing(4).padding(.top, 8)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct PolicyView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                BackButton()
                PolicyText().padding(.top, 20)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 40)
        }
        .screen()
    }
}

struct PolicySheet: View {
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Spacer()
                    Button("Готово") { dismiss() }.font(.ui(16, .medium)).buttonStyle(.plain)
                }
                PolicyText().padding(.top, 8)
            }
            .padding(24)
        }
        .foregroundStyle(p.ink)
        .presentationBackground(p.bg)
    }
}

// MARK: - Удаление аккаунта

struct DeleteAccountView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State private var agreed = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                BackButton()
                Title(text: "Удалить аккаунт?").padding(.top, 20)
                Caption(text: "Это нельзя отменить. Вот что произойдёт:", size: 15).padding(.top, 10)

                VStack(spacing: 0) {
                    Row("Баллы сгорят", subtitle: "Сейчас на карте \(Fmt.number(model.balance)) — это \(Fmt.rub(model.balance)) скидки")
                    if let a = model.appointment {
                        Row("Запись отменится", subtitle: "\(a.serviceName) · \(model.longDate(a.date).lowercased()), \(a.time)")
                    }
                    Row("История и статус удалятся", subtitle: "Визиты, заказы, частые заказы, статус «Ранний»")
                    Row("Персональные данные удалим", subtitle: "В течение 30 дней. Чеки об оплате остаются у банка и в налоговой — так требует закон")
                }
                .padding(.top, 20)

                Toggle(isOn: $agreed) {
                    Text("Понимаю, что баллы и историю не вернуть").font(.ui(15))
                }
                .tint(p.err)
                .padding(.top, 24)
            }
            .padding(.horizontal, 24)
        }
        .screen()
        .bottomBar {
            Button("Удалить аккаунт") {
                model.replaceTop(with: .deleted)
            }
            .buttonStyle(PrimaryButton(kind: .danger, enabled: agreed))
            .disabled(!agreed)
            Button("Оставить") { dismiss() }
                .buttonStyle(PrimaryButton(kind: .ghost))
        }
    }
}

struct DeletedView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Title(text: "Аккаунт удалён", size: 28).padding(.top, 120)
            Caption(text: "Мы вышли из приложения на этом телефоне и удалим ваши данные в течение 30 дней. Будем рады видеть вас в 5:am — без приложения тоже.", size: 15)
                .padding(.top, 12)
            Spacer()
            Button("На старт") { model.deleteAccount() }
                .buttonStyle(PrimaryButton())
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 12)
        .screen()
    }
}

// MARK: - Чат с администратором

struct ChatView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @State private var draft = ""
    @FocusState private var focused: Bool

    private let quick = ["Опаздываю", "Перенести запись", "Вопрос по заказу"]

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Администратор 5:am").font(.ui(16, .medium))
                Text("Обычно отвечаем за несколько минут").font(.ui(13)).foregroundStyle(p.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 14)
            .overlay(alignment: .bottom) { Hairline() }

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 10) {
                        if let a = model.appointment {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Ваша запись").font(.ui(12)).foregroundStyle(p.muted)
                                Text("\(model.longDate(a.date)), \(a.time) — \(a.barberName)").font(.ui(14))
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(p.line, lineWidth: 1))
                        }
                        ForEach(model.messages) { m in
                            bubble(m).id(m.id)
                        }
                    }
                    .padding(20)
                }
                .scrollDismissesKeyboard(.interactively)
                .defaultScrollAnchor(.bottom)
                .onChange(of: model.messages.count) { _, _ in
                    if let last = model.messages.last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
                // Быстрые ответы и поле ввода всегда над меню и над клавиатурой.
                .safeAreaInset(edge: .bottom, spacing: 0) { composer }
            }
        }
        .screen()
        .onAppear { model.unreadChat = false }
    }

    private var composer: some View {
        VStack(spacing: 10) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(quick, id: \.self) { q in
                        Pill(title: q, selected: false, height: 36) { model.send(q) }
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)

            HStack(spacing: 10) {
                TextField("Сообщение", text: $draft)
                    .font(.ui(16))
                    .focused($focused)
                    .submitLabel(.send)
                    .onSubmit(send)
                    .padding(.horizontal, 18)
                    .frame(height: 48)
                    .background(p.surface, in: Capsule())
                Button(action: send) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(p.onInk)
                        .frame(width: 48, height: 48)
                        .background(p.ink, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Отправить")
            }
            .padding(.horizontal, 16)
        }
        .padding(.top, 10)
        .padding(.bottom, 10)
        .background(p.bg)
    }

    private func send() {
        model.send(draft)
        if !model.faults.offline { draft = "" }
    }

    private func bubble(_ m: ChatMessage) -> some View {
        HStack {
            if m.mine { Spacer(minLength: 60) }
            VStack(alignment: m.mine ? .trailing : .leading, spacing: 4) {
                Text(m.text).font(.ui(15))
                Text(m.time).font(.ui(11)).opacity(0.6)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .foregroundStyle(m.mine ? p.onInk : p.ink)
            .background(m.mine ? p.ink : p.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            if !m.mine { Spacer(minLength: 60) }
        }
    }
}
