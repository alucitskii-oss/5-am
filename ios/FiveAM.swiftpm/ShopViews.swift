import SwiftUI

// MARK: - Карточка товара в сетке

struct ProductCard: View {
    let label: String
    let name: String
    let sub: String
    let price: Int
    let image: String?
    let symbol: String
    let qty: Int
    let canBuy: Bool
    let open: () -> Void
    let plus: () -> Void
    let minus: () -> Void
    @Environment(\.palette) private var p

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 0) {
                    ProductStage(image: image, symbol: symbol)
                        .aspectRatio(0.82, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    Text(label).font(.ui(10, .medium)).tracking(1).foregroundStyle(p.dim).padding(.top, 12)
                    Text(name).font(.ui(15, .medium)).lineLimit(2, reservesSpace: true).padding(.top, 4)
                    Text(sub).font(.ui(12)).foregroundStyle(p.muted).lineLimit(2, reservesSpace: true).padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(name) — подробнее")

            HStack {
                Text(Fmt.rub(price)).font(.ui(15, .semibold)).monospacedDigit()
                Spacer()
                if canBuy {
                    if qty > 0 {
                        Stepper5(value: qty, minus: minus, plus: plus)
                    } else {
                        Button(action: plus) {
                            Image(systemName: "plus")
                                .font(.system(size: 15, weight: .regular))
                                .frame(width: 36, height: 36)
                                .overlay(Circle().stroke(p.stroke, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Добавить: \(name)")
                    }
                }
            }
            .frame(height: 36)
            .padding(.top, 10)
        }
    }
}

/// Плашка «Заказ · 2 позиции · 560 ₽» над меню.
struct OrderBar: View {
    let label: String
    let count: Int
    let total: Int
    let action: () -> Void
    @Environment(\.palette) private var p

    var body: some View {
        Button(action: action) {
            HStack {
                Text("\(label) · \(count) \(Fmt.plural(count, "позиция", "позиции", "позиций"))")
                Spacer()
                Text(Fmt.rub(total)).font(.ui(16, .semibold)).monospacedDigit()
            }
            .font(.ui(15, .medium))
            .foregroundStyle(p.onInk)
            .padding(.horizontal, 22)
            .frame(height: 56)
            .background(p.ink, in: Capsule())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

struct CategoryPills<T: Hashable>: View {
    let items: [(T, String)]
    @Binding var selection: T

    var body: some View {
        HStack(spacing: 8) {
            ForEach(items.indices, id: \.self) { i in
                let value = items[i].0
                Pill(title: items[i].1, selected: selection == value, height: 38) { selection = value }
            }
            Spacer()
        }
    }
}

// MARK: - Кофейня

struct CoffeeView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @State private var hot = true

    private var chair: Bool { model.chairMode && model.appointment != nil }

    var body: some View {
        let list = model.drinks.filter { $0.isHot == hot }
        let showBar = model.count(.drink) > 0 && !model.faults.kassaDown
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Title(text: "Кофейня", size: 28).padding(.top, 16)
                if chair, let a = model.appointment {
                    HStack(spacing: 4) {
                        Text("К креслу · \(model.longDate(a.date).lowercased()), \(a.time) ·")
                        Button("обычный заказ") { model.chairMode = false }.underline().buttonStyle(.plain)
                    }
                    .font(.ui(14))
                    .foregroundStyle(p.muted)
                    .padding(.top, 8)
                } else {
                    Caption(text: "\(model.address) · оплатите и заберите у стойки").padding(.top, 8)
                }
                if model.faults.kassaDown {
                    WarningBox(title: "Онлайн-заказ временно недоступен",
                               text: "Касса кофейни не на связи, поэтому заказ бариста не увидит. Закажите у стойки — баллы начислим по номеру телефона.")
                        .padding(.top, 16)
                }
                CategoryPills(items: [(true, "Горячие"), (false, "Холодные")] as [(Bool, String)], selection: $hot)
                    .padding(.top, 20)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12, alignment: .top), GridItem(.flexible(), spacing: 12, alignment: .top)],
                          alignment: .leading, spacing: 24) {
                    ForEach(list) { d in
                        let index = (model.drinks.firstIndex(of: d) ?? 0) + 1
                        ProductCard(label: String(format: "%02d / %d МЛ", index, d.ml),
                                    name: d.name, sub: d.note, price: d.price,
                                    image: d.image, symbol: "cup.and.saucer",
                                    qty: model.qty(of: d.id), canBuy: !model.faults.kassaDown,
                                    open: { model.push(.drink(d.id)) },
                                    plus: { model.add(kind: .drink, itemId: d.id, name: d.name, unitPrice: d.price) },
                                    minus: { model.removeOne(itemId: d.id) })
                    }
                }
                .padding(.top, 20)

                Color.clear.frame(height: showBar ? 90 : 16)
            }
            .padding(.horizontal, 24)
        }
        .scrollIndicators(.hidden)
        .screen()
        .overlay(alignment: .bottom) {
            if showBar {
                OrderBar(label: chair ? "К креслу" : "Заказ", count: model.count(.drink), total: model.total(.drink)) {
                    model.startPay(chair ? .chair : .coffee)
                }
            }
        }
        .animation(.easeOut(duration: 0.2), value: showBar)
    }
}

