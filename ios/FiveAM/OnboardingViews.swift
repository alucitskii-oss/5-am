import SwiftUI
import UIKit

// MARK: - Заставка: «5» → две точки → «am» → терновый круг

struct SplashView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @State private var showFive = false
    @State private var showDot1 = false
    @State private var showDot2 = false
    @State private var showAm = false
    @State private var ringDrawn: CGFloat = 0
    @State private var showThorns = false
    @State private var showTag = false

    var body: some View {
        ZStack {
            ZStack {
                Circle()
                    .trim(from: 0, to: ringDrawn)
                    .stroke(p.ink.opacity(0.5), lineWidth: 1)
                    .rotationEffect(.degrees(-90))
                    .frame(width: 280, height: 280)
                Circle()
                    .stroke(p.ink.opacity(0.35), style: StrokeStyle(lineWidth: 8, dash: [1.5, 14]))
                    .frame(width: 256, height: 256)
                    .opacity(showThorns ? 1 : 0)
                    .scaleEffect(showThorns ? 1 : 0.94)
            }

            VStack(spacing: 12) {
                Text("5")
                    .opacity(showFive ? 1 : 0)
                    .offset(y: showFive ? 0 : 16)
                VStack(spacing: 12) {
                    Rectangle().frame(width: 12, height: 12).scaleEffect(showDot1 ? 1 : 0)
                    Rectangle().frame(width: 12, height: 12).scaleEffect(showDot2 ? 1 : 0)
                }
                Text("am")
                    .opacity(showAm ? 1 : 0)
                    .offset(y: showAm ? 0 : -16)
            }
            .font(.system(size: 64, weight: .bold))

            VStack {
                Spacer()
                Text("BARBER · COFFEE · CULTURE")
                    .font(.ui(12, .medium))
                    .tracking(3)
                    .foregroundStyle(p.muted)
                    .opacity(showTag ? 1 : 0)
                    .padding(.bottom, 48)
            }
        }
        .foregroundStyle(p.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(p.bg.ignoresSafeArea())
        .contentShape(Rectangle())
        .onTapGesture { model.stage = .onboarding }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("5:am. Барбершоп, кофейня и культура")
        .accessibilityAddTraits(.isButton)
        .task { await play() }
    }

    private func play() async {
        if AppConfig.isUITest {
            model.stage = .onboarding
            return
        }
        if UIAccessibility.isReduceMotionEnabled {
            showFive = true; showDot1 = true; showDot2 = true; showAm = true
            ringDrawn = 1; showThorns = true; showTag = true
            try? await Task.sleep(nanoseconds: 1_500_000_000)
        } else {
            await step(0.3) { withAnimation(.easeOut(duration: 0.7)) { showFive = true } }
            await step(0.95) { withAnimation(.spring(response: 0.35, dampingFraction: 0.55)) { showDot1 = true } }
            await step(0.17) { withAnimation(.spring(response: 0.35, dampingFraction: 0.55)) { showDot2 = true } }
            await step(0.25) { withAnimation(.easeOut(duration: 0.7)) { showAm = true } }
            await step(0.25) { withAnimation(.timingCurve(0.4, 0, 0.2, 1, duration: 1.6)) { ringDrawn = 1 } }
            await step(0.5) { withAnimation(.easeOut(duration: 1.2)) { showThorns = true; showTag = true } }
            try? await Task.sleep(nanoseconds: 1_200_000_000)
        }
        if model.stage == .splash { model.stage = .onboarding }
    }

    private func step(_ seconds: Double, _ action: () -> Void) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        action()
    }
}

// MARK: - Регистрация: приветствие → телефон → код → имя

struct OnboardingFlow: View {
    enum Step { case welcome, phone, code, name }
    @State private var step: Step = .welcome
    @State private var forward = true
    @State private var showPolicy = false

