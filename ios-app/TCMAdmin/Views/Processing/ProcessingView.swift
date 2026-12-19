import SwiftUI

@MainActor
public struct ProcessingView: View {
    @Bindable private var router = Router.shared
    var session = SessionManager.shared
    
    @State private var mode = "plans" // "plans": 加工计划, "pickup": 领取列表
    @State private var activeView = "today-all" // 计划视图切换
    @State private var pickupStatus: Int = 0 // 0: 等待药材, 1: 已领取药材
    @State private var searchText = ""
    
    @State private var plans: [ProcessingPlanItem] = []
    @State private var pickupPackages: [PackageModel] = []
    @State private var stats: ProcessingStatsModel? = nil
    
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var isQuickScanning = false
    @State private var actionBusy = false
    @State private var currentPage = 1
    @State private var hasMorePlans = false
    @State private var hasMorePackages = false
    private let pageSize = 20
    @State private var errorMessage: String? = nil
    @State private var currentTaskID: UUID = UUID()
    @State private var loadTask: Task<Void, Never>? = nil
    @State private var splitSelectedPlanId: Int? = nil
    @State private var splitSelectedPlanCode: String = ""
    @State private var splitSelectedPackageId: Int? = nil
    @Environment(\.horizontalSizeClass) private var sizeClass
    
    private var gridColumns: [GridItem] {
        if sizeClass == .regular {
            return [GridItem(.adaptive(minimum: 340, maximum: .infinity), spacing: 12)]
        } else {
            return [GridItem(.flexible())]
        }
    }
    
    // 操作弹窗
    @State private var isCreatingPlan = false
    @State private var planToEdit: ProcessingPlanItem? = nil
    @State private var planForPackage: ProcessingPlanItem? = nil
    @State private var planPendingCancel: ProcessingPlanItem? = nil
    @State private var planPendingNotice: ProcessingPlanItem? = nil
    @State private var showQuickScanAlert = false
    @State private var quickScanErrorMessage: String? = nil
    @State private var quickScanNeedPhotoPlanId: Int? = nil
    
    private var isSuperAdmin: Bool {
        session.currentUser?.role == 0
    }
    
    // 动态统计面板数据 (加工计划模式)
    var statItems: [(String, String, String)] {
        [
            ("今日全部", "today-all", "\((stats?.waitingCount ?? 0) + (stats?.processingCount ?? 0) + (stats?.todayFinished ?? 0))"),
            ("今日待加工", "today-waiting", "\(stats?.waitingCount ?? 0)"),
            ("逾期未开工", "overdue", "\(stats?.overdueCount ?? 0)"),
            ("加工中", "processing", "\(stats?.processingCount ?? 0)"),
            ("等待顾客", "notice", "\(stats?.waitingNoticeCount ?? 0)"),
            ("明日加工", "tomorrow", "\(stats?.tomorrowWaitingCount ?? 0)"),
            ("全部计划", "all", "\(stats?.processingPlanTotalCount ?? 0)")
        ]
    }
    
    public init() {}
    
