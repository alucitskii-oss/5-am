import SwiftUI
import UIKit

// MARK: - Оплата: один экран для кофе, кофе к креслу, штук и визита

struct PayView: View {
    let context: PayContext
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p

    private var subtitle: String {
        switch context {
        case .coffee: return "Оплатите — и назовите номер заказа у стойки"
        case .chair:
            guard let a = model.appointment else { return "Принесём к началу стрижки" }
            return "Принесём к началу стрижки · \(model.longDate(a.date).lowercased()), \(a.time)"
        case .goods: return "Заберите на стойке администратора или после стрижки"
        case .visit: return "Спасибо, что пришли. Оплатить можно прямо отсюда"
        }
    }

    var body: some View {
        let t = model.totals(context)
        let lines = model.payLines(context)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                BackButton()
                Title(text: "Оплата").padding(.top, 20)
                Caption(text: "\(context.title) · \(subtitle)").padding(.top, 8)

                VStack(spacing: 0) {
                    ForEach(lines) { l in
                        Row(l.qty > 1 ? "\(l.name) × \(l.qty)" : l.name,
                            subtitle: l.options.isEmpty ? nil : l.options.joined(separator: " · ")) {
                            Text(Fmt.rub(l.unitPrice * l.qty)).monospacedDigit()
                        }
                    }
                }
                .padding(.top, 24)

                if context == .visit { tips(subtotal: t.subtotal) }

                VStack(spacing: 0) {
                    Hairline()
                    Toggle(isOn: $model.payUsePoints) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Списать баллы").font(.ui(16))
                            Text("Доступно \(Fmt.number(model.balance)) · до 30% чека" + (model.payUsePoints ? " · спишем \(Fmt.number(t.points))" : ""))
                                .font(.ui(14)).foregroundStyle(p.muted)
                        }
                    }
                    .tint(p.ink)
                    .padding(.vertical, 16)
                    .disabled(model.balance == 0)
                }
                .padding(.top, 28)

                Caption(text: "Способ оплаты").padding(.top, 28).padding(.bottom, 8)
                method(.sbp, "СБП", "Откроется приложение вашего банка")
                method(.card, "Банковская карта", "Мир, Visa, Mastercard российских банков")

                VStack(spacing: 6) {
                    sumLine("Сумма", Fmt.rub(t.subtotal))
                    if t.points > 0 { sumLine("Баллами", "− " + Fmt.rub(t.points)) }
                    if t.tip > 0 { sumLine("Чаевые", "+ " + Fmt.rub(t.tip)) }
                    HStack {
                        Text("Начислим баллами")
                        Spacer()
                        Text("+ \(Fmt.number(t.earned))")
                    }
                    .font(.ui(13))
                    .foregroundStyle(p.muted)
                }
                .font(.ui(15))
                .padding(.top, 24)
                .padding(.bottom, 24)
            }
            .padding(.horizontal, 24)
        }
        .scrollIndicators(.hidden)
        .screen()
        .bottomBar {
            Button {
                Task { await model.pay() }
            } label: {
                if model.payBusy {
                    HStack(spacing: 10) {
                        ProgressView().tint(p.dim)
                        Text("Открываем банк…")
                    }
                } else {
                    Text("Оплатить \(Fmt.rub(t.total))")
                }
            }
            .buttonStyle(PrimaryButton(enabled: !model.payBusy))
            .disabled(model.payBusy)
        }
        .onAppear { model.payContext = context }
    }

    private func tips(subtotal: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Caption(text: "Чаевые мастеру \(model.appointment?.barberName ?? "")").padding(.top, 28).padding(.bottom, 12)
            HStack(spacing: 8) {
                ForEach(model.tipPercents.indices, id: \.self) { i in
                    let pct = model.tipPercents[i]
                    let on = model.payTipIndex == i
                    Button { model.payTipIndex = i } label: {
                        VStack(spacing: 2) {
                            Text(pct == 0 ? "Без" : "\(pct)%").font(.ui(15, .medium))
                            if pct > 0 {
                                Text(Fmt.rub(Int((Double(subtotal) * Double(pct) / 1000).rounded()) * 10))
                                    .font(.ui(11)).opacity(0.7)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .foregroundStyle(on ? p.onInk : p.ink)
                        .background(on ? p.ink : Color.clear, in: RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(on ? Color.clear : p.stroke, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            Text("Чаевые целиком уходят мастеру").font(.ui(12)).foregroundStyle(p.muted).padding(.top, 10)
        }
    }

    private func method(_ m: PayMethod, _ title: String, _ sub: String) -> some View {
        let on = model.payMethod == m
        return Button { model.payMethod = m } label: {
            VStack(spacing: 0) {
                Hairline()
                HStack(spacing: 14) {
                    Circle()
                        .stroke(on ? p.ink : p.stroke, lineWidth: 1)
                        .overlay(Circle().fill(on ? p.ink : Color.clear).padding(4))
                        .frame(width: 20, height: 20)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(.ui(16))
                        Text(sub).font(.ui(14)).foregroundStyle(p.muted)
                    }
                    Spacer()
                }
                .padding(.vertical, 15)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func sumLine(_ l: String, _ r: String) -> some View {
        HStack {
            Text(l).foregroundStyle(p.muted)
            Spacer()
            Text(r).monospacedDigit()
        }
    }
}

// MARK: - Оплачено

struct PaidView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let r = model.lastPayment {
                DoneMark().padding(.top, 72)
                Caption(text: head(r)).padding(.top, 28)
                Text(big(r)).font(.display(52)).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1).padding(.top, 8)
                Text(line(r)).font(.ui(17)).padding(.top, 14).fixedSize(horizontal: false, vertical: true)
                Caption(text: r.summary).padding(.top, 8)

                VStack(spacing: 0) {
                    Row("Баллы", subtitle: (r.spentPoints > 0 ? "Списали \(Fmt.number(r.spentPoints)) · " : "") + "начислили +\(Fmt.number(r.earnedPoints))") {
                        Text(Fmt.number(model.balance)).monospacedDigit()
                    }
                    Row("Чек", subtitle: "Пришлём в приложение и на телефон")
                }
                .padding(.top, 28)

                if r.context == .visit { rating(r) }
            }
            Spacer()
            if model.lastPayment?.context == .visit {
                Button("Записаться снова") {
                    model.popToRoot()
                    model.draftSlot = nil
                    model.open(.barber)
                }
                .buttonStyle(PrimaryButton())
                Button("На главную") { home() }.buttonStyle(PrimaryButton(kind: .ghost))
            } else {
                Button("На главную") { home() }.buttonStyle(PrimaryButton())
            }
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 12)
        .screen()
    }

    private func home() {
        model.popToRoot()
        model.open(.home)
    }

    private func head(_ r: PayResult) -> String {
        switch r.context {
        case .coffee, .goods: return "Заказ оплачен"
        case .chair: return "Кофе заказан"
        case .visit: return "Спасибо!"
        }
    }

    private func big(_ r: PayResult) -> String {
        switch r.context {
        case .coffee, .goods: return "№ \(r.orderNumber)"
        case .chair: return model.appointment?.time ?? "№ \(r.orderNumber)"
        case .visit: return Fmt.rub(r.total)
        }
    }

    private func line(_ r: PayResult) -> String {
        switch r.context {
        case .coffee: return "Назовите номер у стойки — бариста отдаст ваш заказ"
        case .chair:
            if let a = model.appointment { return "Принесём к креслу к началу стрижки — \(model.longDate(a.date).lowercased())" }
            return "Принесём к креслу к началу стрижки"
        case .goods: return "Заберите на стойке администратора — назовите номер заказа"
        case .visit: return "Оплачено · чаевые мастеру " + (r.tip > 0 ? Fmt.rub(r.tip) : "не добавлены")
        }
    }

    private func rating(_ r: PayResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Как вам стрижка?").font(.ui(17)).padding(.top, 28)
            HStack(spacing: 4) {
                ForEach(1...5, id: \.self) { n in
                    Button { model.lastPayment?.rating = n } label: {
                        Image(systemName: n <= r.rating ? "star.fill" : "star")
                            .font(.system(size: 26, weight: .light))
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(n) из 5")
                }
            }
            if r.rating > 0 {
                Caption(text: r.rating >= 4 ? "Спасибо! Передадим мастеру." : "Жаль. Администратор напишет вам в чат, чтобы всё исправить.")
            }
        }
    }
}

// MARK: - Оплата не прошла

struct PayFailedView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("!")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(p.err)
                .frame(width: 56, height: 56)
                .overlay(Circle().stroke(p.err, lineWidth: 1.5))
                .padding(.top, 72)
                .accessibilityHidden(true)
            Title(text: "Оплата не прошла").padding(.top, 28)
            Text("Банк отклонил платёж. Деньги не списаны, заказ сохранён.").font(.ui(16)).padding(.top, 12)
            Caption(text: "Так бывает, если на карте не хватает средств или банк попросил подтверждение, а окно закрылось.")
                .padding(.top, 8)
            Spacer()
            Button("Попробовать ещё раз") { retry() }.buttonStyle(PrimaryButton())
            Button("Другой способ оплаты") {
                model.payMethod = model.payMethod == .sbp ? .card : .sbp
                retry()
            }
            .buttonStyle(PrimaryButton(kind: .ghost))
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 12)
        .screen()
        .onAppear { UINotificationFeedbackGenerator().notificationOccurred(.error) }
    }

    private func retry() {
        guard let ctx = model.payContext else { model.popToRoot(); return }
        model.replaceTop(with: .pay(ctx))
    }
}