    var body: some View {
        ZStack {
            switch step {
            case .welcome:
                WelcomeView { go(.phone) }
                    .transition(slide)
            case .phone:
                PhoneView(back: { go(.welcome, forward: false) }, next: { go(.code) }, policy: { showPolicy = true })
                    .transition(slide)
            case .code:
                CodeView(back: { go(.phone, forward: false) }, next: { go(.name) })
                    .transition(slide)
            case .name:
                NameView(back: { go(.code, forward: false) })
                    .transition(slide)
            }
        }
        .sheet(isPresented: $showPolicy) {
            PolicySheet()
        }
    }

    private var slide: AnyTransition {
        .asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                    removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity))
    }

    private func go(_ s: Step, forward: Bool = true) {
        self.forward = forward
        withAnimation(.easeInOut(duration: 0.3)) { step = s }
    }
}

struct WelcomeView: View {
    let next: () -> Void
    @Environment(\.palette) private var p
    @State private var shown = false

    private let points = ["Запись к мастеру за 10 секунд",
                          "Кофе без очереди — или прямо к креслу",
                          "Баллы за стрижки, кофе и мерч"]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                ThornRing(color: p.ink).frame(width: 300, height: 300)
                LogoMark(size: 60)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 340)

            Title(text: "Барбершоп,\nкофейня и мерч", size: 28)

            VStack(spacing: 0) {
                ForEach(Array(points.enumerated()), id: \.offset) { i, text in
                    VStack(spacing: 0) {
                        Hairline()
                        HStack(spacing: 16) {
                            Text(String(format: "%02d", i + 1)).foregroundStyle(p.dim)
                            Text(text)
                            Spacer()
                        }
                        .font(.ui(15))
                        .padding(.vertical, 12)
                    }
                    .opacity(shown ? 1 : 0)
                    .offset(y: shown ? 0 : 8)
                    .animation(.easeOut(duration: 0.5).delay(0.15 + Double(i) * 0.1), value: shown)
                }
            }
            .padding(.top, 20)

            Spacer(minLength: 24)

            Button("Войти по номеру телефона", action: next)
                .buttonStyle(PrimaryButton())
            Text("Уже были у нас? Войдите тем же номером —\nвизиты и баллы подтянутся сами")
                .font(.ui(13))
                .foregroundStyle(p.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.top, 14)
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 12)
        .screen()
        .onAppear { shown = true }
    }
}

struct PhoneView: View {
    let back: () -> Void
    let next: () -> Void
    let policy: () -> Void
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @State private var consent = false
    @FocusState private var focused: Bool

    private var digits: String { model.phoneDigits }
    private var startsWrong: Bool { !digits.isEmpty && digits.first != "9" }
    private var ok: Bool { digits.count == 10 && !startsWrong && consent }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            BackButton(onTap: back)
            Title(text: "Ваш номер", size: 28).padding(.top, 32)
            Caption(text: "Пришлём код в СМС. Если вы уже были в 5:am, подтянем визиты и баллы", size: 15)
                .padding(.top, 12)

            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("+7").foregroundStyle(p.muted)
                TextField("900 000-00-00", text: Binding(
                    get: { PhoneFormat.pretty(model.phoneDigits) },
                    set: { model.phoneDigits = PhoneFormat.digits($0) }
                ))
                .keyboardType(.phonePad)
                .textContentType(.telephoneNumber)
                .focused($focused)
                .monospacedDigit()
                .accessibilityLabel("Номер телефона")
                .accessibilityIdentifier("phone")
            }
            .font(.system(size: 30))
            .padding(.bottom, 12)
            .overlay(alignment: .bottom) { Rectangle().fill(startsWrong ? p.err : p.stroke).frame(height: 1) }
            .padding(.top, 44)

            Text("Номер должен начинаться с 9")
                .font(.ui(13))
                .foregroundStyle(p.err)
                .padding(.top, 10)
                .opacity(startsWrong ? 1 : 0)

            Spacer()

            Button { consent.toggle() } label: {
                HStack(alignment: .top, spacing: 12) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(consent ? p.ink : Color.clear)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(consent ? p.ink : p.stroke, lineWidth: 1))
                        .overlay {
                            if consent {
                                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(p.onInk)
                            }
                        }
                        .frame(width: 22, height: 22)
                    Text("Соглашаюсь на обработку персональных данных и с политикой конфиденциальности")
                        .font(.ui(13))
                        .foregroundStyle(p.muted)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("consent")
            .accessibilityAddTraits(.isToggle)
            .accessibilityValue(consent ? "отмечено" : "не отмечено")

            UnderlineLink(title: "Открыть политику", action: policy)
                .padding(.leading, 34)
                .padding(.bottom, 12)

            Button {
                focused = false
                Task { if await model.requestCode() { next() } }
            } label: {
                if model.authBusy { ProgressView().tint(p.onInk) } else { Text("Получить код") }
            }
            .buttonStyle(PrimaryButton(enabled: ok && !model.authBusy))
            .disabled(!ok || model.authBusy)
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 12)
        .screen()
        .onAppear { focused = true }
    }
}

