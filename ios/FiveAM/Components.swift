import SwiftUI
import UIKit

// MARK: - Экран: фон, цвет текста, скрытая системная навигация

struct ScreenModifier: ViewModifier {
    @Environment(\.palette) private var p

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(p.bg.ignoresSafeArea())
            .foregroundStyle(p.ink)
            .toolbar(.hidden, for: .navigationBar)
    }
}

extension View {
    func screen() -> some View { modifier(ScreenModifier()) }

    /// Нижняя панель с действием (кнопка «Записаться», «Оплатить»…).
    func bottomBar<C: View>(@ViewBuilder _ content: @escaping () -> C) -> some View {
        modifier(BottomBarModifier(bar: content))
    }
}

struct BottomBarModifier<Bar: View>: ViewModifier {
    @Environment(\.palette) private var p
    let bar: () -> Bar

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 10) { bar() }
                .padding(.horizontal, 24)
                .padding(.top, 14)
                .padding(.bottom, 10)
                .background(
                    LinearGradient(colors: [p.bg.opacity(0), p.bg, p.bg], startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea()
                )
        }
    }
}

// MARK: - Логотип «5 : am»

struct LogoMark: View {
    var size: CGFloat = 15
    @Environment(\.palette) private var p

    var body: some View {
        VStack(spacing: size * 0.12) {
            Text("5")
            VStack(spacing: size * 0.12) {
                Rectangle().frame(width: size * 0.16, height: size * 0.16)
                Rectangle().frame(width: size * 0.16, height: size * 0.16)
            }
            Text("am")
        }
        .font(.system(size: size, weight: .bold))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("5:am")
    }
}

// MARK: - Терновый круг (вторичная графика брендбука)

struct ThornRing: View {
    var color: Color
    var spinning = true
    @State private var angle: Double = 0

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width, geo.size.height)
            ZStack {
                Circle().stroke(color.opacity(0.25), lineWidth: 1)
                    .frame(width: s * 0.93, height: s * 0.93)
                Circle().stroke(color.opacity(0.18), style: StrokeStyle(lineWidth: s * 0.027, dash: [1.5, s * 0.045]))
                    .frame(width: s * 0.86, height: s * 0.86)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .rotationEffect(.degrees(angle))
        }
        .accessibilityHidden(true)
        .onAppear {
            guard spinning, !UIAccessibility.isReduceMotionEnabled else { return }
            withAnimation(.linear(duration: 60).repeatForever(autoreverses: false)) { angle = 360 }
        }
    }
}

// MARK: - Аватар-заглушка: человечек с укладкой и бородой

struct BarberAvatarShape: View {
    var color: Color
    var background: Color

