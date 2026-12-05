import SwiftUI
import UIKit

@main
struct FiveAMApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    init() {
        if AppConfig.isUITest { UIView.setAnimationsEnabled(false) }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environment(\.palette, model.palette)
                .preferredColorScheme(model.skin == "light" ? .light : .dark)
                .tint(model.palette.ink)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p

    var body: some View {
        ZStack {
            p.bg.ignoresSafeArea()
            switch model.stage {
            case .splash:
                SplashView()
                    .transition(.opacity)
            case .onboarding:
                OnboardingFlow()
                    .transition(.opacity)
            case .main:
                MainTabs()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.4), value: model.stage)
        .overlay(alignment: .top) { ToastView() }
        .onAppear {
            PushCenter.shared.setHandlers(
                token: { model.pushTokenReceived($0) },
                tap: { model.openTarget($0) }
            )
        }
    }
}

// MARK: - Основные вкладки

struct MainTabs: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ZStack(alignment: .bottom) {
            ForEach(Tab.allCases, id: \.self) { tab in
                TabStack(tab: tab)
                    .opacity(model.tab == tab ? 1 : 0)
                    .allowsHitTesting(model.tab == tab)
                    .accessibilityHidden(model.tab != tab)
            }
            if model.isAtRoot {
                FloatingTabBar()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.isAtRoot)
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }
}

struct TabStack: View {
    let tab: Tab
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationStack(path: model.path(for: tab)) {
            rootView
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    Color.clear.frame(height: FloatingTabBar.height)
                }
                .navigationDestination(for: Route.self) { route in
                    destination(route)
                }
        }
    }

    @ViewBuilder private var rootView: some View {
        switch tab {
        case .home: HomeView()
        case .barber: BarberView()
        case .coffee: CoffeeView()
        case .goods: GoodsView()
        case .chat: ChatView()
        }
    }

    @ViewBuilder private func destination(_ route: Route) -> some View {
        switch route {
        case .loyalty: LoyaltyView()
        case .profile: ProfileView()
        case .visits: VisitsView()
        case .place: PlaceView()
        case .inbox: InboxView()
        case .policy: PolicyView()
        case .deleteAccount: DeleteAccountView()
        case .deleted: DeletedView()
        case .master(let id): MasterView(barberId: id)
        case .drink(let id): DrinkView(drinkId: id)
        case .product(let id): ProductView(goodId: id)
        case .booked: BookedView()
        case .pay(let ctx): PayView(context: ctx)
        case .paid: PaidView()
        case .payFailed: PayFailedView()
        }
    }
}

struct FloatingTabBar: View {
    /// Сколько места меню занимает над нижним краем безопасной зоны.
    static let height: CGFloat = 72
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Tab.allCases, id: \.self) { tab in
                Button {
                    if model.tab == tab { model.popToRoot() } else { model.tab = tab }
                    if tab == .chat { model.unreadChat = false }
                } label: {
                    VStack(spacing: 4) {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: tab.symbol)
                                .font(.system(size: 19, weight: .light))
                            if tab == .chat && model.unreadChat {
                                Circle().fill(p.ink).frame(width: 6, height: 6).offset(x: 5, y: -2)
                            }
                            if tab == .coffee && model.count(.drink) > 0 {
                                badge(model.count(.drink))
                            }
                            if tab == .goods && model.count(.good) > 0 {
                                badge(model.count(.good))
                            }
                        }
                        .frame(height: 22)
                        Text(tab.title).font(.ui(10, .medium))
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundStyle(model.tab == tab ? p.ink : p.dim)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(model.tab == tab ? .isSelected : [])
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .background(p.glass, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(p.line, lineWidth: 1))
        .padding(.horizontal, 14)
        .padding(.bottom, 4)
    }

    private func badge(_ n: Int) -> some View {
        Text("\(n)")
            .font(.ui(9, .bold))
            .foregroundStyle(p.onInk)
            .frame(minWidth: 15, minHeight: 15)
            .background(p.ink, in: Capsule())
            .offset(x: 9, y: -4)
    }
}

/// Отступ снизу у корневых экранов, чтобы контент не прятался под плавающим меню.
struct TabBarSpacer: View {
    var body: some View { Color.clear.frame(height: 16) }
}

// MARK: - Тост

struct ToastView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p

    var body: some View {
        if let text = model.toast {
            Text(text)
                .font(.ui(14))
                .foregroundStyle(p.onInk)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(p.ink, in: Capsule())
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .onTapGesture { withAnimation { model.toast = nil } }
                .accessibilityAddTraits(.updatesFrequently)
        }
    }
}
