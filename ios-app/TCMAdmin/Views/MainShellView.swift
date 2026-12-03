import SwiftUI

@MainActor
public struct MainShellView: View {
    @State private var isMenuShowing = false
    @State private var selectedTab = 0
    @Bindable private var router = Router.shared
    var networkMonitor = NetworkMonitor.shared
    private var session = SessionManager.shared
    
    public init() {
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor(Color.surface)
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }
    

    private var tabSelectionBinding: Binding<Int> {
        Binding(
            get: { selectedTab },
            set: { newValue in
                if newValue == selectedTab {
                    NotificationCenter.default.post(name: NSNotification.Name("TabDoubleTapped"), object: nil)
                }
                selectedTab = newValue
            }
        )
    }
    
    public var body: some View {
        ZStack(alignment: .leading) {
            NavigationStack(path: $router.navPath) {
                // 主 Tab 导航区
                TabView(selection: tabSelectionBinding) {
                    // Tab 1: 库存
                    InventoryView()
                        .tabItem {
                            Label("库存查询", systemImage: "archivebox")
                        }
                        .tag(0)
                    
                    // Tab 2: 斗谱
                    HerbsView()
                        .tabItem {
                            Label("斗谱", systemImage: "square.grid.2x2")
                        }
                        .tag(1)
                    
                    // Tab 3: 加工
                    ProcessingView()
                        .tabItem {
                            Label("加工", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .tag(2)
                    
                    // Tab 4: 包裹
                    PackagesView()
                        .tabItem {
                            Label("包裹", systemImage: "bag")
                        }
                        .tag(3)
                    
                    // Tab 5: 我的
                    ProfileView()
                        .tabItem {
                            Label("我的", systemImage: "person.crop.circle")
                        }
                        .tag(4)
                }
                .safeAreaInset(edge: .top) {
                    if !networkMonitor.isConnected {
                        HStack(spacing: 6) {
                            Image(systemName: "wifi.slash")
                                .scaledFont(12)
                            Text("当前网络不可用，请检查网络设置")
                                .scaledFont(12, weight: .medium)
                        }
                        .foregroundStyle(Color.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(Color.danger)
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    // 中间：标题 (强制居中)
                    ToolbarItem(placement: .principal) {
                        Text(navTitle(for: selectedTab))
                            .font(.headline)
                            .foregroundStyle(Color.ink)
                    }
                    
                    // 左侧：菜单按钮
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button(action: {
                            withAnimation(.easeInOut(duration: 0.22)) {
                                isMenuShowing.toggle()
                            }
                        }) {
                            Image(systemName: "line.3.horizontal")
                                .foregroundStyle(Color.ink)
                        }
                    }
                    
                    // 右侧：全局门店切换 (全局管理员，独立槽位与间距避免和扫码合并) + 扫码按钮
                    if session.isSuperAdmin && !session.stores.isEmpty {
                        if #available(iOS 26.0, *) {
                            ToolbarItem(placement: .navigationBarTrailing) {
                                StoreSwitcherToolbarButton()
                            }
                            .sharedBackgroundVisibility(.hidden)
                            ToolbarSpacer(.fixed, placement: .navigationBarTrailing)
                        } else {
                            ToolbarItem(placement: .navigationBarTrailing) {
                                StoreSwitcherToolbarButton()
                            }
                        }
                    }
                    
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button(action: {
                            router.presentScanner()
                        }) {
                            Image(systemName: "qrcode.viewfinder")
                                .foregroundStyle(Color.appPrimary)
                        }
                    }
                }
                // 抽屉打开时禁用底层手势
                .disabled(isMenuShowing)
                .background(SwipeBackEnabler())
                
                .navigationDestination(for: AppRoute.self) { route in
                    switch route {
                case .prescriptions:
                    PrescriptionsView()
                case .prescriptionDetail(let id):
                    PrescriptionDetailView(id: id)
                case .prescriptionEdit(let id):
                    PrescriptionEditView(id: id)
                case .e6Imports:
                    E6ImportsView()
                case .e6ImportDetail(let id):
                    E6ImportDetailView(id: id)
                case .workflowOperation(let planId, let planCode):
                    WorkflowOperationView(planId: planId, planCode: planCode)
                case .packageDetail(let id):
                    PackageDetailView(id: id)
                case .packageVerify(let code):
                    PackageVerifyView(initialCode: code)
                case .herbLocationAssign(let location):
                    HerbLocationAssignView(location: location)
                case .inventoryDetail(let item):
                    InventoryDetailView(item: item)
                case .stocktaking:
                    StocktakingView()
                case .stocktakingDetail(let checkId):
                    StocktakingDetailView(checkId: checkId)
                case .differences:
                    DifferencesView()
                case .transfers:
                    TransfersView()
                case .transferDetail(let id):
                    TransferDetailView(id: id)
                case .settings:
                    SettingsView()
                case .securityPrivacy:
                    SecurityPrivacyView()
                case .themeAppearance:
                    ThemeAppearanceView()
                case .notificationSound:
                    NotificationSoundView()
                case .about:
                    AboutView()
                case .profileDetail:
                    ProfileDetailView()
                }
            }
            }
            .overlay(alignment: .leading) {
                SideMenuView(isShowing: $isMenuShowing, selectedTab: $selectedTab)
            }
            
            // 将扫码框作为最高层级的 ZStack 子视图直接覆盖在整个 App 之上，
            // 彻底绕过 iOS 系统级 fullScreenCover 的所有动画 bug 和白边（安全区塌陷）问题
            if router.isScannerPresented {
                LiveScannerView(enableOCR: router.scannerEnableOCR)
                    .transition(.opacity.animation(.easeIn(duration: 0.15)))
                    .zIndex(100)
            }
        }

        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("SearchInventoryByBarcode"))) { _ in
            self.selectedTab = 0
            self.router.popToRoot()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("SwitchMainTab"))) { notif in
            if let tab = notif.object as? Int {
                self.selectedTab = tab
                self.router.popToRoot()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            // 回到前台时清除桌面角标
            UNUserNotificationCenter.current().setBadgeCount(0) { _ in }
        }
        .task {
            await SessionManager.shared.loadStoresIfNeeded()
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                TabBarDoubleTapHandler.shared.setup()
            }
        }
    }
    
    private func navTitle(for tab: Int) -> String {
        switch tab {
        case 0: return "库存查询"
        case 1: return "斗谱管理"
        case 2: return "加工管理"
        case 3: return "包裹管理"
        case 4: return "我的"
        default: return "药房助手"
        }
    }
}