    var body: some View {
        Canvas { ctx, size in
            let k = min(size.width, size.height) / 24
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }

            var hair = Path()
            hair.move(to: pt(7.4, 8))
            hair.addCurve(to: pt(12.5, 2.7), control1: pt(7.1, 4.8), control2: pt(9.2, 2.6))
            hair.addCurve(to: pt(17.1, 6.4), control1: pt(15.3, 2.8), control2: pt(17.2, 4.2))
            hair.addCurve(to: pt(16.7, 7.8), control1: pt(17.1, 6.9), control2: pt(17.0, 7.4))
            hair.addCurve(to: pt(14.3, 6.3), control1: pt(16.2, 6.9), control2: pt(15.4, 6.4))
            hair.addCurve(to: pt(8.2, 6.3), control1: pt(12.3, 6.8), control2: pt(10.0, 6.8))
            hair.addCurve(to: pt(7.4, 8), control1: pt(7.8, 6.8), control2: pt(7.6, 7.3))
            hair.closeSubpath()
            ctx.fill(hair, with: .color(color))

            var face = Path()
            face.move(to: pt(7.4, 8)); face.addLine(to: pt(7.4, 12.1))
            face.move(to: pt(16.7, 7.8)); face.addLine(to: pt(16.7, 12.1))
            face.move(to: pt(7.3, 9.6))
            face.addCurve(to: pt(7.3, 11.6), control1: pt(5.9, 9.2), control2: pt(5.9, 11.4))
            face.move(to: pt(16.8, 9.6))
            face.addCurve(to: pt(16.8, 11.6), control1: pt(18.2, 9.2), control2: pt(18.2, 11.4))
            ctx.stroke(face, with: .color(color), lineWidth: 1.1 * k)

            var beard = Path()
            beard.move(to: pt(7.4, 12))
            beard.addCurve(to: pt(12, 13.5), control1: pt(8.4, 13), control2: pt(10, 13.5))
            beard.addCurve(to: pt(16.7, 11.9), control1: pt(14, 13.5), control2: pt(15.6, 13))
            beard.addCurve(to: pt(12, 18.3), control1: pt(16.7, 15.7), control2: pt(14.7, 18.3))
            beard.addCurve(to: pt(7.4, 12), control1: pt(9.3, 18.3), control2: pt(7.4, 15.7))
            beard.closeSubpath()
            ctx.fill(beard, with: .color(color))

            var mouth = Path()
            mouth.move(to: pt(10.4, 14.5))
            mouth.addQuadCurve(to: pt(13.6, 14.5), control: pt(12, 14.0))
            ctx.stroke(mouth, with: .color(background), lineWidth: 1 * k)

            var body = Path()
            body.move(to: pt(3.8, 22.6))
            body.addCurve(to: pt(20.2, 22.6), control1: pt(4.7, 20), control2: pt(15.6, 17.3))
            ctx.stroke(body, with: .color(color), lineWidth: 1.1 * k)
        }
        .accessibilityHidden(true)
    }
}

struct AvatarCircle: View {
    var size: CGFloat = 44
    @Environment(\.palette) private var p