    public var body: some View {
        Group {
            if sizeClass == .regular {
                HStack(spacing: 0) {
                    mainListContent
                        .frame(maxWidth: .infinity)
                    
                    if let planId = splitSelectedPlanId {
                        Divider().ignoresSafeArea()
                        VStack(spacing: 0) {
                            HStack {
                                Text("工序操作")
                                    .font(.headline)
                                    .foregroundStyle(Color.ink)
                                Spacer()
                                Button(action: { splitSelectedPlanId = nil }) {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 24))
                                        .foregroundStyle(Color.muted)
                                }
                            }
                            .padding()
                            .background(Color.pageBackground)
                            
                            Divider()
                            
                            WorkflowOperationView(planId: planId, planCode: splitSelectedPlanCode)
                                .id(planId)
                        }
                        .frame(width: 480)
                        .transition(.move(edge: .trailing))
                    } else if let pkgId = splitSelectedPackageId {
                        Divider().ignoresSafeArea()
                        VStack(spacing: 0) {
                            HStack {
                                Text("包裹详情")
                                    .font(.headline)
                                    .foregroundStyle(Color.ink)
                                Spacer()
                                Button(action: { splitSelectedPackageId = nil }) {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 24))
                                        .foregroundStyle(Color.muted)
                                }
                            }
                            .padding()
                            .background(Color.pageBackground)
                            
                            Divider()
                            
                            PackageDetailView(id: pkgId)
                                .id(pkgId)
                        }
                        .frame(width: 420)
                        .transition(.move(edge: .trailing))
                    }
                }
            } else {
                mainListContent
            }
        }
    }
    
    @ViewBuilder
    private var mainListContent: some View {
        AppScrollView {
            VStack(spacing: 0) {
                // 1. 顶部操作栏与模式切换
            VStack(spacing: 12) {
                // 扫码与新建按钮
                HStack(spacing: 10) {
                    Button(action: { router.presentScanner() }) {
                        HStack(spacing: 6) {
                            Image(systemName: "qrcode.viewfinder")
                            Text("扫码作业")
                                .scaledFont(13, weight: .medium)
                        }
                        .foregroundStyle(Color.appPrimary)
                        .frame(maxWidth: sizeClass == .regular ? 250 : .infinity)
                        .frame(height: 38)
                        .background(Color.surface)
                        .clipShape(.rect(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Color.appPrimary.opacity(0.4), lineWidth: 1)
                        )
                    }
                    
                    if mode != "pickup" {
                        Button(action: { isCreatingPlan = true }) {
                            HStack(spacing: 6) {
                                Image(systemName: "plus")
                                Text("新建加工计划")
                                    .scaledFont(13, weight: .medium)
                            }
                            .foregroundStyle(Color.white)
                            .frame(maxWidth: sizeClass == .regular ? 250 : .infinity)
                            .frame(height: 38)
                            .background(Color.appPrimary)
                            .clipShape(.rect(cornerRadius: 8))
                        }
                    }
                    
                    if sizeClass == .regular { Spacer() }
                }
                
                // 模式切换: 加工计划 vs 领取列表
                HStack(spacing: 8) {
                    SegmentedButton(
                        label: "加工计划",
                        isSelected: mode == "plans",
                        action: {
                                    withAnimation(.easeInOut(duration: 0.15)) {
                                mode = "plans"
                                isLoading = false
                                startLoadData()
                            }
                        }
                    )
                    .frame(maxWidth: .infinity)
                    
                    SegmentedButton(
                        label: "领取列表",
                        isSelected: mode == "pickup",
                        action: {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                mode = "pickup"
                                isLoading = false
                                startLoadData()
                            }
                        }
                    )
                    .frame(maxWidth: .infinity)
                }
                
                // 加工计划模式下的统计网格
                if mode == "plans" {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(statItems, id: \.1) { item in
                                let isSelected = activeView == item.1
                                Button(action: {
                                    withAnimation(.easeInOut(duration: 0.15)) {
                                        activeView = item.1
                                        startLoadData()
                                    }
                                }) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.2)
                                            .scaledFont(16, weight: .bold)
                                            .foregroundStyle(item.0.contains("逾期") ? Color.danger : (isSelected ? Color.appPrimary : Color.ink))
                                        Text(item.0)
                                            .scaledFont(11)
                                            .foregroundStyle(isSelected ? Color.appPrimary : Color.muted)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(isSelected ? Color.appPrimarySoft : Color.surface)
                                    .clipShape(.rect(cornerRadius: 8))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8)
                                            .stroke(isSelected ? Color.appPrimary : Color.cardBorder, lineWidth: 1)
                                    )
                                }
                            }
                        }
                        .padding(2) // 统一加2点内边距，防止上下左右的描边被裁切
                    }
                } else {
                    // 领取列表模式下的统计卡片 (对齐 Android)
                    HStack(spacing: 10) {
                        statPickupCard(
                            label: "待领取",
                            value: "\(stats?.pendingCount ?? stats?.pickupWaitingCount ?? 0)",
                            isSelected: pickupStatus == 0,
                            color: .appPrimary,
                            softColor: .appPrimarySoft
                        ) {
                            pickupStatus = 0
                            startLoadData(resetPage: true)
                        }
                        
                        statPickupCard(
                            label: "已领取",
                            value: "\(stats?.pickedCount ?? stats?.pickupReceivedCount ?? 0)",
                            isSelected: pickupStatus == 1,
                            color: .success,
                            softColor: .successSoft
                        ) {
                            pickupStatus = 1
                            startLoadData(resetPage: true)
                        }
                    }
                }
                
                // 搜索栏
                SearchBarField(
                    text: $searchText,
                    placeholder: mode == "plans" ? "搜索计划单号、患者姓名或备注" : "搜索取货码、患者姓名或手机号",
                    onSearch: {
                        startLoadData()
                    },
                    onScan: { router.presentScanner() }
                )
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 8)
            
            // 2. 列表内容展示
            if mode == "plans" {
                plansContentView
            } else {
                pickupContentView
            }
        }
        }
        .refreshable {
            ApiClient.shared.invalidateCache(prefixes: ["/admin/processing-plans", "/admin/packages", "/admin/stats"])
            await loadData(page: 1)
        }
        .onChange(of: activeView) { _, _ in
            NotificationCenter.default.post(name: NSNotification.Name("ScrollToTop"), object: nil)
        }
        .onChange(of: mode) { _, _ in
            splitSelectedPlanId = nil
            splitSelectedPackageId = nil
            NotificationCenter.default.post(name: NSNotification.Name("ScrollToTop"), object: nil)
        }
        .onChange(of: session.selectedStoreId) { _, _ in
            splitSelectedPlanId = nil
            splitSelectedPackageId = nil
            NotificationCenter.default.post(name: NSNotification.Name("ScrollToTop"), object: nil)
            startLoadData(resetPage: true)
        }
        .background(Color.pageBackground.ignoresSafeArea(.all))
        .scrollDismissesKeyboard(.interactively)
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("ListNeedsRefresh_Processing"))) { _ in
            ApiClient.shared.invalidateCache(prefixes: ["/admin/processing-plans", "/admin/packages", "/admin/stats"])
            startLoadData(resetPage: false)
        }
        .task {
            await loadData(page: 1)
        }
        .onDisappear {
            loadTask?.cancel()
        }
        .sheet(isPresented: $isCreatingPlan) {
            ProcessingPlanFormView()
        }
        .sheet(item: $planToEdit) { plan in
            ProcessingPlanFormView(planToEdit: plan)
        }
        .sheet(item: $planForPackage) { plan in
            GeneratePackageDialog(plan: plan) {
                await loadData()
            }
        }
        .alert(quickScanNeedPhotoPlanId == nil ? "操作提示" : "扫码提示", isPresented: $showQuickScanAlert) {
            if let planId = quickScanNeedPhotoPlanId {
                Button("去传照片") {
                    quickScanErrorMessage = nil
                    quickScanNeedPhotoPlanId = nil
                    router.navigate(to: .workflowOperation(planId: planId, planCode: ""))
                }
                Button("取消", role: .cancel) { quickScanNeedPhotoPlanId = nil }
            } else {
                Button("确定", role: .cancel) { }
            }
        } message: {
            Text(quickScanErrorMessage ?? "")
        }
        .confirmationDialog(
            "确认取消加工计划",
            isPresented: Binding(
                get: { planPendingCancel != nil },
                set: { if !$0 { planPendingCancel = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let plan = planPendingCancel {
                Button("确认取消计划", role: .destructive) {
                    planPendingCancel = nil
                    runProcessingAction("取消计划") {
                        try await ApiClient.shared.cancelPlan(id: plan.id)
                    }
                }
            }
            Button("返回", role: .cancel) { planPendingCancel = nil }
        } message: {
            if let plan = planPendingCancel {
                Text("确认取消 \(plan.patientName ?? "-") 的\(plan.method ?? "加工")计划（\(plan.planCode)）吗？")
            }
        }
        .confirmationDialog(
            "顾客通知安排",
            isPresented: Binding(
                get: { planPendingNotice != nil },
                set: { if !$0 { planPendingNotice = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let plan = planPendingNotice {
                Button("安排今天加工") {
                    planPendingNotice = nil
                    runProcessingAction("安排今天加工") {
                        try await ApiClient.shared.receiveProcessingNotice(id: plan.id, daysFromToday: 0)
                    }
                }
                Button("安排明天加工") {
                    planPendingNotice = nil
                    runProcessingAction("安排明天加工") {
                        try await ApiClient.shared.receiveProcessingNotice(id: plan.id, daysFromToday: 1)
                    }
                }
            }
            Button("取消", role: .cancel) { planPendingNotice = nil }
        } message: {
            if let plan = planPendingNotice {
                Text("为 \(plan.patientName ?? "-")（\(plan.planCode)）选择通知后的加工日期")
            }
        }
    }
    
    // MARK: - 计划模式列表视图
    @ViewBuilder
    private var plansContentView: some View {
        if isLoading && plans.isEmpty {
            ProgressView("正在加载加工计划...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.pageBackground.ignoresSafeArea(.all))
        } else if let error = errorMessage, !error.isEmpty {
            Spacer()
            Text(error).foregroundStyle(Color.danger).scaledFont(14).padding()
            Spacer()
        } else if plans.isEmpty {
            Spacer()
            VStack(spacing: 12) {
                Image(systemName: "doc.plaintext")
                    .scaledFont(48)
                    .foregroundStyle(Color.muted)
                Text("当前视图暂无加工任务")
                    .scaledFont(15)
                    .foregroundStyle(Color.muted)
            }
            .padding(.top, 60)
            Spacer()
        } else {
                LazyVGrid(columns: gridColumns, spacing: 12) {
                    ForEach(plans) { plan in
                        ProcessingPlanCard(
                            plan: plan,
                            actionBusy: actionBusy || isQuickScanning,
                            onRxClick: {
                                let rxId = plan.prescriptionId ?? plan.prescription?.id ?? 0
                                if rxId > 0 {
                                    router.navigate(to: .prescriptionDetail(id: rxId))
                                }
                            },
                            onStartClick: {
                                runProcessingAction("开工") {
                                    try await ApiClient.shared.transitionPlan(id: plan.id, status: 1)
                                }
                            },
                            onReceiveNoticeClick: {
                                planPendingNotice = plan
                            },
                            onDelayClick: {
                                runProcessingAction("延期") {
                                    try await ApiClient.shared.delayPlan(id: plan.id, days: 1)
                                }
                            },
                            onScanClick: {
                                router.presentScanner { code in
                                    let equipmentCode = code.replacingOccurrences(of: "TCM:EQUIPMENT:1:", with: "")
                                    executeAutoQuickScan(plan: plan, scanned: equipmentCode)
                                }
                            },
                            onWorkflowClick: {
                                if sizeClass == .regular {
                                    splitSelectedPackageId = nil
                                    splitSelectedPlanId = plan.id
                                    splitSelectedPlanCode = plan.planCode
                                } else {
                                    router.navigate(to: .workflowOperation(planId: plan.id, planCode: plan.planCode))
                                }
                            },
                            onGeneratePackageClick: {
                                planForPackage = plan
                            },
                            onEditClick: {
                                planToEdit = plan
                            },
                            onCancelClick: {
                                planPendingCancel = plan
                            },
                            onTap: {
                                if sizeClass == .regular {
                                    splitSelectedPackageId = nil
                                    splitSelectedPlanId = plan.id
                                    splitSelectedPlanCode = plan.planCode
                                } else {
                                    router.navigate(to: .workflowOperation(planId: plan.id, planCode: plan.planCode))
                                }
                            }
                        )
                    }
                    if hasMorePlans {
                        Button(action: { loadMoreData() }) {
                            HStack(spacing: 6) {
                                if isLoadingMore { ProgressView().scaleEffect(0.85) }
                                Text(isLoadingMore ? "加载中..." : "加载更多")
                                    .scaledFont(13, weight: .medium)
                                    .foregroundStyle(Color.appPrimary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color.surface)
                            .clipShape(.rect(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.cardBorder, lineWidth: 1))
                        }
                        .disabled(isLoadingMore)
                    }
                }
                .padding(16)
            
            .background(Color.pageBackground.ignoresSafeArea(.all))
        }



    }
    
    // MARK: - 领取模式列表视图 (对标 Android pickupFlow)
    @ViewBuilder
    private var pickupContentView: some View {
        if isLoading && pickupPackages.isEmpty {
            ProgressView("正在加载领取列表...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.pageBackground.ignoresSafeArea(.all))
        } else if let error = errorMessage, !error.isEmpty {
            Spacer()
            Text(error).foregroundStyle(Color.danger).scaledFont(14).padding()
            Spacer()
        } else if pickupPackages.isEmpty {
            Spacer()
            VStack(spacing: 12) {
                Image(systemName: "bag")
                    .scaledFont(48)
                    .foregroundStyle(Color.muted)
                Text(pickupStatus == 0 ? "暂无待领取的药材" : "暂无已领取记录")
                    .scaledFont(15)
                    .foregroundStyle(Color.muted)
            }
            .padding(.top, 60)
            Spacer()
        } else {
                LazyVGrid(columns: gridColumns, spacing: 12) {
                    ForEach(pickupPackages) { pkg in
                        ProcessingPickupPackageCard(
                            pkg: pkg,
                            isSuperAdmin: isSuperAdmin,
                            onQuickVerify: {
                                runProcessingAction("取药核销") {
                                    _ = try await ApiClient.shared.verifyPackage(code: pkg.code, pickupMethod: 0)
                                }
                            },
                            onTap: {
                                if sizeClass == .regular {
                                    splitSelectedPlanId = nil
                                    splitSelectedPackageId = pkg.id
                                } else {
                                    router.navigate(to: .packageDetail(id: pkg.id))
                                }
                            }
                        )
                    }
                    if hasMorePackages {
                        Button(action: { loadMoreData() }) {
                            HStack(spacing: 6) {
                                if isLoadingMore { ProgressView().scaleEffect(0.85) }
                                Text(isLoadingMore ? "加载中..." : "加载更多")
                                    .scaledFont(13, weight: .medium)
                                    .foregroundStyle(Color.appPrimary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color.surface)
                            .clipShape(.rect(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.cardBorder, lineWidth: 1))
                        }
                        .disabled(isLoadingMore)
                    }
                }
                .padding(16)
            
            .background(Color.pageBackground.ignoresSafeArea(.all))
        }
    }


    
    

    
    // MARK: - 辅助卡片
    private func statPickupCard(label: String, value: String, isSelected: Bool, color: Color, softColor: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                if !value.isEmpty {
                    Text(value)
                        .scaledFont(18, weight: .bold)
                        .foregroundStyle(color)
                }
                Text(label)
                    .scaledFont(value.isEmpty ? 15 : 12, weight: (isSelected || value.isEmpty) ? .bold : .regular)
                    .foregroundStyle(isSelected ? color : Color.muted)
            }
            .frame(maxWidth: .infinity, alignment: value.isEmpty ? .center : .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(isSelected ? softColor : Color.surface)
            .clipShape(.rect(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isSelected ? color : Color.cardBorder, lineWidth: isSelected ? 1.5 : 1)
            )
        }
    }
    
    // MARK: - 数据请求
    private func startLoadData(resetPage: Bool = true) {
        if resetPage {
            currentPage = 1
        }
        loadTask?.cancel()
        loadTask = Task { await loadData(page: 1) }
    }

    private func loadMoreData() {
        guard !isLoading, !isLoadingMore else { return }
        let nextPage = currentPage + 1
        loadTask?.cancel()
        loadTask = Task { await loadData(page: nextPage) }
    }

    private func runProcessingAction(_ title: String, operation: @escaping () async throws -> Void) {
        guard !actionBusy else { return }
        actionBusy = true
        Task {
            defer { actionBusy = false }
            do {
                try await operation()
                ApiClient.shared.invalidateCache(prefixes: ["/admin/processing-plans", "/admin/packages", "/admin/stats"])
            } catch is CancellationError {
                return
            } catch {
                quickScanNeedPhotoPlanId = nil
                quickScanErrorMessage = "\(title)失败：\(error.localizedDescription)"
                showQuickScanAlert = true
            }
            await loadData(page: 1)
        }
    }

    private func loadData(page: Int = 1) async {
        let taskID = UUID()
        currentTaskID = taskID
        let isAppend = page > 1
        if isAppend {
            isLoadingMore = true
        } else {
            isLoading = true
            errorMessage = nil
        }
        defer {
            if currentTaskID == taskID {
                isLoading = false
                isLoadingMore = false
            }
        }
        
        do {
            async let fetchedStats = ApiClient.shared.fetchProcessingStats(storeId: session.selectedStoreId)
            
            if mode == "plans" {
                async let fetchedPlans = ApiClient.shared.fetchProcessingPlans(
                    view: activeView,
                    keyword: searchText,
                    storeId: session.selectedStoreId,
                    page: page,
                    pageSize: pageSize
                )
                let (plansRes, statsRes) = try await (fetchedPlans, fetchedStats)
                guard currentTaskID == taskID, !Task.isCancelled else { return }
                if isAppend {
                    let existingIds = Set(self.plans.map(\.id))
                    self.plans.append(contentsOf: plansRes.filter { !existingIds.contains($0.id) })
                } else {
                    self.plans = plansRes
                }
                self.currentPage = page
                self.hasMorePlans = plansRes.count >= pageSize
                self.stats = statsRes
            } else {
                async let fetchedPkgs = ApiClient.shared.fetchPackages(
                    status: pickupStatus,
                    keyword: searchText,
                    storeId: session.selectedStoreId,
                    sortBy: "createdAt",
                    page: page,
                    pageSize: pageSize
                )
                let (pkgsRes, statsRes) = try await (fetchedPkgs, fetchedStats)
                guard currentTaskID == taskID, !Task.isCancelled else { return }
                if isAppend {
                    let existingIds = Set(self.pickupPackages.map(\.id))
                    self.pickupPackages.append(contentsOf: pkgsRes.filter { !existingIds.contains($0.id) })
                } else {
                    self.pickupPackages = pkgsRes
                }
                self.currentPage = page
                self.hasMorePackages = pkgsRes.count >= pageSize
                self.stats = statsRes
            }
        } catch is CancellationError {
            return
        } catch let urlErr as URLError where urlErr.code == .cancelled {
            return
        } catch {
            guard currentTaskID == taskID, !Task.isCancelled else { return }
            let desc = error.localizedDescription
            if !desc.lowercased().contains("cancel") && !desc.isEmpty {
                self.errorMessage = desc
            }
        }
    }

    private var quickScanAlert: Alert {
        if let planId = quickScanNeedPhotoPlanId {
            return Alert(
                title: Text("扫码提示"),
                message: Text(quickScanErrorMessage ?? ""),
                primaryButton: .default(Text("去传照片")) {
                    quickScanErrorMessage = nil
                    quickScanNeedPhotoPlanId = nil
                    router.navigate(to: .workflowOperation(planId: planId, planCode: ""))
                },
                secondaryButton: .cancel(Text("取消")) { quickScanNeedPhotoPlanId = nil }
            )
        } else {
            return Alert(
                title: Text("扫码提示"),
                message: Text(quickScanErrorMessage ?? ""),
                dismissButton: .default(Text("确定"))
            )
        }
    }

    private func executeAutoQuickScan(plan: ProcessingPlanItem, scanned: String) {
        guard !isQuickScanning else { return }
        let codeUpper = plan.processType?.code?.uppercased() ?? ""
        let processTypeName = plan.method ?? "代煎"
        let supportsEquipment = codeUpper == "DECOCTION" ||
            codeUpper == "PASTE" ||
            processTypeName.contains("煎") ||
            processTypeName.contains("膏")
        
        if !supportsEquipment {
            self.quickScanErrorMessage = "该加工计划为非代煎/膏方工艺，无需扫码关联煎煮设备。"
            self.showQuickScanAlert = true
            return
        }
        
        isQuickScanning = true
        Task {
            defer { isQuickScanning = false }
            do {
                let workflow = try await ApiClient.shared.fetchProcessingWorkflow(id: plan.id)
                let photoCount = workflow.photos?.count ?? 0
                let currentStage = workflow.currentStage ?? 1
                
                if photoCount == 0 && currentStage == 1 {
                    self.quickScanErrorMessage = "需先上传调配完成照片。按规范要求，浸泡前需先完成调配审核拍照。"
                    self.quickScanNeedPhotoPlanId = plan.id
                    self.showQuickScanAlert = true
                    return
                }
                
                let usages = workflow.equipmentUsages ?? []
                let activeSoakings = usages.filter { $0.stage == 3 && $0.status == 1 }
                let activeDecoctions = usages.filter { $0.stage == 4 && $0.status == 1 }
                
                let validSoakings = usages.filter { $0.stage == 3 && $0.status != 3 }
                let nextSoakPortion = validSoakings.isEmpty ? 1 : ((validSoakings.map { $0.portionNo ?? 1 }.max() ?? 0) + 1)
                
                var successMsg: String? = nil
                var lastError: String = ""
                
                if !activeDecoctions.isEmpty {
                    for decoction in activeDecoctions {
                        do {
                            try await ApiClient.shared.startPackaging(planId: plan.id, usageId: decoction.id, equipmentCode: scanned)
                            successMsg = "已成功扫码记录：第 \(decoction.portionNo ?? 1) 组包装机开始打包"
                            break
                        } catch { lastError = error.localizedDescription }
                    }
                } else if !activeSoakings.isEmpty {
                    for soaking in activeSoakings {
                        do {
                            try await ApiClient.shared.startEquipmentUsage(planId: plan.id, stage: 4, portionNo: soaking.portionNo ?? 1, equipmentCode: scanned)
                            successMsg = "已成功扫码记录：第 \(soaking.portionNo ?? 1) 组煎煮设备"
                            break
                        } catch { lastError = error.localizedDescription }
                    }
                } else {
                    do {
                        try await ApiClient.shared.startEquipmentUsage(planId: plan.id, stage: 3, portionNo: nextSoakPortion, equipmentCode: scanned)
                        successMsg = "已成功扫码记录：第 \(nextSoakPortion) 组浸泡桶"
                    } catch { lastError = error.localizedDescription }
                }
                
                if let msg = successMsg {
                    ApiClient.shared.invalidateCache(prefixes: ["/admin/processing-plans", "/admin/packages", "/admin/stats"])
                    self.quickScanErrorMessage = msg
                    self.showQuickScanAlert = true
                    startLoadData(resetPage: false)
                } else {
                    self.quickScanErrorMessage = lastError.isEmpty ? "扫码设备分配失败" : lastError
                    self.showQuickScanAlert = true
                }
            } catch {
                self.quickScanErrorMessage = "获取工序状态失败: \(error.localizedDescription)"
                self.showQuickScanAlert = true
            }
        }
    }

}

// MARK: - 生成包裹弹窗 (对标 Android ProcessingListScreen.kt AlertDialog)
struct GeneratePackageDialog: View {
    let plan: ProcessingPlanItem
    let onDone: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var remark: String = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String? = nil
    @State private var currentTaskID: UUID = UUID()
    
    
    init(plan: ProcessingPlanItem, onDone: @escaping () async -> Void) {
        self.plan = plan
        self.onDone = onDone
        _remark = State(initialValue: plan.processRemark ?? plan.remark ?? "")
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("计划信息")) {
                    InfoRowItem(label: "患者", value: plan.patientName ?? "-")
                    InfoRowItem(label: "工艺", value: plan.method ?? "加工")
                    InfoRowItem(label: "剂数", value: "\(plan.totalDose ?? 0) 剂")
                }
                
                Section(
                    header: Text("包裹备注"),
                    footer: Text("该加工计划已完成，生成包裹后将通知顾客或安排物流取件。")
                ) {
                    TextField("填写包裹备注（如代煎规格、取货提醒）", text: $remark)
                }
                
                if let err = errorMessage {
                    Section {
                        Text(err).foregroundStyle(Color.danger).scaledFont(13)
                    }
                }
            }
            .navigationTitle("生成包裹")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("确认生成") {
                        isSubmitting = true
                        Task {
                            do {
                                try await ApiClient.shared.generatePlanPackage(
                                    id: plan.id,
                                    itemInfo: remark.trimmingCharacters(in: .whitespacesAndNewlines)
                                )
                                await onDone()
                                await MainActor.run {
                                    isSubmitting = false
                                    dismiss()
                                }
                            } catch {
                                await MainActor.run {
                                    isSubmitting = false
                                    errorMessage = error.localizedDescription
                                }
                            }
                        }
                    }
                    .scaledFont(14, weight: .bold)
                    .foregroundStyle(Color.appPrimary)
                    .disabled(isSubmitting)
                }
            }
        }}

}

// MARK: - 加工计划卡片组件 (对标 Android ProcessingPlanCard)
struct ProcessingPlanCard: View {
    let plan: ProcessingPlanItem
    let actionBusy: Bool
    let onRxClick: () -> Void
    let onStartClick: () -> Void
    let onReceiveNoticeClick: () -> Void
    let onDelayClick: () -> Void
    let onScanClick: () -> Void
    let onWorkflowClick: () -> Void
    let onGeneratePackageClick: () -> Void
    let onEditClick: () -> Void
    let onCancelClick: () -> Void
    let onTap: () -> Void
    
    private var rxId: Int {
        plan.prescriptionId ?? plan.prescription?.id ?? 0
    }
    
    private var pickupMethodText: String {
        switch plan.pickupMethod {
        case 0: return "自提"
        case 1: return "跑腿"
        case 2: return "快递"
        default: return "未指定"
        }
    }

    private var canCancel: Bool {
        if plan.status == 0 { return true }
        if plan.status == 1 {
            return (plan.currentStage ?? 1) <= 1 && (plan.dispensingCompletedAt ?? "").isEmpty
        }
        return false
    }
    
    var body: some View {
        AppCard(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                // 卡片 Header
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .center, spacing: 6) {
                            Image(systemName: "gearshape.fill")
                                .foregroundStyle(Color.appPrimary)
                                .font(.system(size: 14))
                            Text("\(plan.patientName ?? "-") · \(plan.method ?? "加工")")
                                .scaledFont(15, weight: .bold)
                                .foregroundStyle(Color.ink)
                        }
                        
                        Text("\(maskPhone(plan.prescription?.phone)) · 医生：\(plan.doctorName ?? "-")")
                            .scaledFont(12)
                            .foregroundStyle(Color.muted)
                    }
                    
                    Spacer()
                    
                    HStack(spacing: 6) {
                        if plan.isUrgent == true {
                            UrgentBadge()
                        }
                        StatusPill(text: plan.statusText)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                
                Divider().foregroundStyle(Color.cardBorder)
                
                // 卡片内容区
                VStack(alignment: .leading, spacing: 8) {
                    InfoRowItem(label: "批次剂数", value: "第 \(plan.batchNo ?? 1) 批 · \(plan.totalDose ?? 0) 剂")
                    if let bagCount = plan.bagCount, bagCount > 0 {
                        InfoRowItem(label: "代煎规格", value: "\(bagCount) 袋 · \(plan.volumeMl ?? 0)ml")
                    }
                    
                    InfoRowItem(label: "取货方式", value: pickupMethodText)
                    InfoRowItem(label: "计划开工", value: formatDateOnly(plan.processDate, defaultVal: "未安排"))
                    
                    if let startDate = plan.startDate {
                        InfoRowItem(label: "实际开工", value: formatDateTimeToMinute(startDate))
                    }
                    if let finishDate = plan.finishDate {
                        InfoRowItem(label: "完成时间", value: formatDateTimeToMinute(finishDate))
                    }
                    InfoRowItem(label: "创建时间", value: formatDateTimeToMinute(plan.createdAt))
                    if let remark = plan.remark, !remark.isEmpty {
                        InfoRowItem(label: "备注", value: remark)
                    }
                    if let processRemark = plan.processRemark, !processRemark.isEmpty {
                        InfoRowItem(label: "加工备注", value: processRemark)
                    }
                }
                .padding(16)
                
                Divider().foregroundStyle(Color.cardBorder)
                
                // 底部操作行
                FlowLayout(spacing: 8, lineSpacing: 8, alignment: .trailing) {
                    if rxId > 0 {
                        Button(action: onRxClick) {
                            Text("处方")
                                .scaledFont(12)
                                .foregroundStyle(Color.ink)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.surface)
                                .clipShape(.rect(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.cardBorder, lineWidth: 1))
                        }
                    }
                    
                    // 2. 待加工操作: 开始加工 / 收到通知 / 延期明天
                    if plan.status == 0 {
                        if plan.scheduleType == 2 {
                            Button(action: onReceiveNoticeClick) {
                                Text("收到通知")
                                    .scaledFont(12, weight: .bold)
                                    .foregroundStyle(Color.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color.appPrimary)
                                    .clipShape(.rect(cornerRadius: 6))
                            }
                            .disabled(actionBusy)
                        } else {
                            Button(action: onStartClick) {
                                Text("开始加工")
                                    .scaledFont(12, weight: .bold)
                                    .foregroundStyle(Color.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color.appPrimary)
                                    .clipShape(.rect(cornerRadius: 6))
                            }
                            .disabled(actionBusy)
                        }
                        
                        Button(action: onDelayClick) {
                            Text("延期明天")
                                .scaledFont(12)
                                .foregroundStyle(Color.appPrimary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.appPrimary, lineWidth: 1))
                        }
                        .disabled(actionBusy)
                    }
                    
                    // 3. 加工中操作: 快捷扫码 / 工序流转
                    if plan.status == 1 {
                        Button(action: onScanClick) {
                            HStack(spacing: 2) {
                                Image(systemName: "qrcode.viewfinder")
                                Text("扫码")
                            }
                            .scaledFont(12, weight: .bold)
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.appPrimary)
                            .clipShape(.rect(cornerRadius: 6))
                        }
                        
                        Button(action: onWorkflowClick) {
                            Text("工序流转")
                                .scaledFont(12, weight: .bold)
                                .foregroundStyle(Color.appPrimary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.appPrimary, lineWidth: 1))
                        }
                    }
                    
                    // 4. 加工完成待生成包裹
                    if plan.status == 2 && plan.package == nil {
                        Button(action: onGeneratePackageClick) {
                            Text("生成包裹")
                                .scaledFont(12, weight: .bold)
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.success)
                                .clipShape(.rect(cornerRadius: 6))
                        }
                        .disabled(actionBusy)
                    }
                    
                    // 5. 编辑 / 取消 (状态 0 或未完成调配的状态 1)
                    if plan.status == 0 || plan.status == 1 {
                        Button(action: onEditClick) {
                            Text("编辑")
                                .scaledFont(12)
                                .foregroundStyle(Color.ink)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.surface)
                                .clipShape(.rect(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.cardBorder, lineWidth: 1))
                        }
                        .disabled(actionBusy)
                        
                        if canCancel {
                            Button(action: onCancelClick) {
                                Text("取消")
                                    .scaledFont(12)
                                    .foregroundStyle(Color.danger)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.danger, lineWidth: 1))
                            }
                            .disabled(actionBusy)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
        }
        .onTapGesture {
            hideKeyboard()
            onTap()
        }
    }
}

