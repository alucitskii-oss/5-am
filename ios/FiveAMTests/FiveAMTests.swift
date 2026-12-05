import XCTest
@testable import FiveAM

// Тесты логики: деньги, баллы, чаевые, даты по Москве, запись на демо-данных.
// Запуск: Xcode → Product → Test (⌘U) или xcodebuild test.

// MARK: - Форматирование

final class FormattingTests: XCTestCase {
    func testRubles() {
        XCTAssertEqual(Fmt.rub(5400), "5\u{00A0}400 ₽")
        XCTAssertEqual(Fmt.rub(280), "280 ₽")
        XCTAssertEqual(Fmt.number(1240), "1\u{00A0}240")
    }

    func testPlural() {
        let p = { (n: Int) in Fmt.plural(n, "балл", "балла", "баллов") }
        XCTAssertEqual(p(1), "балл")
        XCTAssertEqual(p(2), "балла")
        XCTAssertEqual(p(5), "баллов")
        XCTAssertEqual(p(11), "баллов")
        XCTAssertEqual(p(21), "балл")
        XCTAssertEqual(p(112), "баллов")
    }

    func testPhone() {
        XCTAssertEqual(PhoneFormat.digits("+7 (916) 123-45-67"), "9161234567")
        XCTAssertEqual(PhoneFormat.digits("89161234567"), "9161234567")
        XCTAssertEqual(PhoneFormat.digits("916123456789"), "9161234567", "лишние цифры отрезаются")
        XCTAssertEqual(PhoneFormat.pretty("9161234567"), "916 123-45-67")
        XCTAssertEqual(PhoneFormat.pretty("9161"), "916 1")
    }

    func testBirthdayMask() {
        XCTAssertEqual(NameView.birthdayMask("1503"), "15.03")
        XCTAssertEqual(NameView.birthdayMask("15"), "15")
        XCTAssertEqual(NameView.birthdayMask("15.03.1990"), "15.03")
    }
}

// MARK: - Даты по Москве

@MainActor
final class DateTests: XCTestCase {
    func testParseKeepsMoscowTime() throws {
        let d = try XCTUnwrap(Moscow.parse("2026-12-07T10:00:00+03:00"))
        XCTAssertEqual(Moscow.time(d), "10:00")
        XCTAssertEqual(Moscow.dayString(d), "2026-12-07")
        let utc = try XCTUnwrap(Moscow.parse("2026-12-07T07:00:00Z"))
        XCTAssertEqual(Moscow.time(utc), "10:00", "время из другого пояса показывается по Москве")
    }

    func testDayLabels() {
        let m = AppModel()
        XCTAssertTrue(m.longDate(m.days[0]).hasPrefix("Сегодня, "))
        XCTAssertTrue(m.longDate(m.days[1]).hasPrefix("Завтра, "))
        XCTAssertEqual(m.dayLabel(m.days[1]), "завтра")
        XCTAssertEqual(m.dayIndex(of: m.days[3]), 3)
    }

    func testStartDatePrefersServerDatetime() {
        let m = AppModel()
        let a = Appointment(id: "1", datetime: "2026-12-07T10:00:00+03:00", serviceId: "s1", serviceName: "Стрижка",
                            barberId: "danya", barberName: "Даня", date: Date(timeIntervalSince1970: 0), time: "99:99", price: 3100)
        XCTAssertEqual(m.startDate(of: a), Moscow.parse("2026-12-07T10:00:00+03:00"))
    }
}

// MARK: - Корзина и оплата

@MainActor
final class PaymentTests: XCTestCase {
    func testCartAddRemove() {
        let m = AppModel()
        m.add(kind: .drink, itemId: "d3", name: "Капучино", unitPrice: 280)
        m.add(kind: .drink, itemId: "d3", name: "Капучино", unitPrice: 280)
        m.add(kind: .drink, itemId: "d3", name: "Капучино", options: ["Овсяное"], unitPrice: 340)
        XCTAssertEqual(m.count(.drink), 3)
        XCTAssertEqual(m.lines(.drink).count, 2, "разные опции — разные строки")
        XCTAssertEqual(m.total(.drink), 900)
        m.removeOne(itemId: "d3")
        XCTAssertEqual(m.count(.drink), 2)
        XCTAssertEqual(m.count(.good), 0)
    }

    func testKassaDownBlocksCoffeeButNotGoods() {
        let m = AppModel()
        m.faults.kassaDown = true
        m.add(kind: .drink, itemId: "d1", name: "Эспрессо", unitPrice: 180)
        m.add(kind: .good, itemId: "g3", name: "Кепка", unitPrice: 3500)
        XCTAssertEqual(m.count(.drink), 0)
        XCTAssertEqual(m.count(.good), 1)
    }

    func testPointsCappedAt30PercentAndBalance() {
        let m = AppModel()
        m.balance = 300
        m.add(kind: .drink, itemId: "d3", name: "Капучино", unitPrice: 280, qty: 2)
        m.payUsePoints = false
        XCTAssertEqual(m.totals(.coffee).points, 0)
        m.payUsePoints = true
        let t = m.totals(.coffee)
        XCTAssertEqual(t.subtotal, 560)
        XCTAssertEqual(t.points, 168, "30% от 560")
        XCTAssertEqual(t.total, 392)
        XCTAssertEqual(t.earned, 20, "5% от 392 с округлением")
        m.balance = 100
        XCTAssertEqual(m.totals(.coffee).points, 100, "не больше баланса")
    }