    var body: some View {
        ZStack(alignment: .bottom) {
            Circle().fill(p.surface)
            BarberAvatarShape(color: p.ink, background: p.surface)
                .frame(width: size * 0.82, height: size * 0.82)
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

// MARK: - Тексты

struct Title: View {
    let text: String
    var size: CGFloat = 22

    var body: some View {
        Text(text)
            .font(.display(size))
            .textCase(.uppercase)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

struct Caption: View {
    let text: String
    var size: CGFloat = 14
    @Environment(\.palette) private var p

    var body: some View {
        Text(text)
            .font(.ui(size))
            .foregroundStyle(p.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct Hairline: View {
    @Environment(\.palette) private var p
    var body: some View { Rectangle().fill(p.line).frame(height: 1) }
}

// MARK: - Строка списка

struct Row<Trailing: View>: View {
    let title: String
    var subtitle: String?
    var trailing: Trailing
    @Environment(\.palette) private var p

    init(_ title: String, subtitle: String? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing()
    }

    var body: some View {
        VStack(spacing: 0) {
            Hairline()
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.ui(16))
                    if let subtitle {
                        Text(subtitle).font(.ui(14)).foregroundStyle(p.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                trailing
            }
            .padding(.vertical, 18)
        }
        .contentShape(Rectangle())
    }
}

extension Row where Trailing == EmptyView {
    init(_ title: String, subtitle: String? = nil) {
        self.init(title, subtitle: subtitle) { EmptyView() }
    }
}

struct Chevron: View {
    @Environment(\.palette) private var p
    var body: some View {
        Image(systemName: "arrow.right").font(.system(size: 14, weight: .light)).foregroundStyle(p.muted)
    }
}

// MARK: - Кнопки

struct PrimaryButton: ButtonStyle {
    enum Kind { case primary, soft, danger, ghost }
    var kind: Kind = .primary
    var enabled = true
    @Environment(\.palette) private var p

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.ui(16, .medium))
            .frame(maxWidth: .infinity)
            .frame(height: kind == .ghost ? 44 : 56)
            .foregroundStyle(foreground)
            .background(background, in: Capsule())
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed && enabled ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }

    private var foreground: Color {
        guard enabled else { return p.dim }
        switch kind {
        case .primary: return p.onInk
        case .soft: return p.ink
        case .danger: return .white
        case .ghost: return p.muted
        }
    }

    private var background: Color {
        guard enabled else { return p.line }
        switch kind {
        case .primary: return p.ink
        case .soft: return p.surface
        case .danger: return p.err
        case .ghost: return .clear
        }
    }
}

struct Pill: View {
    let title: String
    var detail: String?
    let selected: Bool
    var height: CGFloat = 44
    let action: () -> Void
    @Environment(\.palette) private var p

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title).font(.ui(15))
                if let detail { Text(detail).font(.ui(12)).opacity(0.7) }
            }
            .padding(.horizontal, 16)
            .frame(minWidth: 52, minHeight: height)
            .foregroundStyle(selected ? p.onInk : p.ink)
            .background(selected ? p.ink : Color.clear, in: Capsule())
            .overlay(Capsule().stroke(selected ? p.ink : p.stroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct UnderlineLink: View {
    let title: String
    let action: () -> Void
    @Environment(\.palette) private var p

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.ui(15, .medium))
                .padding(.vertical, 8)
                .overlay(alignment: .bottom) { Rectangle().fill(p.ink.opacity(0.35)).frame(height: 1) }
        }
        .buttonStyle(.plain)
    }
}

struct BackButton: View {
    var onTap: (() -> Void)?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button {
            if let onTap { onTap() } else { dismiss() }
        } label: {
            Image(systemName: "arrow.left")
                .font(.system(size: 18, weight: .light))
                .frame(width: 44, height: 44, alignment: .leading)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Назад")
    }
}

/// Круглая кнопка «назад» поверх фото.
struct FloatingBack: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button { dismiss() } label: {
            Image(systemName: "arrow.left")
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(Brand.beige)
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial, in: Circle())
                .environment(\.colorScheme, .dark)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Назад")
    }
}

struct Stepper5: View {
    let value: Int
    let minus: () -> Void
    let plus: () -> Void
    var filled = true
    @Environment(\.palette) private var p

    var body: some View {
        HStack(spacing: 0) {
            Button(action: minus) { Text("−").frame(width: 32, height: 36) }.accessibilityLabel("Меньше")
            Text("\(value)").font(.ui(14, .semibold)).frame(minWidth: 16).monospacedDigit()
            Button(action: plus) { Text("+").frame(width: 32, height: 36) }.accessibilityLabel("Больше")
        }
        .buttonStyle(.plain)
        .font(.ui(18))
        .foregroundStyle(filled ? p.onInk : p.ink)
        .background(filled ? p.ink : Color.clear, in: Capsule())
        .overlay(Capsule().stroke(filled ? Color.clear : p.stroke, lineWidth: 1))
    }
}

// MARK: - Предупреждение

struct WarningBox: View {
    let title: String
    let text: String
    var tone: Color?
    @Environment(\.palette) private var p

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.ui(14, .medium))
            Text(text).font(.ui(13)).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(tone ?? p.err, lineWidth: 1))
    }
}

// MARK: - Сцена товара (тёмная «полка» как на рендерах брендбука)

struct ProductStage: View {
    let image: String?
    let symbol: String
    /// nil — высоту задаёт родитель (например, через aspectRatio в карточке).
    var height: CGFloat? = nil
    @Environment(\.palette) private var p

    var body: some View {
        // Пустой слой задаёт размер, картинка лежит поверх и обрезается —
        // так широкая фотография не раздвигает сетку.
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .overlay {
                if let image, let ui = ProductImage.load(image) {
                    Color(hex: 0x101010)
                    Image(uiImage: ui).resizable().scaledToFill()
                } else {
                    RadialGradient(colors: [p.stage1, p.stage2], center: UnitPoint(x: 0.5, y: 0.2),
                                   startRadius: 0, endRadius: height ?? 260)
                    Image(systemName: symbol)
                        .font(.system(size: (height ?? 200) * 0.28, weight: .ultraLight))
                        .foregroundStyle(p.ink.opacity(0.85))
                }
            }
            .clipped()
    }
}

// MARK: - Перенос «таблеток» по строкам

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, width: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += s.width + spacing
            rowHeight = max(rowHeight, s.height)
            width = max(width, x - spacing)
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowHeight = max(rowHeight, s.height)
        }
    }
}