enum PhoneFormat {
    static func digits(_ s: String) -> String {
        var d = s.filter(\.isNumber)
        if d.count == 11 && (d.first == "7" || d.first == "8") { d.removeFirst() }
        return String(d.prefix(10))
    }

    /// 9161234567 → 916 123-45-67
    static func pretty(_ d: String) -> String {
        let c = Array(d)
        var out = ""
        for (i, ch) in c.enumerated() {
            if i == 3 { out += " " }
            if i == 6 || i == 8 { out += "-" }
            out.append(ch)
        }
        return out
    }
}

struct CodeView: View {
    let back: () -> Void
    let next: () -> Void
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @State private var code = ""
    @State private var secondsLeft = 42
    @State private var tries = 3
    @State private var message: String?
    @State private var isError = false
    @State private var shake: CGFloat = 0
    @FocusState private var focused: Bool

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            BackButton(onTap: back)
            Title(text: "Код из СМС", size: 28).padding(.top, 32)
            HStack(spacing: 4) {
                Text("Отправили на +7 \(PhoneFormat.pretty(model.phoneDigits)) ·")
                Button("Изменить", action: back).underline().foregroundStyle(p.ink)
            }
            .font(.ui(15))
            .foregroundStyle(p.muted)
            .padding(.top, 12)

            ZStack {
                TextField("", text: $code)
                    .keyboardType(.numberPad)
                    .textContentType(.oneTimeCode)
                    .focused($focused)
                    .foregroundStyle(.clear)
                    .tint(.clear)
                    .accessibilityLabel("Код из СМС, 4 цифры")
                    .accessibilityIdentifier("code")
                    .onChange(of: code) { _, new in
                        let d = String(new.filter(\.isNumber).prefix(4))
                        if d != new { code = d; return }
                        if d.count == 4 { check(d) }
                    }
                HStack(spacing: 12) {
                    ForEach(0..<4, id: \.self) { i in
                        let ch = i < code.count ? String(Array(code)[i]) : ""
                        Text(ch)
                            .font(.system(size: 30, weight: .medium))
                            .monospacedDigit()
                            .frame(maxWidth: .infinity)
                            .frame(height: 72)
                            .background(p.surface, in: RoundedRectangle(cornerRadius: 16))
                            .overlay(RoundedRectangle(cornerRadius: 16)
                                .stroke(isError ? p.err : (i == code.count && focused ? p.ink : Color.clear), lineWidth: 1))
                    }
                }
                .allowsHitTesting(false)
                .offset(x: shake)
            }
            .contentShape(Rectangle())
            .onTapGesture { focused = true }
            .padding(.top, 44)

            Text(message ?? (model.isDemo ? "Для показа: любые 4 цифры — новый клиент, 1111 — постоянный, 0000 — ошибка" : "Код придёт в течение минуты"))
                .font(.ui(14))
                .foregroundStyle(isError ? p.err : p.muted)
                .padding(.top, 20)