    func testTipsOnlyForVisitRoundedToTen() {
        let m = AppModel()
        m.appointment = Appointment(serviceId: "s6", serviceName: "Стрижка + борода", barberId: "artem", barberName: "Артём",
                                    date: Date(), time: "10:00", price: 5400)
        m.payUsePoints = false
        m.payTipIndex = 0
        XCTAssertEqual(m.totals(.visit).tip, 0)
        m.payTipIndex = 1
        XCTAssertEqual(m.totals(.visit).tip, 270)
        m.payTipIndex = 2
        XCTAssertEqual(m.totals(.visit).tip, 540)
        XCTAssertEqual(m.totals(.visit).total, 5940)

        m.appointment?.price = 3100
        m.payTipIndex = 1
        XCTAssertEqual(m.totals(.visit).tip % 10, 0, "чаевые округляются до 10 ₽")

        m.add(kind: .drink, itemId: "d1", name: "Эспрессо", unitPrice: 180)
        XCTAssertEqual(m.totals(.coffee).tip, 0, "к кофе чаевые не добавляются")
    }
}

// MARK: - Запись на демо-данных

@MainActor
final class BookingTests: XCTestCase {
    func testPricesDependOnBarber() async {
        let m = AppModel()
        await m.loadCatalog()
        let s = try! XCTUnwrap(m.service("s1"))
        XCTAssertEqual(m.price(of: s, barberId: "artem"), 3500, "старший мастер")
        XCTAssertEqual(m.price(of: s, barberId: "danya"), 3100, "мастер")
        XCTAssertEqual(m.price(of: s, barberId: Barber.anyId), 3100, "любой — цена мастера")
        let exact = BarberService(id: "x", name: "x", note: nil, price: 1, seniorPrice: 2, prices: ["danya": 777])
        XCTAssertEqual(m.price(of: exact, barberId: "danya"), 777, "точная цена из YCLIENTS важнее")
    }

    func testDemoCodes() async {
        let mock = MockBackend()
        do {
            _ = try await mock.verify(phone: "79161234567", code: "0000")
            XCTFail("0000 должен давать ошибку")
        } catch ServiceError.badCode {
        } catch {
            XCTFail("неожиданная ошибка \(error)")
        }
        let returning = try? await mock.verify(phone: "79161234567", code: "1111")
        XCTAssertEqual(returning?.name, "Алексей")
        let newcomer = try? await mock.verify(phone: "79161234567", code: "1234")
        XCTAssertNotNil(newcomer)
        XCTAssertNil(newcomer?.name)
    }

    func testNoPastSlotsToday() async throws {
        let mock = MockBackend()
        let hour = Moscow.calendar.component(.hour, from: Date())
        let today = try await mock.freeTimes(barberId: Barber.anyId, serviceId: "s1", date: Date())
        for t in today {
            XCTAssertGreaterThan(Int(t.time.prefix(2)) ?? 0, hour, "\(t.time) уже прошло")
        }
        let tomorrow = Moscow.calendar.date(byAdding: .day, value: 1, to: Date())!
        let times = try await mock.freeTimes(barberId: Barber.anyId, serviceId: "s1", date: tomorrow)
        XCTAssertFalse(times.isEmpty)
        XCTAssertTrue(times.allSatisfy { MockBackend.slotTimes.contains($0.time) })
    }

    func testBookAndCancel() async throws {
        let m = AppModel()
        await m.loadCatalog()
        m.draftBarberId = "danya"
        m.draftServiceId = "s1"
        m.draftDay = 1
        await m.loadTimes()
        let slot = try XCTUnwrap(m.dayTimes.first)
        m.draftSlot = slot
        await m.confirmBooking()

        let a = try XCTUnwrap(m.appointment)
        XCTAssertEqual(a.barberName, "Даня")
        XCTAssertEqual(a.price, 3100)
        XCTAssertEqual(a.time, slot.time)
        XCTAssertEqual(m.paths[m.tab]?.last, .booked)
        XCTAssertNil(m.draftSlot)

        let list = try await m.booking.myAppointments()
        XCTAssertEqual(list.count, 1)
        try await m.booking.cancel(a)
        let after = try await m.booking.myAppointments()
        XCTAssertTrue(after.isEmpty)
    }

    func testSlotTakenShowsConflict() async throws {
        let m = AppModel()
        await m.loadCatalog()
        m.faults.slotTaken = true
        m.draftBarberId = "danya"
        m.draftDay = 1
        await m.loadTimes()
        let slot = try XCTUnwrap(m.dayTimes.first)
        m.draftSlot = slot
        await m.confirmBooking()

        XCTAssertNil(m.appointment)
        XCTAssertTrue(m.slotConflict)
        XCTAssertNil(m.draftSlot)
        XCTAssertFalse(m.dayTimes.contains(slot), "занятое время пропало из списка")
    }

    func testOfflineBookingShowsToast() async throws {
        let m = AppModel()
        await m.loadCatalog()
        m.draftDay = 1
        await m.loadTimes()
        m.draftSlot = try XCTUnwrap(m.dayTimes.first)
        m.faults.offline = true
        await m.confirmBooking()
        XCTAssertNil(m.appointment)
        XCTAssertEqual(m.toast, ServiceError.offline.localizedDescription)
    }
}
