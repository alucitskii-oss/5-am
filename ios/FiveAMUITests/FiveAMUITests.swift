import XCTest

// UI-тесты: робот проходит приложение в демо-режиме, как клиент.
// Приложение запускается с аргументом -uitest: без заставки и без анимаций.

final class FiveAMUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uitest"]
        app.launch()
    }

    /// Приветствие → номер → согласие → код.
    private func signIn(code: String) {
        let start = app.buttons["Войти по номеру телефона"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()

        let phone = app.textFields["phone"]
        XCTAssertTrue(phone.waitForExistence(timeout: 5))
        phone.tap()
        phone.typeText("9161234567")

        app.descendants(matching: .any)["consent"].firstMatch.tap()
        app.buttons["Получить код"].tap()

        let field = app.textFields["code"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(code)
    }

    private func text(beginningWith prefix: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    func testNewClientBooksHaircut() {
        signIn(code: "1234")

        let name = app.textFields["name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Тест")
        app.buttons["Готово"].tap()

        let barberTab = app.buttons["Барбершоп"]
        XCTAssertTrue(barberTab.waitForExistence(timeout: 5))
        barberTab.tap()

        // Завтра: сегодня вечером свободного времени может не остаться.
        let tomorrow = app.buttons["day-1"]
        XCTAssertTrue(tomorrow.waitForExistence(timeout: 10))
        tomorrow.tap()

        // Сетка времени ленивая: кнопки появляются, только когда до них долистали.
        let slot = app.buttons.matching(identifier: "slot").firstMatch
        for _ in 0..<6 where !(slot.exists && slot.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(slot.waitForExistence(timeout: 5), "нет свободного времени")
        slot.tap()

        let book = app.buttons["book"]
        XCTAssertTrue(book.waitForExistence(timeout: 5))
        book.tap()

        XCTAssertTrue(text(beginningWith: "Вы записаны").waitForExistence(timeout: 10))
    }

    func testReturningClientSkipsName() {
        signIn(code: "1111")
        XCTAssertTrue(app.buttons["Барбершоп"].waitForExistence(timeout: 5), "постоянный клиент сразу на главной")
        XCTAssertFalse(app.textFields["name"].exists)
    }

    func testWrongCodeShowsError() {
        signIn(code: "0000")
        XCTAssertTrue(text(beginningWith: "Неверный код").waitForExistence(timeout: 5))
    }
}