// MARK: - Настройка напитка

struct DrinkView: View {
    let drinkId: String
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State private var picks: [String: Int] = [:]
    @State private var note = ""

    var body: some View {
        if let d = model.drinks.first(where: { $0.id == drinkId }) {
            let groups = model.catalog.optionGroups(for: d)
            let extra = groups.reduce(0) { $0 + $1.options[picks[$1.id] ?? 0].extra }
            let chosen = groups.compactMap { g -> String? in
                let i = picks[g.id] ?? 0
                return i == 0 ? nil : g.options[i].title
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ProductStage(image: d.image, symbol: "cup.and.saucer", height: 330)
                        .overlay(alignment: .topLeading) { FloatingBack().padding(.leading, 20).padding(.top, 56) }

                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(d.ml) мл · \(d.isHot ? "горячий" : "холодный")").font(.ui(12)).foregroundStyle(p.dim)
                        Title(text: d.name).padding(.top, 6)
                        Caption(text: d.note).padding(.top, 6)

                        ForEach(groups) { g in
                            Caption(text: g.title).padding(.top, 26).padding(.bottom, 10)
                            FlowLayout(spacing: 8) {
                                ForEach(Array(g.options.enumerated()), id: \.offset) { i, o in
                                    Pill(title: o.title, detail: o.extra > 0 ? "+\(o.extra)" : nil,
                                         selected: (picks[g.id] ?? 0) == i) { picks[g.id] = i }
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Caption(text: "Комментарий бариста")
                            TextField("Например, погорячее", text: $note)
                                .font(.ui(16))
                                .padding(.bottom, 10)
                                .overlay(alignment: .bottom) { Rectangle().fill(p.stroke).frame(height: 1) }
                        }
                        .padding(.top, 26)
                    }
                    .padding(.horizontal, 28)
                    .padding(.top, 24)
                    .padding(.bottom, 24)
                }
            }
            .ignoresSafeArea(edges: .top)
            .screen()
            .bottomBar {
                Text(chosen.isEmpty ? "Классический рецепт" : chosen.joined(separator: " · "))
                    .font(.ui(13)).foregroundStyle(p.muted).multilineTextAlignment(.center)
                if model.faults.kassaDown {
                    Button("Онлайн-заказ временно недоступен") {}
                        .buttonStyle(PrimaryButton(kind: .soft, enabled: false))
                        .disabled(true)
                } else {
                    Button("Добавить · \(Fmt.rub(d.price + extra))") {
                        var opts = chosen
                        let n = note.trimmingCharacters(in: .whitespaces)
                        if !n.isEmpty { opts.append("«\(n)»") }
                        model.add(kind: .drink, itemId: d.id, name: d.name, options: opts, unitPrice: d.price + extra)
                        model.showToast("\(d.name) — в заказе")
                        dismiss()
                    }
                    .buttonStyle(PrimaryButton())
                }
            }
        } else {
            Text("Напиток не найден").screen()
        }
    }
}

// MARK: - Штуки