// MARK: - 领取模式包裹卡片组件 (对标 Android ProcessingPickupPackageCard)
struct ProcessingPickupPackageCard: View {
    let pkg: PackageModel
    let isSuperAdmin: Bool
    let onQuickVerify: () -> Void
    let onTap: () -> Void
    
    private var displayTime: String {
        let rawTime = pkg.time.isEmpty ? (pkg.pickedAt.isEmpty ? "" : pkg.pickedAt) : pkg.time
        return (rawTime.isEmpty || rawTime == "未领取") ? "未领取" : formatDateTimeToMinute(rawTime)
    }
    
    var body: some View {
        AppCard(padding: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "shippingbox")
                        .foregroundStyle(Color.appPrimary)
                    Text(pkg.name)
                        .scaledFont(16, weight: .bold)
                        .foregroundStyle(Color.ink)
                    Spacer()
                    StatusPill(text: pkg.method)
                    StatusPill(text: pkg.statusText)
                }
                
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("取货码").scaledFont(11).foregroundStyle(Color.muted)
                        Text(pkg.code.formattedPickupCode).scaledFont(18, weight: .bold).foregroundStyle(Color.appPrimaryDark)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("收件人").scaledFont(11).foregroundStyle(Color.muted)
                        Text("\(pkg.customer) · \(maskPhone(pkg.phone))")
                            .scaledFont(13, weight: .semibold)
                            .foregroundStyle(Color.ink)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.surface)
                .clipShape(.rect(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.cardBorder, lineWidth: 1))
                
                if isSuperAdmin && !pkg.store.isEmpty {
                    InfoRowItem(label: "所属门店", value: pkg.store)
                }
                InfoRowItem(label: "领取时间", value: displayTime)
                if !pkg.info.isEmpty {
                    InfoRowItem(label: "备注", value: pkg.info)
                }
                
                if pkg.statusCode == 0 {
                    HStack {
                        Spacer()
                        Button(action: onQuickVerify) {
                            Text("快速核销")
                                .scaledFont(12, weight: .bold)
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 5)
                                .background(Color.success)
                                .clipShape(.rect(cornerRadius: 6))
                        }
                    }
                    .padding(.top, 4)
                }
            }
        }
        .onTapGesture {
            hideKeyboard()
            onTap()
        }
    }
}
