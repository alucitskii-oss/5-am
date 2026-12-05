import SwiftUI
import UIKit

// MARK: - Главная

struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @State private var shown = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                BonusCard()
                    .padding(.top, 24)
                    .onTapGesture { model.push(.loyalty) }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel("Карта 5:am, \(Fmt.number(model.balance)) баллов. Как работает программа")

                statusBlock

                Title(text: "Что сегодня?").padding(.top, 32)
                tiles.padding(.top, 16)

                if model.isDemo && model.isReturning { frequent }  // в рабочей версии — из истории заказов
                TabBarSpacer()
            }
            .padding(.horizontal, 24)
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 10)
        }
        .scrollIndicators(.hidden)
        .screen()
        .onAppear { withAnimation(.easeOut(duration: 0.5)) { shown = true } }
        .task { await model.loadNearest(for: Barber.anyId) }
        .refreshable { await model.refreshAfterLogin() }
    }

    private var header: some View {
        HStack(alignment: .center) {
            Button { model.push(.place) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.address).font(.ui(16, .medium))
                    HStack(spacing: 6) {
                        Circle().fill(model.isOpenNow ? p.ink : p.dim).frame(width: 6, height: 6)
                        Text(model.isOpenNow ? "Открыто · до 22:00" : "Закрыто · откроемся в 9:00")
                    }
                    .font(.ui(13))
                    .foregroundStyle(p.muted)
                }
            }
            .buttonStyle(.plain)

            Spacer()

            Button { model.push(.inbox) } label: {
                Image(systemName: "bell")
                    .font(.system(size: 20, weight: .light))
                    .frame(width: 44, height: 44)
                    .overlay(alignment: .topTrailing) {
                        if model.hasNews {
                            Circle().fill(p.ink).frame(width: 8, height: 8).offset(x: -10, y: 10)
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.hasNews ? "Уведомления, есть новые" : "Уведомления")

            Button { model.push(.profile) } label: { AvatarCircle(size: 44) }
                .buttonStyle(.plain)
                .accessibilityLabel("Профиль")
        }
        .padding(.top, 8)
    }

    @ViewBuilder private var statusBlock: some View {
        if let a = model.appointment {
            VStack(alignment: .leading, spacing: 0) {
                if model.visitFinished {
                    Text("Визит завершён · \(model.longDate(a.date))").font(.ui(14)).foregroundStyle(p.muted)
                    Text("\(a.serviceName) — \(a.barberName)").font(.ui(17)).padding(.top, 8)
                    Button("Оплатить \(Fmt.rub(a.price))") { model.startPay(.visit) }
                        .buttonStyle(PrimaryButton())
                        .padding(.top, 16)
                    Text("Можно баллами и с чаевыми мастеру")
                        .font(.ui(13)).foregroundStyle(p.muted)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 10)
                } else {
                    Text("Ваша запись · \(model.longDate(a.date))").font(.ui(14)).foregroundStyle(p.muted)
                    Text(a.time).font(.display(44)).monospacedDigit().padding(.top, 6)
                    Text("\(a.serviceName) — \(a.barberName)").font(.ui(16)).padding(.top, 6)
                    HStack(spacing: 24) {
                        UnderlineLink(title: "Перенести") { model.startReschedule() }
                        UnderlineLink(title: "Маршрут") { model.push(.place) }
                    }
                    .padding(.top, 8)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 22)
            .padding(.vertical, 20)
            .background(p.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .padding(.top, 28)
        }
    }

    private var freeHint: String {
        guard let s = model.nearestByBarber[Barber.anyId]?.first else { return "Посмотреть свободное время" }
        let day = model.dayLabel(s.date)
        return "\(day.prefix(1).uppercased() + day.dropFirst()) свободно с \(s.slot.time)"
    }

    private var tiles: some View {
        let h: CGFloat = model.appointment == nil ? 228 : 196
        return HStack(spacing: 12) {
            Button { model.open(.coffee) } label: {
                VStack(alignment: .leading) {
                    SteamingCup().frame(width: 72, height: 72)
                    Spacer()
                    Text("Заказать\nкофе").font(.display(18)).textCase(.uppercase)
                    Text("Меню кофейни").font(.ui(13)).foregroundStyle(p.muted).padding(.top, 6)
                }
                .padding(20)
                .frame(maxWidth: .infinity, minHeight: h, maxHeight: h, alignment: .leading)
                .background(p.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
            .buttonStyle(.plain)

            Button { model.open(.barber) } label: {
                VStack(alignment: .leading) {
                    CuttingScissors().frame(width: 72, height: 72)
                    Spacer()
                    Text("Выбрать\nстрижку").font(.display(18)).textCase(.uppercase)
                    Text(freeHint).font(.ui(13)).opacity(0.7).padding(.top, 6)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(p.onInk)
                .padding(20)
                .frame(maxWidth: .infinity, minHeight: h, maxHeight: h, alignment: .leading)
                .background(p.ink, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private struct Frequent: Identifiable {
        let id: Int
        let isCut: Bool
        let name: String
        let sub: String
        let price: Int
        let times: Int
        let serviceId: String
        let drinkId: String
    }

    private let frequentItems: [Frequent] = [
        Frequent(id: 0, isCut: true, name: "Стрижка + борода", sub: "Артём", price: 5400, times: 6, serviceId: "s6", drinkId: ""),
        Frequent(id: 1, isCut: false, name: "Флэт уайт на овсяном", sub: "350 мл", price: 360, times: 14, serviceId: "", drinkId: "d4"),
        Frequent(id: 2, isCut: true, name: "Стрижка бороды", sub: "Артём", price: 1900, times: 3, serviceId: "s5", drinkId: ""),
        Frequent(id: 3, isCut: false, name: "Капучино", sub: "250 мл", price: 280, times: 5, serviceId: "", drinkId: "d3")
    ]

    private var frequent: some View {
        VStack(alignment: .leading, spacing: 0) {
            Caption(text: "Частые заказы").padding(.top, 32).padding(.bottom, 4)
            ForEach(frequentItems) { o in
                Button { openFrequent(o) } label: {
                    Row(o.name, subtitle: "\(o.sub) · \(Fmt.rub(o.price))") {
                        Text("×\(o.times)").font(.ui(13)).foregroundStyle(p.dim)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func openFrequent(_ o: Frequent) {
        if o.isCut {
            model.repeatVisit(serviceId: o.serviceId, barberId: "artem")
        } else {
            let opts = o.drinkId == "d4" ? ["Овсяное"] : []
            let price = o.drinkId == "d4" ? o.price : (model.drinks.first { $0.id == o.drinkId }?.price ?? o.price)
            let name = model.drinks.first { $0.id == o.drinkId }?.name ?? o.name
            model.add(kind: .drink, itemId: o.drinkId, name: name, options: opts, unitPrice: price)
            if !model.faults.kassaDown {
                model.open(.coffee)
                model.showToast("\(o.name) — в заказе")
            }
        }
    }
}

// MARK: - Бонусная карта

struct BonusCard: View {
    var compact = false
    @EnvironmentObject private var model: AppModel

    private var progress: Double {
        max(0.06, Double(model.visitsCount) / Double(model.visitsToNext))
    }

    var body: some View {
        let left = model.visitsToNext - model.visitsCount
        VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    LogoMark(size: 15)
                    Spacer()
                    Text("Статус «Ранний» · 5%")
                        .font(.ui(13))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Brand.beige.opacity(0.14), in: Capsule())
                }
                Spacer()
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(Fmt.number(model.balance)).font(.display(40)).monospacedDigit()
                        .contentTransition(.numericText())
                    Text(Fmt.plural(model.balance, "балл", "балла", "баллов")).font(.ui(15)).foregroundStyle(Brand.beigeSoft)
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Brand.beige.opacity(0.2))
                        Rectangle().fill(Brand.beige).frame(width: g.size.width * progress)
                    }
                }
                .frame(height: 2)
                .padding(.top, 14)
                HStack {
                    Text("До «Свой» — \(left) \(Fmt.plural(left, "визит", "визита", "визитов"))")
                    Spacer()
                    Text("Подробнее →")
                }
                .font(.ui(13))
                .foregroundStyle(Brand.beigeSoft)
                .padding(.top, 9)
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .foregroundStyle(Brand.beige)
        .frame(height: 200)
        .background(alignment: .topTrailing) {
            ThornRing(color: Brand.beige)
                .frame(width: 280, height: 280)
                .opacity(0.8)
                .offset(x: 96, y: -40)
        }
        .background(Brand.bordeaux)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

// MARK: - Анимированные иконки плиток

/// Чашка с паром, который поднимается и тает.
struct SteamingCup: View {
    @State private var rising = false

    var body: some View {
        Canvas { ctx, size in
            let k = size.width / 72
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }
            var cup = Path()
            cup.move(to: pt(12, 28)); cup.addLine(to: pt(50, 28)); cup.addLine(to: pt(50, 42))
            cup.addArc(center: pt(34, 42), radius: 16 * k, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
            cup.addLine(to: pt(28, 58))
            cup.addArc(center: pt(28, 42), radius: 16 * k, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
            cup.closeSubpath()
            cup.move(to: pt(50, 32)); cup.addLine(to: pt(54, 32))
            cup.addArc(center: pt(54, 39), radius: 7 * k, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
            cup.addLine(to: pt(50, 46))
            cup.move(to: pt(8, 64)); cup.addLine(to: pt(58, 64))
            ctx.stroke(cup, with: .foreground, style: StrokeStyle(lineWidth: 1.4 * k, lineCap: .round, lineJoin: .round))
        }
        .overlay(alignment: .topLeading) {
            Steam()
                .stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                .frame(width: 72, height: 72)
                .mask(LinearGradient(colors: [.clear, .black, .black], startPoint: .top, endPoint: .bottom))
                .offset(y: rising ? -6 : 2)
                .opacity(rising ? 0.25 : 0.9)
        }
        .accessibilityHidden(true)
        .onAppear {
            guard !UIAccessibility.isReduceMotionEnabled else { return }
            withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: false)) { rising = true }
        }
    }

    private struct Steam: Shape {
        func path(in rect: CGRect) -> Path {
            let k = rect.width / 72
            var p = Path()
            for x in [22.0, 31.0, 40.0] as [CGFloat] {
                p.move(to: CGPoint(x: x * k, y: 22 * k))
                p.addCurve(to: CGPoint(x: x * k, y: 13 * k),
                           control1: CGPoint(x: (x - 3) * k, y: 19 * k), control2: CGPoint(x: (x + 3) * k, y: 16 * k))
                p.addCurve(to: CGPoint(x: x * k, y: 4 * k),
                           control1: CGPoint(x: (x - 3) * k, y: 10 * k), control2: CGPoint(x: (x + 3) * k, y: 7 * k))
            }
            return p
        }
    }
}

/// Ножницы, которые «щёлкают» лезвиями.
struct CuttingScissors: View {
    @State private var closed = false
    private let pivot = UnitPoint(x: 42.3 / 72, y: 36 / 72)

    var body: some View {
        ZStack {
            Blade(top: true)
                .stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                .rotationEffect(.degrees(closed ? 11 : 0), anchor: pivot)
            Blade(top: false)
                .stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                .rotationEffect(.degrees(closed ? -11 : 0), anchor: pivot)
            Circle()
                .frame(width: 3.2, height: 3.2)
                .position(x: 42.3, y: 36)
        }
        .frame(width: 72, height: 72)
        .accessibilityHidden(true)
        .onAppear {
            guard !UIAccessibility.isReduceMotionEnabled else { return }
            withAnimation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true).delay(0.6)) { closed = true }
        }
    }

    private struct Blade: Shape {
        let top: Bool
        func path(in rect: CGRect) -> Path {
            let k = rect.width / 72
            let cy: CGFloat = top ? 18 : 54
            var p = Path()
            p.addEllipse(in: CGRect(x: 10 * k, y: (cy - 8) * k, width: 16 * k, height: 16 * k))
            p.move(to: CGPoint(x: 24.5 * k, y: (top ? 22.5 : 49.5) * k))
            p.addLine(to: CGPoint(x: 63 * k, y: (top ? 53 : 19) * k))
            return p
        }
    }
}

// MARK: - Программа лояльности

struct LoyaltyView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p

    private struct Level { let name, cond, pct, perk: String; let need: Int }
    private let levels = [
        Level(name: "Ранний", cond: "С первого визита", pct: "5%", perk: "баллами со всех покупок", need: 0),
        Level(name: "Свой", cond: "От 5 визитов в барбершоп", pct: "7%", perk: "и кофе к каждой стрижке в подарок", need: 5),
        Level(name: "5:am", cond: "От 12 визитов в барбершоп", pct: "10%", perk: "и первыми — на дропы мерча", need: 12)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                BackButton()
                Title(text: "Программа 5:am").padding(.top, 20)
                Caption(text: "Одна карта на барбершоп, кофейню и мерч. Платите — копите баллы, баллами — платите.", size: 15)
                    .padding(.top, 10)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Ваш статус · «Ранний»").font(.ui(13)).foregroundStyle(Brand.beigeSoft)
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(Fmt.number(model.balance)).font(.display(34)).monospacedDigit()
                            Text("баллов = \(Fmt.rub(model.balance))").font(.ui(14)).foregroundStyle(Brand.beigeSoft)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 20)
                .background(alignment: .topTrailing) {
                    ThornRing(color: Brand.beige).frame(width: 240, height: 240).opacity(0.7).offset(x: 90, y: -70)
                }
                .foregroundStyle(Brand.beige)
                .background(Brand.bordeaux)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .padding(.top, 28)

                section("Статусы")
                ForEach(Array(levels.enumerated()), id: \.offset) { i, l in
                    levelRow(l, current: i == 0)
                }

                section("Как начисляются")
                Row("Стрижки, кофе и мерч", subtitle: "Процент по статусу от каждой оплаты")
                Row("Регистрация", subtitle: "Приветственные баллы") { Text("+300") }
                Row("День рождения", subtitle: "Подарок на неделю вокруг даты") { Text("+500") }

                section("Как тратить")
                Row("1 балл = 1 ₽", subtitle: "Оплата до 30% чека — стрижки, кофе и мерч")
                Row("Срок действия", subtitle: "12 месяцев с последнего визита")
                Text("Статус считается по визитам в барбершоп за последние 12 месяцев.")
                    .font(.ui(13)).foregroundStyle(p.dim).padding(.top, 20)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 40)
        }
        .screen()
    }

    private func section(_ t: String) -> some View {
        Caption(text: t).padding(.top, 36).padding(.bottom, 4)
    }

    private func levelRow(_ l: Level, current: Bool) -> some View {
        let visits = model.visitsCount
        let done = visits >= l.need
        return VStack(spacing: 0) {
            Hairline()
            HStack(alignment: .top, spacing: 14) {
                Circle()
                    .fill(done ? p.ink : Color.clear)
                    .overlay(Circle().stroke(done ? Color.clear : p.stroke, lineWidth: 1))
                    .frame(width: 10, height: 10)
                    .padding(.top, 6)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(l.name).font(.display(16)).textCase(.uppercase)
                        if current {
                            Text("ваш").font(.ui(12)).padding(.horizontal, 8).padding(.vertical, 2)
                                .background(p.surface, in: Capsule())
                        }
                    }
                    Text("\(l.cond) · \(l.perk)").font(.ui(14)).foregroundStyle(p.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    if !done {
                        ProgressView(value: Double(visits), total: Double(l.need))
                            .tint(p.ink)
                            .frame(width: 160)
                            .padding(.top, 6)
                        Text("\(visits) из \(l.need) визитов").font(.ui(12)).foregroundStyle(p.muted)
                    }
                }
                Spacer(minLength: 8)
                Text(l.pct).font(.display(18))
            }
            .padding(.vertical, 18)
        }
    }
}