// MARK: - 全局双击 Tab 栏监听器
class TabBarDoubleTapHandler: NSObject, UIGestureRecognizerDelegate {
    static let shared = TabBarDoubleTapHandler()
    private var isSetup = false
    
    @MainActor
    func setup() {
        guard !isSetup else { return }
        guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let window = windowScene.windows.first else { return }
        
        let recognizer = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        recognizer.numberOfTapsRequired = 2
        recognizer.delegate = self
        recognizer.cancelsTouchesInView = false
        window.addGestureRecognizer(recognizer)
        isSetup = true
    }
    
    @objc func handleTap(_ sender: UITapGestureRecognizer) {
        guard let view = sender.view else { return }
        let location = sender.location(in: view)
        // 判定在底部 90pt 区域（TabBar 区域）
        if location.y > view.bounds.height - 90 {
            NotificationCenter.default.post(name: NSNotification.Name("TabDoubleTapped"), object: nil)
        }
    }
    
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var view = touch.view
        while let current = view {
            if current is UITabBar { return true }
            view = current.superview
        }
        return false
    }
}

// MARK: - 安全的侧滑返回手势恢复器（仅作用于当前 NavigationStack，不全局覆盖 UINavigationController）
private struct SwipeBackEnabler: UIViewControllerRepresentable {
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIViewController(context: Context) -> HostViewController {
        let vc = HostViewController()
        vc.coordinator = context.coordinator
        return vc
    }

    func updateUIViewController(_ uiViewController: HostViewController, context: Context) {
        uiViewController.attachIfNeeded()
    }

    final class HostViewController: UIViewController {
        weak var coordinator: Coordinator?

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            attachIfNeeded()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            attachIfNeeded()
        }

        func attachIfNeeded() {
            guard let nav = navigationController, let coordinator else { return }
            coordinator.navigationController = nav
            nav.interactivePopGestureRecognizer?.delegate = coordinator
            nav.interactivePopGestureRecognizer?.isEnabled = true
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        weak var navigationController: UINavigationController?

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let nav = navigationController else { return false }
            return nav.viewControllers.count > 1
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            false
        }
    }
}