            Spacer()

            VStack(spacing: 4) {
                if tries == 0 {
                    WarningBox(title: "Попытки закончились", text: "Запросите новый код — старый больше не подойдёт")
                        .padding(.bottom, 12)
                }
                if secondsLeft > 0 && tries > 0 {
                    Text("Новый код можно запросить через 0:\(String(format: "%02d", secondsLeft))")
                        .font(.ui(14)).foregroundStyle(p.dim)
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, 8)
                } else {
                    Button("Отправить код ещё раз") { resend() }
                        .buttonStyle(PrimaryButton(kind: .ghost))
                        .foregroundStyle(p.ink)
                }
            }
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 12)
        .screen()
        .onAppear { focused = true }
        .onReceive(timer) { _ in if secondsLeft > 0 { secondsLeft -= 1 } }
    }

    private func check(_ d: String) {
        guard tries > 0, !model.authBusy else { return }
        Task {
            do {
                try await model.verifyCode(d)
                isError = false
                focused = false
                if !model.isReturning { next() }
            } catch ServiceError.badCode {
                tries -= 1
                isError = true
                message = tries > 0
                    ? "Неверный код. Осталось \(tries) \(Fmt.plural(tries, "попытка", "попытки", "попыток"))"
                    : "Неверный код"
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                withAnimation(.default) { shake = 10 }
                withAnimation(.spring(response: 0.2, dampingFraction: 0.2).delay(0.1)) { shake = 0 }
                try? await Task.sleep(nanoseconds: 700_000_000)
                code = ""
            } catch {
                isError = true
                message = error.localizedDescription
                code = ""
            }
        }
    }

    private func resend() {
        Task { _ = await model.requestCode() }
        secondsLeft = 59
        tries = 3
        isError = false
        code = ""
        message = "Отправили новый код"
        focused = true
    }
}

struct NameView: View {
    let back: () -> Void
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @FocusState private var nameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                BackButton(onTap: back)
                Spacer()
                Text("Последний шаг").font(.ui(13)).foregroundStyle(p.dim)
            }
            Title(text: "Как к вам\nобращаться?", size: 28).padding(.top, 32)
            Caption(text: "Так вас будут встречать мастера и бариста", size: 15).padding(.top, 12)

            field(label: "Имя") {
                TextField("Алексей", text: $model.name)
                    .textContentType(.givenName)
                    .focused($nameFocused)
                    .accessibilityIdentifier("name")
            }
            .padding(.top, 44)

            field(label: "День рождения · необязательно",
                  hint: "Пришлём подарок от 5:am. Год не нужен") {
                TextField("ДД.ММ", text: Binding(
                    get: { model.birthday },
                    set: { model.birthday = Self.birthdayMask($0) }
                ))
                .keyboardType(.numberPad)
                .monospacedDigit()
            }
            .padding(.top, 32)

            Spacer()

            let ok = !model.name.trimmingCharacters(in: .whitespaces).isEmpty
            Button("Готово") { model.finishOnboarding() }
                .buttonStyle(PrimaryButton(enabled: ok))
                .disabled(!ok)
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 12)
        .screen()
        .onAppear { nameFocused = true }
    }

    private func field<F: View>(label: String, hint: String? = nil, @ViewBuilder _ input: () -> F) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(label).font(.ui(14)).foregroundStyle(p.muted)
            input()
                .font(.ui(22))
                .padding(.bottom, 10)
                .overlay(alignment: .bottom) { Rectangle().fill(p.stroke).frame(height: 1) }
            if let hint { Text(hint).font(.ui(13)).foregroundStyle(p.dim) }
        }
    }

    static func birthdayMask(_ s: String) -> String {
        let d = String(s.filter(\.isNumber).prefix(4))
        if d.count <= 2 { return d }
        return String(d.prefix(2)) + "." + String(d.dropFirst(2))
    }
}
