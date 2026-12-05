import SwiftUI
import UIKit

// MARK: - Палитра

/// Цвета экрана. Две темы: тёмная (по умолчанию) и светлая «слоновая кость».
/// Бордовая карта лояльности одинакова в обеих темах.
struct Palette {
    let bg: Color        // фон экрана
    let surface: Color   // карточки, поля
    let line: Color      // тонкие разделители
    let stroke: Color    // рамки кнопок
    let ink: Color       // основной текст и акцент
    let onInk: Color     // текст на акцентной кнопке
    let muted: Color     // второстепенный текст
    let dim: Color       // подсказки
    let err: Color
    let stage1: Color    // свет на «полке» товара
    let stage2: Color
    let glass: Color     // фон плавающего меню

    static let dark = Palette(
        bg: Color(hex: 0x111111), surface: Color(hex: 0x1E1E1E), line: Color(hex: 0x262626),
        stroke: Color(hex: 0x2E2E2E), ink: Color(hex: 0xD8C9B2), onInk: Color(hex: 0x111111),
        muted: Color(hex: 0x8C8273), dim: Color(hex: 0x6E665A), err: Color(hex: 0xC98A7A),
        stage1: Color(hex: 0x2B2521), stage2: Color(hex: 0x141211), glass: Color(hex: 0x262626).opacity(0.78)
    )

    static let ivory = Palette(
        bg: Color(hex: 0xF4EFE6), surface: Color(hex: 0xE9E2D5), line: Color(hex: 0xDED5C5),
        stroke: Color(hex: 0xCFC4B1), ink: Color(hex: 0x1D1A17), onInk: Color(hex: 0xF4EFE6),
        muted: Color(hex: 0x6F6456), dim: Color(hex: 0x958A7B), err: Color(hex: 0xA3402E),
        stage1: Color(hex: 0xFFFAF1), stage2: Color(hex: 0xE2D9C9), glass: Color(hex: 0xFFFCF6).opacity(0.85)
    )
}

enum Brand {
    static let bordeaux = Color(hex: 0x3A1E21)
    static let beige = Color(hex: 0xD8C9B2)
    static let beigeSoft = Color(hex: 0xC4B39A)
    static let black = Color(hex: 0x111111)
}

private struct PaletteKey: EnvironmentKey {
    static let defaultValue = Palette.dark
}

extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

// MARK: - Типографика

/// Заголовки и цифры — SF Pro Expanded Heavy капсом (замена широкому гротеску из брендбука).
/// Текст — SF Pro. Оба системные, с кириллицей.
extension Font {
    static func display(_ size: CGFloat) -> Font {
        .system(size: size, weight: .heavy).width(.expanded)
    }

    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
}

// MARK: - Формат денег и чисел

enum Fmt {
    static func rub(_ value: Int) -> String {
        number(value) + " ₽"
    }

    static func number(_ value: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = "\u{00A0}"
        f.locale = Locale(identifier: "ru_RU")
        return f.string(from: NSNumber(value: value)) ?? String(value)
    }

    /// 1 позиция, 2 позиции, 5 позиций
    static func plural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
        let n10 = n % 10, n100 = n % 100
        if n10 == 1 && n100 != 11 { return one }
        if (2...4).contains(n10) && !(12...14).contains(n100) { return few }
        return many
    }
}

// MARK: - Картинки товаров из брендбука

enum ProductImage {
    static func load(_ name: String) -> UIImage? {
        let file = name + ".jpg"
        if let img = UIImage(named: file, in: .main, with: nil) { return img }
        // Запасной вариант: ищем картинку во всех вложенных бандлах приложения.
        for bundle in Bundle.allBundles where bundle != .main {
            if let img = UIImage(named: file, in: bundle, with: nil) { return img }
        }
        return nil
    }
}
