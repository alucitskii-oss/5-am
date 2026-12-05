import SwiftUI
import UIKit

// MARK: - Барбершоп: мастер, услуга, время

struct BarberView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p

    private var selected: Barber? { model.barber(model.draftBarberId) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Title(text: model.rescheduleFrom == nil ? "Барбершоп" : "Перенос записи", size: 28)
                    .padding(.top, 16)
                if let old = model.rescheduleFrom { rescheduleBanner(old) }
                Caption(text: "\(model.address) · ежедневно 9:00–22:00").padding(.top, 8)

                Caption(text: "Мастер").padding(.top, 28).padding(.bottom, 12)
                masters
                if let b = selected {
                    Button { model.push(.master(b.id)) } label: {
                        Text("\(b.name): работы, о мастере, ближайшие окна →").font(.ui(14))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 12)
                }

                Caption(text: serviceCaption).padding(.top, 32)
                services

                Caption(text: "Когда").padding(.top, 32).padding(.bottom, 12)
                dayStrip
                slotGrid.padding(.top, 14)
                if model.timesFailed {
                    HStack(spacing: 12) {
                        Caption(text: "Не удалось загрузить время")
                        UnderlineLink(title: "Повторить") { Task { await model.loadTimes() } }
                    }
                    .padding(.top, 12)
                } else if !model.timesLoading && model.dayTimes.isEmpty {
                    Caption(text: "На этот день мест нет — выберите другой").padding(.top, 12)
                }
                TabBarSpacer()
            }
            .padding(.horizontal, 24)
        }
        .scrollIndicators(.hidden)
        .screen()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.draftSlot != nil { bookBar }
        }
        .animation(.easeOut(duration: 0.2), value: model.draftSlot)
        .sheet(isPresented: $model.slotConflict) { SlotConflictSheet() }
        .task { if model.categories.isEmpty { await model.loadCatalog() } }
        .task(id: "\(model.draftBarberId)|\(model.draftServiceId)|\(model.draftDay)") { await model.loadTimes() }
        .overlay {
            if model.catalogFailed && model.categories.isEmpty {
                VStack(spacing: 12) {
                    Caption(text: "Не удалось загрузить услуги и мастеров")
                    UnderlineLink(title: "Повторить") { Task { await model.loadCatalog() } }
                }
            }
        }
    }

    private var serviceCaption: String {
        guard let b = selected else { return "Услуга · цена зависит от мастера" }
        return b.isSenior ? "Услуга · цены старшего мастера" : "Услуга"
    }

    private func rescheduleBanner(_ old: Appointment) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Сейчас: \(model.longDate(old.date).lowercased()), \(old.time) · \(old.barberName)").font(.ui(14, .medium))
            Text("Выберите новое время — старая запись отменится автоматически.")
                .font(.ui(13)).foregroundStyle(p.muted)
            Button("Не переносить") {
                model.rescheduleFrom = nil
                model.open(.home)
            }
            .font(.ui(13, .medium))
            .underline()
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(p.stroke, lineWidth: 1))
        .padding(.top, 14)
    }

    private var masters: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 14) {
                masterButton(id: Barber.anyId, name: "Любой", level: "Ближайшее")
                ForEach(model.barbers) { b in
                    masterButton(id: b.id, name: b.name, level: b.levelTitle)
                }
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 2)
        }
        .scrollIndicators(.hidden)
    }

    private func masterButton(id: String, name: String, level: String) -> some View {
        let on = model.draftBarberId == id
        return Button {
            model.draftBarberId = id
            model.draftSlot = nil
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    if id == Barber.anyId {
                        Circle().fill(p.surface)
                        Image(systemName: "person.2").font(.system(size: 22, weight: .light))
                    } else if let url = model.barber(id)?.photoURL {
                        AsyncImage(url: url) { img in img.resizable().scaledToFill() } placeholder: { AvatarCircle(size: 64) }
                            .frame(width: 64, height: 64)
                            .clipShape(Circle())
                    } else {
                        AvatarCircle(size: 64)
                    }
                }
                .frame(width: 64, height: 64)
                .padding(3)
                .overlay(Circle().stroke(on ? p.ink : Color.clear, lineWidth: 1.5))
                Text(name).font(.ui(14, on ? .medium : .regular))
                Text(level).font(.ui(11)).foregroundStyle(p.muted)
            }
            .frame(width: 84)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var services: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(model.categories) { c in
                Text(c.title.uppercased())
                    .font(.ui(11, .semibold))
                    .tracking(1.5)
                    .foregroundStyle(p.dim)
                    .padding(.top, 20)
                    .padding(.bottom, 4)
                ForEach(c.services) { s in serviceRow(s) }
            }
        }
    }

    private func serviceRow(_ s: BarberService) -> some View {
        let on = model.draftServiceId == s.id
        return Button { model.draftServiceId = s.id } label: {
            VStack(spacing: 0) {
                Hairline()
                HStack(alignment: .center, spacing: 14) {
                    Circle()
                        .stroke(on ? p.ink : p.stroke, lineWidth: 1)
                        .overlay(Circle().fill(on ? p.ink : Color.clear).padding(4))
                        .frame(width: 20, height: 20)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(s.name).font(.ui(16))
                        if let n = s.note { Text(n).font(.ui(13)).foregroundStyle(p.muted) }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        if let b = selected {
                            Text(Fmt.rub(model.price(of: s, barberId: b.id))).font(.ui(16)).monospacedDigit()
                        } else {
                            Text(Fmt.rub(s.price)).font(.ui(16)).monospacedDigit()
                            if s.seniorPrice > s.price {
                                Text("\(Fmt.rub(s.seniorPrice)) у старшего").font(.ui(12)).foregroundStyle(p.muted)
                            }
                        }
                    }
                }
                .padding(.vertical, 16)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var dayStrip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(model.days.indices, id: \.self) { i in
                    let on = model.draftDay == i
                    Button {
                        model.draftDay = i
                        model.draftSlot = nil
                    } label: {
                        VStack(spacing: 4) {
                            Text(model.dayShort(i)).font(.ui(11))
                                .foregroundStyle(on ? p.onInk.opacity(0.7) : p.muted)
                            Text("\(model.dayNumber(model.days[i]))").font(.ui(18, .semibold))
                        }
                        .frame(width: 60, height: 64)
                        .foregroundStyle(on ? p.onInk : p.ink)
                        .background(on ? p.ink : Color.clear, in: RoundedRectangle(cornerRadius: 18))
                        .overlay(RoundedRectangle(cornerRadius: 18).stroke(on ? Color.clear : p.stroke, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("day-\(i)")
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private var slotGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            ForEach(model.dayTimes, id: \.self) { t in
                let on = model.draftSlot == t
                Button { model.draftSlot = t } label: {
                    Text(t.time)
                        .font(.ui(15))
                        .monospacedDigit()
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(on ? p.onInk : p.ink)
                        .background(on ? p.ink : Color.clear, in: Capsule())
                        .overlay(Capsule().stroke(on ? Color.clear : p.stroke, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("slot")
            }
        }
        .opacity(model.timesLoading ? 0.4 : 1)
        .overlay { if model.timesLoading && model.dayTimes.isEmpty { ProgressView().padding(.vertical, 20) } }
        .animation(.easeOut(duration: 0.15), value: model.dayTimes)
    }

    private var bookBar: some View {
        let s = model.service(model.draftServiceId)
        let slot = model.draftSlot?.time ?? ""
        let day = model.draftDay
        let dayText = day < 2 ? model.dayShort(day) : "\(model.weekdayShort(model.days[day])), \(model.dayMonth(model.days[day]))"
        return VStack(spacing: 10) {
            Text("\(s?.name ?? "") · \(model.assignedBarberName) · \(dayText), \(slot)")
                .font(.ui(14))
                .foregroundStyle(p.muted)
                .multilineTextAlignment(.center)
            Button {
                Task { await model.confirmBooking() }
            } label: {
                if model.bookingBusy {
                    ProgressView().tint(p.onInk)
                } else {
                    Text("\(model.rescheduleFrom == nil ? "Записаться" : "Перенести") · \(Fmt.rub(model.draftPrice))")
                }
            }
            .buttonStyle(PrimaryButton(enabled: !model.bookingBusy))
            .disabled(model.bookingBusy)
            .accessibilityIdentifier("book")
        }
        .padding(.horizontal, 24)
        .padding(.top, 14)
        .padding(.bottom, 12)
        .background(p.bg.opacity(0.97).ignoresSafeArea())
        .overlay(alignment: .top) { Hairline() }
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

// MARK: - Время заняли

struct SlotConflictSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Title(text: "Это время только что заняли", size: 20)
            Caption(text: "Пока вы выбирали, на это время записался другой гость. Ближайшее свободное время:", size: 15)
                .padding(.top, 8)
            SlotChoices(slots: model.nearestByBarber[model.draftBarberId] ?? []) { s in
                model.pick(s)
                dismiss()
                Task { await model.confirmBooking() }
            }
            .padding(.top, 16)
            Button("Выбрать другое время") { dismiss() }
                .buttonStyle(PrimaryButton(kind: .ghost))
                .padding(.top, 8)
        }
        .padding(24)
        .foregroundStyle(p.ink)
        .presentationDetents([.height(340)])
        .presentationBackground(p.bg)
        .presentationCornerRadius(28)
    }
}

/// Сетка «ближайших окон»: время + день.
struct SlotChoices: View {
    let slots: [TimeSlot]
    let pick: (TimeSlot) -> Void
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            ForEach(slots, id: \.self) { s in
                Button { pick(s) } label: {
                    VStack(spacing: 2) {
                        Text(s.slot.time).font(.ui(15)).monospacedDigit()
                        Text(model.dayLabel(s.date))
                            .font(.ui(11)).foregroundStyle(p.muted)
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .overlay(RoundedRectangle(cornerRadius: 26).stroke(p.stroke, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Профиль мастера

struct MasterView: View {
    let barberId: String
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p

    var body: some View {
        if let b = model.barber(barberId) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ZStack(alignment: .bottomTrailing) {
                        RadialGradient(colors: [p.stage1, p.stage2], center: UnitPoint(x: 0.5, y: 0.25),
                                       startRadius: 0, endRadius: 360)
                        if let url = b.photoURL {
                            Color.clear.overlay {
                                AsyncImage(url: url) { img in img.resizable().scaledToFill() } placeholder: { ProgressView() }
                            }
                            .clipped()
                        } else {
                            BarberAvatarShape(color: p.ink.opacity(0.9), background: p.stage1)
                                .frame(width: 260, height: 260)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                            Text("здесь будет портрет мастера")
                                .font(.ui(11)).foregroundStyle(p.dim)
                                .padding(.trailing, 20).padding(.bottom, 14)
                        }
                    }
                    .frame(height: 360)
                    .overlay(alignment: .topLeading) { FloatingBack().padding(.leading, 20).padding(.top, 56) }

                    VStack(alignment: .leading, spacing: 0) {
                        Text(b.since.isEmpty ? b.levelTitle : "\(b.levelTitle) · \(b.since)").font(.ui(13)).foregroundStyle(p.muted)
                        Title(text: b.name, size: 30).padding(.top, 6)
                        if !b.tags.isEmpty {
                        FlowLayout(spacing: 6) {
                            ForEach(b.tags, id: \.self) { t in
                                Text(t).font(.ui(13))
                                    .padding(.horizontal, 12).padding(.vertical, 6)
                                    .overlay(Capsule().stroke(p.stroke, lineWidth: 1))
                            }
                        }
                        .padding(.top, 14)
                        }
                        Text(b.about).font(.ui(15)).lineSpacing(4).padding(.top, 16)
                            .fixedSize(horizontal: false, vertical: true)

                        Caption(text: "Ближайшие окна").padding(.top, 28).padding(.bottom, 12)
                        let near = model.nearestByBarber[b.id] ?? []
                        if near.isEmpty {
                            Caption(text: "Ищем свободное время…")
                        } else {
                            SlotChoices(slots: near) { s in
                                model.draftBarberId = b.id
                                model.open(.barber)
                                model.pick(s)
                            }
                        }

                        Caption(text: "Работы").padding(.top, 28).padding(.bottom, 12)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                            ForEach(0..<6, id: \.self) { _ in
                                RoundedRectangle(cornerRadius: 14)
                                    .fill(p.surface)
                                    .aspectRatio(3.0 / 4.0, contentMode: .fit)
                                    .overlay(Text("фото").font(.ui(10)).foregroundStyle(p.dim))
                            }
                        }

                        Row("Отзывы и рейтинг", subtitle: "Подтянем из YClients после интеграции").padding(.top, 28)
                        Row("Цены", subtitle: b.isSenior ? "Старший мастер — стрижка от 3 500 ₽" : "Мастер — стрижка от 3 100 ₽")
                    }
                    .padding(.horizontal, 28)
                    .padding(.top, 24)
                    .padding(.bottom, 24)
                }
            }
            .ignoresSafeArea(edges: .top)
            .screen()
            .task { await model.loadNearest(for: b.id) }
            .bottomBar {
                Button("Записаться к мастеру \(b.name)") {
                    model.draftBarberId = b.id
                    model.draftSlot = nil
                    model.open(.barber)
                }
                .buttonStyle(PrimaryButton())
            }
        } else {
            Text("Мастер не найден").screen()
        }
    }
}

// MARK: - Запись подтверждена

struct BookedView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let a = model.appointment {
                DoneMark().padding(.top, 72)
                Caption(text: "\(model.wasRescheduled ? "Запись перенесена" : "Вы записаны") · \(model.longDate(a.date))")
                    .padding(.top, 28)
                Text(a.time).font(.display(64)).monospacedDigit().padding(.top, 8)
                Text("\(a.serviceName) — \(a.barberName)").font(.ui(17)).padding(.top, 14)
                Caption(text: "\(Fmt.rub(a.price)) · оплата после визита, можно баллами").padding(.top, 6)

                VStack(spacing: 0) {
                    Row("Напомним за 2 часа", subtitle: "Уведомлением — подтвердить или перенести")
                    Button {
                        model.chairMode = true
                        model.paths[.barber] = []
                        model.open(.coffee)
                    } label: {
                        Row("Кофе к креслу", subtitle: "Закажите заранее — принесём к началу стрижки") { Chevron() }
                    }
                    .buttonStyle(.plain)
                    Button { model.push(.place) } label: {
                        Row(model.address, subtitle: "Как добраться") { Chevron() }
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 32)
            } else {
                Title(text: "Записи нет").padding(.top, 96)
            }
            Spacer()
            Button("На главную") {
                model.paths[.barber] = []
                model.open(.home)
            }
            .buttonStyle(PrimaryButton())
            if model.appointment != nil {
                Button("Отменить запись") {
                    model.cancelAppointment()
                    model.popToRoot()
                }
                .buttonStyle(PrimaryButton(kind: .ghost))
            }
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 12)
        .screen()
        .onAppear { model.askPushPermission() }
    }
}

/// Круг с галочкой на экранах успеха.
struct DoneMark: View {
    @Environment(\.palette) private var p
    @State private var shown = false

    var body: some View {
        Image(systemName: "checkmark")
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(p.onInk)
            .frame(width: 56, height: 56)
            .background(p.ink, in: Circle())
            .scaleEffect(shown ? 1 : 0.6)
            .opacity(shown ? 1 : 0)
            .onAppear {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) { shown = true }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
            .accessibilityHidden(true)
    }
}