struct GoodsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @State private var category: Good.Category?
    private let goodsTabs: [(Good.Category?, String)] = [(nil, "Всё"), (.merch, "Мерч"), (.care, "Уход")]

    var body: some View {
        let list = model.goods.filter { category == nil || $0.category == category }
        let showBar = model.count(.good) > 0
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Title(text: "Штуки", size: 28).padding(.top, 16)
                Caption(text: "Мерч и уход — заберите на стойке или после стрижки").padding(.top, 8)
                CategoryPills(items: goodsTabs, selection: $category)
                    .padding(.top, 20)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12, alignment: .top), GridItem(.flexible(), spacing: 12, alignment: .top)],
                          alignment: .leading, spacing: 24) {
                    ForEach(list) { g in
                        let index = (model.goods.firstIndex(of: g) ?? 0) + 1
                        let needsChoice = g.sizes.count > 1
                        ProductCard(label: String(format: "%02d / %@", index, g.category == .care ? "УХОД" : "МЕРЧ"),
                                    name: g.name, sub: g.spec, price: g.price,
                                    image: g.image, symbol: g.symbol,
                                    qty: model.qty(of: g.id), canBuy: true,
                                    open: { model.push(.product(g.id)) },
                                    plus: {
                                        if needsChoice { model.push(.product(g.id)) }
                                        else { model.add(kind: .good, itemId: g.id, name: g.name, unitPrice: g.price) }
                                    },
                                    minus: { model.removeOne(itemId: g.id) })
                    }
                }
                .padding(.top, 20)

                Color.clear.frame(height: showBar ? 90 : 16)
            }
            .padding(.horizontal, 24)
        }
        .scrollIndicators(.hidden)
        .screen()
        .overlay(alignment: .bottom) {
            if showBar {
                OrderBar(label: "Корзина", count: model.count(.good), total: model.total(.good)) {
                    model.startPay(.goods)
                }
            }
        }
        .animation(.easeOut(duration: 0.2), value: showBar)
    }
}

// MARK: - Карточка товара

struct ProductView: View {
    let goodId: String
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State private var size: String?
    @State private var qty = 1
    @State private var tried = false

    var body: some View {
        if let g = model.goods.first(where: { $0.id == goodId }) {
            let needsSize = g.sizes.count > 1
            let ready = !needsSize || size != nil
            let label = (g.sizeLabel.isEmpty ? "Размер" : g.sizeLabel)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ProductStage(image: g.image, symbol: g.symbol, height: 400)
                        .overlay(alignment: .topLeading) { FloatingBack().padding(.leading, 20).padding(.top, 56) }

                    VStack(alignment: .leading, spacing: 0) {
                        Text(g.category.rawValue).font(.ui(12)).foregroundStyle(p.dim)
                        Title(text: g.name).padding(.top, 6)
                        Caption(text: g.spec).padding(.top, 6)
                        Text(Fmt.rub(g.price)).font(.display(26)).padding(.top, 14)
                        Text(g.about).font(.ui(15)).lineSpacing(4).padding(.top, 16)
                            .fixedSize(horizontal: false, vertical: true)

                        if !g.sizes.isEmpty || g.fit != nil {
                            HStack(alignment: .firstTextBaseline) {
                                Caption(text: label)
                                Spacer()
                                if let fit = g.fit { Text(fit).font(.ui(12)).foregroundStyle(p.muted).multilineTextAlignment(.trailing) }
                            }
                            .padding(.top, 28)
                        }
                        if needsSize {
                            FlowLayout(spacing: 8) {
                                ForEach(g.sizes, id: \.self) { s in
                                    Pill(title: s, selected: size == s) { size = s; tried = false }
                                }
                            }
                            .padding(.top, 12)
                            if tried && !ready {
                                Text("Выберите \(label.lowercased())").font(.ui(13)).foregroundStyle(p.err).padding(.top, 10)
                            }
                        }

                        Row("Количество") {
                            Stepper5(value: qty, minus: { qty = max(1, qty - 1) }, plus: { qty = min(9, qty + 1) }, filled: false)
                        }
                        .padding(.top, 28)
                        Row("Где забрать", subtitle: "На стойке администратора, \(model.address) — или после стрижки")
                    }
                    .padding(.horizontal, 28)
                    .padding(.top, 24)
                    .padding(.bottom, 24)
                }
            }
            .ignoresSafeArea(edges: .top)
            .screen()
            .bottomBar {
                Button(ready ? "В корзину · \(Fmt.rub(g.price * qty))" : "Выберите \(label.lowercased())") {
                    guard ready else {
                        withAnimation { tried = true }
                        return
                    }
                    model.add(kind: .good, itemId: g.id, name: g.name, options: size.map { [$0] } ?? [],
                              unitPrice: g.price, qty: qty)
                    model.showToast("\(g.name) — в корзине")
                    dismiss()
                }
                .buttonStyle(PrimaryButton(kind: ready ? .primary : .soft))
            }
        } else {
            Text("Товар не найден").screen()
        }
    }
}
