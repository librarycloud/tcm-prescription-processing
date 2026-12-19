import SwiftUI

@MainActor
public struct StocktakingView: View {
    @Bindable private var router = Router.shared
    var session = SessionManager.shared
    @State private var stocktakings: [StocktakingModel] = []
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var currentPage = 1
    @State private var totalPages = 1
    @State private var errorMessage: String? = nil
    @State private var isCreateSheetPresented = false
    @State private var currentTaskID: UUID = UUID()
    @State private var loadTask: Task<Void, Never>? = nil
    @State private var splitSelectedDetailId: Int? = nil
    @State private var hasAppearedOnce = false

    private var isStoreStaff: Bool {
        session.currentUser?.role == 3
    }
    
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var gridColumns: [GridItem] {
        if sizeClass == .regular {
            return [GridItem(.adaptive(minimum: 340, maximum: .infinity), spacing: 12)]
        } else {
            return [GridItem(.flexible())]
        }
    }
    
    public init() {}
    
    public var body: some View {
        Group {
            if sizeClass == .regular {
                HStack(spacing: 0) {
                    mainListContent
                        .frame(maxWidth: .infinity)
                    
                    if let detailId = splitSelectedDetailId {
                        Divider().ignoresSafeArea()
                        VStack(spacing: 0) {
                            HStack {
                                Text("盘点明细")
                                    .font(.headline)
                                    .foregroundStyle(Color.ink)
                                Spacer()
                                Button(action: { splitSelectedDetailId = nil }) {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 24))
                                        .foregroundStyle(Color.muted)
                                }
                            }
                            .padding()
                            .background(Color.pageBackground)
                            
                            Divider()
                            
                            StocktakingDetailView(checkId: detailId)
                                .id(detailId)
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
        VStack(spacing: 0) {
            // 顶部标题与操作栏
            VStack(spacing: 12) {
                SectionHeader(title: "商品盘点", subtitle: "商品盘点计划与差异录入") {
                    if !isStoreStaff {
                        Button(action: { isCreateSheetPresented = true }) {
                            HStack(spacing: 4) {
                                Image(systemName: "plus.circle.fill")
                                Text("新建盘点")
                            }
                            .scaledFont(13, weight: .semibold)
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Color.appPrimary)
                            .clipShape(.rect(cornerRadius: 8))
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 8)
            .background(Color.pageBackground.ignoresSafeArea(.all))
            
            // 列表
            if isLoading && stocktakings.isEmpty {
                ProgressView("正在加载盘点任务...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.pageBackground.ignoresSafeArea(.all))
            } else if let error = errorMessage {
                Spacer()
                VStack(spacing: 10) {
                    Text(error)
                        .foregroundStyle(Color.danger)
                        .scaledFont(14)
                        .multilineTextAlignment(.center)
                    Button("点击重试") {
                        startLoadStocktakings()
                    }
                    .scaledFont(14, weight: .bold)
                    .foregroundStyle(Color.appPrimary)
                }
                .padding()
                Spacer()
            } else if stocktakings.isEmpty {
                Spacer()
                VStack(spacing: 12) {
                    Image(systemName: "checklist")
                        .scaledFont(48)
                        .foregroundStyle(Color.muted)
                    Text("暂无盘点任务")
                        .scaledFont(15)
                        .foregroundStyle(Color.muted)
                }
                Spacer()
            } else {
                ScrollView {
                    LazyVGrid(columns: self.gridColumns, spacing: 12) {
                        ForEach(stocktakings) { item in
                            AppCard(padding: 16) {
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack {
                                        Image(systemName: "checklist.checked")
                                            .foregroundStyle(Color.appPrimary)
                                        Text(item.displayCheckNo)
                                            .scaledFont(15, weight: .bold)
                                            .foregroundStyle(Color.ink)
                                        Spacer()
                                        StatusPill(text: item.statusText)
                                    }
                                    
                                    Text(item.checkName)
                                        .scaledFont(14, weight: .semibold)
                                        .foregroundStyle(Color.ink)
                                    
                                    let total = item.summary?.total ?? item.totalCount ?? 0
                                    let counted = item.summary?.counted ?? item.checkedCount ?? 0
                                    let diff = item.summary?.adjustment ?? item.diffCount ?? 0
                                    let progress = total > 0 ? Double(counted) / Double(total) : 0.0
                                    
                                    // 3 统计指标
                                    HStack(spacing: 8) {
                                        MetricCellView(title: "总条目", value: "\(total)")
                                        MetricCellView(title: "已盘点", value: "\(counted)")
                                        MetricCellView(title: "有差异", value: "\(diff)", isWarning: diff > 0)
                                    }
                                    
                                    // 进度条
                                    ProgressView(value: min(max(progress, 0.0), 1.0))
                                        .progressViewStyle(LinearProgressViewStyle(tint: Color.appPrimary))
                                        .padding(.vertical, 2)
                                    
                                    HStack {
                                        Text(item.storeName ?? "-")
                                            .scaledFont(12)
                                            .foregroundStyle(Color.muted)
                                        Spacer()
                                        Text(formatDateOnly(item.createdAt ?? ""))
                                            .scaledFont(11)
                                            .foregroundStyle(Color.muted)
                                    }
                                }
                            }
                            .onTapGesture {
                                hideKeyboard()
                                if sizeClass == .regular {
                                    splitSelectedDetailId = item.id
                                } else {
                                    router.navigate(to: .stocktakingDetail(checkId: item.id))
                                }
                            }
                        }
                    }
                    .padding(16)

                    if currentPage < totalPages {
                        Button(action: {
                            Task { await loadMoreStocktakings() }
                        }) {
                            HStack(spacing: 6) {
                                if isLoadingMore {
                                    ProgressView().scaleEffect(0.8)
                                }
                                Text(isLoadingMore ? "加载中..." : "加载更多盘点单")
                                    .scaledFont(13, weight: .medium)
                                    .foregroundStyle(Color.appPrimary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                        }
                        .disabled(isLoadingMore)
                        .padding(.bottom, 12)
                    }
                }
                .refreshable {
                    ApiClient.shared.invalidateCache(prefixes: ["/admin/yd-goods-check"])
                    await loadStocktakings()
                }
                
            }
        }
        .sheet(isPresented: $isCreateSheetPresented) {
            CreateGoodsCheckSheet(stores: session.stores) {
                ApiClient.shared.invalidateCache(prefixes: ["/admin/yd-goods-check"])
                startLoadStocktakings()
            }
        }
        .onChange(of: session.selectedStoreId) { _, _ in
            startLoadStocktakings()
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            if hasAppearedOnce {
                ApiClient.shared.invalidateCache(prefixes: ["/admin/yd-goods-check"])
                startLoadStocktakings()
            }
        }
        .task {
            hasAppearedOnce = true
            await session.loadStoresIfNeeded()
            await loadStocktakings()
        }
        .onDisappear {
            loadTask?.cancel()
        }
        .background(Color.pageBackground.ignoresSafeArea(.all))
        .storeScopedToolbar(title: "商品盘点")
    }
    
    private func startLoadStocktakings() {
        loadTask?.cancel()
        loadTask = Task { await loadStocktakings() }
    }

    private func loadStocktakings() async {
        let taskID = UUID()
        currentTaskID = taskID
        isLoading = true
        errorMessage = nil
        do {
            let res = try await ApiClient.shared.fetchStocktakingsPage(storeId: session.selectedStoreId, page: 1, pageSize: 20)
            guard !Task.isCancelled, currentTaskID == taskID else { return }
            self.stocktakings = res.list
            self.currentPage = 1
            self.totalPages = res.pages
        } catch is CancellationError {
            // ignore
        } catch {
            guard !Task.isCancelled, currentTaskID == taskID else { return }
            self.errorMessage = error.localizedDescription
        }
        if currentTaskID == taskID { isLoading = false }
    }

    private func loadMoreStocktakings() async {
        guard !isLoadingMore, currentPage < totalPages else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let nextPage = currentPage + 1
        do {
            let res = try await ApiClient.shared.fetchStocktakingsPage(storeId: session.selectedStoreId, page: nextPage, pageSize: 20)
            guard !Task.isCancelled else { return }
            let existingIds = Set(stocktakings.map(\.id))
            self.stocktakings.append(contentsOf: res.list.filter { !existingIds.contains($0.id) })
            self.currentPage = nextPage
            self.totalPages = res.pages
        } catch is CancellationError {
            // ignore
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }
}

// MARK: - 指标小单元格
private struct MetricCellView: View {
    let title: String
    let value: String
    var isWarning: Bool = false
    
    var body: some View {
        VStack(spacing: 3) {
            Text(title)
                .scaledFont(11)
                .foregroundStyle(Color.muted)
            Text(value)
                .scaledFont(14, weight: .bold)
                .foregroundStyle(isWarning ? Color.danger : Color.ink)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(isWarning ? Color.dangerSoft : Color.surfaceVariant)
        .clipShape(.rect(cornerRadius: 6))
    }
}

// MARK: - 新建盘点单 Sheet
struct CreateGoodsCheckSheet: View {
    @Environment(\.dismiss) private var dismiss
    let stores: [StoreItem]
    let onCreated: () -> Void
    
    private var session = SessionManager.shared
    @State private var checkName = ""
    @State private var checkType = 1 // 1: 临时, 2: 季度, 3: 年度
    @State private var selectedStoreId: Int? = nil
    @State private var isSubmitting = false
    @State private var errorMessage: String? = nil

    private var availableStores: [StoreItem] {
        stores.isEmpty ? session.stores : stores
    }

    private var canCreate: Bool {
        let trimmed = checkName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || isSubmitting { return false }
        if session.isSuperAdmin && selectedStoreId == nil { return false }
        return true
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("盘点单信息")) {
                    TextField("盘点单名称 (如：2026年3月全店盘点)", text: $checkName)
                    
                    Picker("盘点类型", selection: $checkType) {
                        Text("临时").tag(1)
                        Text("季度").tag(2)
                        Text("年度").tag(3)
                    }
                    .pickerStyle(SegmentedPickerStyle())
                    
                    if session.isSuperAdmin {
                        if availableStores.isEmpty {
                            HStack {
                                Text("盘点门店")
                                Spacer()
                                Text("暂无可选门店").foregroundStyle(Color.muted)
                            }
                        } else {
                            Picker("盘点门店", selection: $selectedStoreId) {
                                Text("请选择门店").tag(nil as Int?)
                                ForEach(availableStores) { st in
                                    Text(st.name).tag(st.id as Int?)
                                }
                            }
                        }
                    }
                }
                
                if let err = errorMessage {
                    Section {
                        Text(err).foregroundStyle(Color.danger).scaledFont(13)
                    }
                }
            }
            .onAppear {
                if session.isSuperAdmin && selectedStoreId == nil {
                    selectedStoreId = session.selectedStoreId ?? availableStores.first?.id
                }
            }
            .task {
                if session.isSuperAdmin && availableStores.isEmpty {
                    await session.loadStoresIfNeeded(force: true)
                    if selectedStoreId == nil {
                        selectedStoreId = session.selectedStoreId ?? session.stores.first?.id
                    }
                }
            }
            .navigationTitle("新建盘点单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: submit) {
                        if isSubmitting {
                            ProgressView()
                        } else {
                            Text("创建").bold()
                        }
                    }
                    .disabled(!canCreate)
                }
            }
        }
    }
    
    private func submit() {
        isSubmitting = true
        errorMessage = nil
        Task {
            do {
                try await ApiClient.shared.createGoodsCheck(
                    name: checkName.trimmingCharacters(in: .whitespacesAndNewlines),
                    type: checkType,
                    storeId: selectedStoreId
                )
                await MainActor.run {
                    isSubmitting = false
                    dismiss()
                    onCreated()
                }
            } catch {
                await MainActor.run {
                    isSubmitting = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}

// MARK: - 盘点单明细 (1:1 对齐 Android StocktakingDetailScreen)
@MainActor
public struct StocktakingDetailView: View {
    public let checkId: Int
    @Environment(\.dismiss) private var dismiss
    @State private var detail: StocktakingModel? = nil
    @State private var isLoading = false
    @State private var itemFilter = "all" // all, counted, mine, missing, recount, diff
    @State private var detailPage = 1
    @State private var detailLoadTask: Task<Void, Never>? = nil
    @State private var searchTask: Task<Void, Never>? = nil
    @State private var errorMessage: String? = nil
    @State private var isFinishing = false
    @State private var showFinishAlert = false

    private var session = SessionManager.shared
    private var isStoreStaff: Bool {
        session.currentUser?.role == 3
    }
    
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var gridColumns: [GridItem] {
        if sizeClass == .regular {
            return [GridItem(.adaptive(minimum: 340, maximum: .infinity), spacing: 12)]
        } else {
            return [GridItem(.flexible())]
        }
    }
    
    // 初盘/复盘录入状态
    @State private var candidateKeyword = ""
    @State private var candidates: [StocktakingCandidateModel] = []
    @State private var selectedCandidate: StocktakingCandidateModel? = nil
    @State private var candidateCountLocation = ""
    @State private var candidateSearchError: String? = nil
    @State private var isSearchingCandidates = false
    @State private var countInputQty = ""
    @State private var isAddingItem = false
    @State private var isAddingManualBatch = false
    @State private var manualBatchNo = ""
    @State private var recountTargetItem: StocktakingItemModel? = nil
    @State private var recountInputQty = ""
    @State private var isRecounting = false
    @State private var initialEditTargetItem: StocktakingItemModel? = nil
    @State private var initialEditQty = ""
    @State private var initialEditLocation = ""
    @State private var isEditingInitial = false
    
    // 货位编辑状态
    @State private var editTargetItem: StocktakingItemModel? = nil
    @State private var editLocationCode = ""
    @State private var isUpdatingLocation = false
    @State private var currentTaskID: UUID = UUID()
    
    public init(checkId: Int) {
        self.checkId = checkId
    }
    
    public var body: some View {
        AppScrollView {
            VStack(spacing: 14) {
                if isLoading && detail == nil {
                    ProgressView("正在加载盘点明细...")
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                } else if let err = errorMessage, detail == nil {
                    VStack(spacing: 16) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .scaledFont(44)
                            .foregroundStyle(Color.orange)
                        Text("加载盘点明细失败")
                            .scaledFont(16, weight: .bold)
                            .foregroundStyle(Color.ink)
                        Text(err)
                            .scaledFont(13)
                            .foregroundStyle(Color.muted)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                        Button(action: {
                            Task { await loadDetail() }
                        }) {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.clockwise")
                                Text("点击重试")
                            }
                            .scaledFont(14, weight: .medium)
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 8)
                            .background(Color.appPrimary)
                            .clipShape(.rect(cornerRadius: 8))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 60)
                } else if let item = detail {
                    if let err = errorMessage {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.circle.fill")
                                .foregroundStyle(Color.danger)
                            Text(err)
                                .scaledFont(12)
                                .foregroundStyle(Color.danger)
                            Spacer()
                            Button(action: { errorMessage = nil }) {
                                Image(systemName: "xmark")
                                    .foregroundStyle(Color.muted)
                            }
                        }
                        .padding(10)
                        .background(Color.danger.opacity(0.1))
                        .clipShape(.rect(cornerRadius: 8))
                    }
                    
                    // 1. 顶部单据信息卡片
                    AppCard(padding: 16) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(item.checkName)
                                    .scaledFont(17, weight: .bold)
                                    .foregroundStyle(Color.ink)
                                Spacer()
                                StatusPill(text: item.statusText)
                            }
                            
                            Text("单号：\(item.displayCheckNo)  ·  门店：\(item.storeName ?? "-")")
                                .scaledFont(12)
                                .foregroundStyle(Color.muted)
                            
                            Divider().foregroundStyle(Color.cardBorder)
                            
                            // 6 维指标切换器
                            let summary = item.summary
                            let total = summary?.total ?? item.totalCount ?? 0
                            let counted = summary?.counted ?? item.checkedCount ?? 0
                            let missing = summary?.missing ?? 0
                            let recount = summary?.pendingRecount ?? 0
                            let diff = summary?.adjustment ?? item.diffCount ?? 0
                            let mine = summary?.mine ?? 0
                            
                            VStack(spacing: 8) {
                                HStack(spacing: 8) {
                                    filterCell(title: "总项数", count: total, key: "all")
                                    filterCell(title: "已盘", count: counted, key: "counted")
                                    filterCell(title: "我的记录", count: mine, key: "mine")
                                }
                                HStack(spacing: 8) {
                                    filterCell(title: "漏盘", count: missing, key: "missing", isWarning: missing > 0)
                                    filterCell(title: "待复盘", count: recount, key: "recount", isWarning: recount > 0)
                                    filterCell(title: "有差异", count: diff, key: "diff", isDanger: diff > 0)
                                }
                            }
                        }
                    }
                    
                    // 2. 扫码 / 录入初盘卡片
                    if item.status != 2 {
                        AppCard(padding: 16) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("快速录入盘点实货")
                                    .scaledFont(14, weight: .bold)
                                    .foregroundStyle(Color.ink)
                                
                                SearchBarField(
                                    text: $candidateKeyword,
                                    placeholder: "搜索药材名称/编码/条码...",
                                    onSearch: { searchCandidates(force: true) },
                                    onScan: {
                                        Router.shared.presentScanner(enableOCR: true) { scannedCode in
                                            candidateKeyword = scannedCode
                                            searchCandidates(force: true)
                                        }
                                    }
                                )
                                .onChange(of: candidateKeyword) {
                                    selectedCandidate = nil
                                    candidateCountLocation = ""
                                    candidateSearchError = nil
                                    isAddingManualBatch = false
                                    manualBatchNo = ""
                                    searchCandidates(force: false)
                                }

                                if isSearchingCandidates {
                                    ProgressView("正在搜索候选商品...")
                                        .scaledFont(12)
                                }

                                if let sErr = candidateSearchError {
                                    Text(sErr)
                                        .scaledFont(12)
                                        .foregroundStyle(Color.danger)
                                }
                                
                                // 候选药品下拉/选择
                                if !candidates.isEmpty {
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack {
                                            Text("匹配到 \(candidates.count) 条记录，请选择：")
                                                .scaledFont(11)
                                                .foregroundStyle(Color.muted)
                                            Spacer()
                                            if let firstCand = candidates.first {
                                                Button(action: {
                                                    selectedCandidate = firstCand
                                                    isAddingManualBatch = true
                                                    manualBatchNo = ""
                                                    candidateCountLocation = ""
                                                    countInputQty = ""
                                                }) {
                                                    Text("+ 新增批号")
                                                        .scaledFont(11, weight: .semibold)
                                                        .foregroundStyle(Color.appPrimary)
                                                }
                                            }
                                        }
                                        
                                        ForEach(candidates) { cand in
                                            CandidateRowView(
                                                cand: cand,
                                                isSelected: selectedCandidate?.id == cand.id,
                                                showStock: !isStoreStaff,
                                                onSelect: {
                                                    isAddingManualBatch = false
                                                    manualBatchNo = ""
                                                    selectedCandidate = cand
                                                    candidateCountLocation = cand.countLocationCode ?? cand.countLocationName ?? ""
                                                    if cand.canEditRecount, let r = cand.recountQty {
                                                        countInputQty = formatQty(r)
                                                    } else if cand.canEditInitial, let f = cand.firstCountQty {
                                                        countInputQty = formatQty(f)
                                                    } else {
                                                        countInputQty = ""
                                                    }
                                                }
                                            )
                                        }
                                    }
                                }
                                
                                // 实盘数量录入
                                if let selected = selectedCandidate {
                                    VStack(alignment: .leading, spacing: 8) {
                                        if isAddingManualBatch {
                                            Text("为 \(selected.name) 新增盘点批号")
                                                .scaledFont(12, weight: .semibold)
                                                .foregroundStyle(Color.appPrimary)
                                            TextField("输入新增批号", text: $manualBatchNo)
                                                .textFieldStyle(RoundedBorderTextFieldStyle())
                                        } else {
                                            Text("已选：\(selected.name) · 批号：\(selected.batchNo?.isEmpty == false ? selected.batchNo! : "-")")
                                                .scaledFont(12, weight: .medium)
                                                .foregroundStyle(Color.ink)
                                        }

                                        if !selected.needsRecount && !selected.canEditRecount {
                                            TextField("盘点货位编码/名称（无变化可留空）", text: $candidateCountLocation)
                                                .textFieldStyle(RoundedBorderTextFieldStyle())
                                        }

                                        HStack(spacing: 8) {
                                            TextField(selected.needsRecount || selected.canEditRecount ? "输入复盘数量" : "输入实盘数量", text: $countInputQty)
                                                .keyboardType(.decimalPad)
                                                .textFieldStyle(RoundedBorderTextFieldStyle())
                                            
                                            Text(selected.unit ?? "")
                                                .scaledFont(13)
                                                .foregroundStyle(Color.muted)
                                            
                                            Button(action: submitCandidateCount) {
                                                HStack(spacing: 4) {
                                                    if isAddingItem { ProgressView() }
                                                    Text(selected.canEditRecount ? "保存复盘" : (selected.needsRecount ? "提交复盘" : (selected.canEditInitial ? "保存修改" : "确认录入"))).bold()
                                                }
                                                .scaledFont(13)
                                                .foregroundStyle(Color.white)
                                                .padding(.horizontal, 14)
                                                .padding(.vertical, 7)
                                                .background(Color.appPrimary)
                                                .clipShape(.rect(cornerRadius: 6))
                                            }
                                            .disabled(countInputQty.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isAddingItem || (isAddingManualBatch && manualBatchNo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                                        }
                                    }
                                    .padding(.top, 4)
                                }
                            }
                        }
                    }
                    
                    // 3. 盘点条目明细列表
                    let items = item.items ?? []
                    let pageTotal = item.pagination?.total ?? items.count
                    let totalPagesCount = max(1, item.pagination?.pages ?? 1)
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(
                            title: "盘点条目明细",
                            subtitle: "共 \(pageTotal) 项"
                        )
                        
                        if items.isEmpty {
                            AppCard(padding: 20) {
                                HStack {
                                    Spacer()
                                    Text("当前筛选条件下无盘点条目")
                                        .scaledFont(13)
                                        .foregroundStyle(Color.muted)
                                    Spacer()
                                }
                            }
                        } else {
                            LazyVGrid(columns: self.gridColumns, spacing: 12) {
                                ForEach(items) { row in
                                AppCard(padding: 14) {
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack {
                                            Text(row.productName)
                                                .scaledFont(14, weight: .bold)
                                                .foregroundStyle(Color.ink)
                                            Spacer()
                                            StatusPill(text: row.statusLabel)
                                            let loc = row.displayLocation
                                            if !loc.isEmpty {
                                                Text(loc)
                                                    .scaledFont(11)
                                                    .foregroundStyle(Color.appPrimaryDark)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(Color.appPrimarySoft)
                                                    .clipShape(.rect(cornerRadius: 4))
                                            }
                                        }
                                        
                                        HStack {
                                            Text("规格：\(row.productSpec)")
                                                .scaledFont(12)
                                                .foregroundStyle(Color.muted)
                                            
                                            Text("·")
                                                .scaledFont(12)
                                                .foregroundStyle(Color.muted)
                                            
                                            Text("批号：\(row.batchNo ?? "-")")
                                                .scaledFont(12)
                                                .foregroundStyle(Color.muted)
                                                
                                            Spacer()
                                            
                                            if item.status != 2 && row.itemId != nil && row.reviewStatus != 1 && row.firstCountQty != nil && (!isStoreStaff || row.canEditInitial == true || row.canEditRecount == true) {
                                                Button(action: {
                                                    editTargetItem = row
                                                    editLocationCode = row.countLocationCode ?? row.countLocationName ?? ""
                                                }) {
                                                    Image(systemName: "pencil")
                                                        .scaledFont(13)
                                                        .foregroundStyle(Color.appPrimary)
                                                        .padding(4)
                                                }
                                            }
                                        }
                                        
                                        Divider().foregroundStyle(Color.cardBorder)
                                        
                                        HStack(spacing: 12) {
                                            if !isStoreStaff {
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text("系统账面").scaledFont(11).foregroundStyle(Color.muted)
                                                    Text("\(formatQty(row.activeSystemQty)) \(row.productUnit)").scaledFont(16, weight: .bold)
                                                }
                                                Spacer()
                                            }
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text("初盘实物").scaledFont(11).foregroundStyle(Color.muted)
                                                Text(row.firstCountQty.map { "\(formatQty($0)) \(row.productUnit)" } ?? "-")
                                                    .scaledFont(16, weight: .bold)
                                                    .foregroundStyle(Color.appPrimary)
                                            }
                                            Spacer()
                                            if row.recountQty != nil {
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text("复盘实物").scaledFont(11).foregroundStyle(Color.muted)
                                                    Text("\(formatQty(row.recountQty)) \(row.productUnit)")
                                                        .scaledFont(16, weight: .bold)
                                                        .foregroundStyle(Color.appPrimaryDark)
                                                }
                                                Spacer()
                                            }
                                            if !isStoreStaff {
                                                VStack(alignment: .trailing, spacing: 2) {
                                                    Text("差异").scaledFont(11).foregroundStyle(Color.muted)
                                                    if let diff = row.displayDiff {
                                                        Text("\(diff > 0 ? "+" : "")\(formatQty(diff))")
                                                            .scaledFont(18, weight: .bold)
                                                            .foregroundStyle(diff == 0 ? Color.success : Color.danger)
                                                    } else {
                                                        Text("-")
                                                            .scaledFont(18, weight: .bold)
                                                            .foregroundStyle(Color.muted)
                                                    }
                                                }
                                            }
                                        }
                                        
                                        // 录入/复盘/修改操作入口
                                        let canRecountAction = item.status != 2 && (row.canEditRecount == true || row.needsRecount == true) && row.itemId != nil
                                        let canEditInitialAction = item.status != 2 && row.canEditInitial == true && row.itemId != nil
                                        if canRecountAction || canEditInitialAction {
                                            Divider().foregroundStyle(Color.cardBorder)
                                            HStack(spacing: 8) {
                                                Spacer()
                                                if canEditInitialAction {
                                                    Button(action: {
                                                        initialEditTargetItem = row
                                                        initialEditQty = row.firstCountQty.map { formatQty($0) } ?? ""
                                                        initialEditLocation = row.countLocationCode ?? row.countLocationName ?? ""
                                                    }) {
                                                        HStack(spacing: 4) {
                                                            Image(systemName: "pencil")
                                                            Text("修改初盘")
                                                        }
                                                        .scaledFont(12, weight: .semibold)
                                                        .foregroundStyle(Color.appPrimary)
                                                        .padding(.horizontal, 10)
                                                        .padding(.vertical, 5)
                                                        .background(Color.appPrimarySoft)
                                                        .clipShape(.rect(cornerRadius: 6))
                                                    }
                                                }
                                                if canRecountAction {
                                                    Button(action: {
                                                        recountTargetItem = row
                                                        recountInputQty = row.canEditRecount == true ? (row.recountQty.map { formatQty($0) } ?? "") : ""
                                                    }) {
                                                        HStack(spacing: 4) {
                                                            Image(systemName: "arrow.triangle.2.circlepath")
                                                            Text(row.canEditRecount == true ? "修改复盘" : "复盘录入")
                                                        }
                                                        .scaledFont(12, weight: .semibold)
                                                        .foregroundStyle(Color.appPrimary)
                                                        .padding(.horizontal, 10)
                                                        .padding(.vertical, 5)
                                                        .background(Color.appPrimarySoft)
                                                        .clipShape(.rect(cornerRadius: 6))
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            }

                            if totalPagesCount > 1 {
                                HStack {
                                    Button("上一页") {
                                        guard detailPage > 1 else { return }
                                        detailPage -= 1
                                        startLoadDetail()
                                    }
                                    .scaledFont(13, weight: .medium)
                                    .disabled(detailPage <= 1 || isLoading)

                                    Spacer()
                                    Text("第 \(detailPage) / \(totalPagesCount) 页")
                                        .scaledFont(12)
                                        .foregroundStyle(Color.muted)
                                    Spacer()

                                    Button("下一页") {
                                        guard detailPage < totalPagesCount else { return }
                                        detailPage += 1
                                        startLoadDetail()
                                    }
                                    .scaledFont(13, weight: .medium)
                                    .disabled(detailPage >= totalPagesCount || isLoading)
                                }
                                .padding(.horizontal, 8)
                                .padding(.top, 4)
                            }
                        }
                    }
                    
                    // 4. 完成盘点单按钮
                    if item.status != 2 && !isStoreStaff {
                        Button(action: { showFinishAlert = true }) {
                            HStack {
                                if isFinishing { ProgressView().padding(.trailing, 6) }
                                Text("完成并结束本次盘点").bold()
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(Color.appPrimary)
                            .foregroundStyle(Color.white)
                            .clipShape(.rect(cornerRadius: 10))
                        }
                        .disabled(isFinishing)
                        .padding(.top, 8)
                    }
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "tray")
                            .font(.system(size: 40))
                            .foregroundStyle(Color.muted)
                        Text("未找到盘点明细")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.muted)
                        Button("重新加载") {
                            Task { await loadDetail() }
                        }
                        .font(.system(size: 13))
                        .foregroundStyle(Color.appPrimary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 60)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .alert("完成盘点确认", isPresented: $showFinishAlert) {
            Button("取消", role: .cancel) {}
            Button("确认完成", role: .destructive) { finishCheck() }
        } message: {
            Text("确认后将封存本次盘点数据，是否继续？")
        }
        .sheet(item: $editTargetItem) { target in
            NavigationStack {
                Form {
                    Section(header: Text("商品信息")) {
                        Text(target.productName).font(.headline)
                        Text("规格：\(target.productSpec)").foregroundStyle(Color.muted)
                        Text("批号：\(target.batchNo?.isEmpty == false ? target.batchNo! : "-")").foregroundStyle(Color.muted)
                    }
                    
                    Section(header: Text("修改盘点货位")) {
                        TextField("输入货位编码（留空表示未变化）", text: $editLocationCode)
                    }
                }
                .navigationTitle("修改货位")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { editTargetItem = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            submitLocationUpdate(targetId: target.id)
                        }
                        .disabled(isUpdatingLocation)
                    }
                }
            }
        }
        .sheet(item: $initialEditTargetItem) { target in
            NavigationStack {
                Form {
                    Section(header: Text("修改初盘商品")) {
                        Text(target.productName).font(.headline)
                        Text("批号：\(target.batchNo?.isEmpty == false ? target.batchNo! : "-")").foregroundStyle(Color.muted)
                        if !isStoreStaff {
                            Text("账面库存：\(formatQty(target.systemQty)) \(target.productUnit)").foregroundStyle(Color.muted)
                        }
                    }

                    Section(header: Text("初盘实物与货位")) {
                        TextField("输入初盘数量", text: $initialEditQty)
                            .keyboardType(.decimalPad)
                        TextField("盘点货位编码（留空表示未变化）", text: $initialEditLocation)
                    }
                }
                .navigationTitle("修改初盘")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { initialEditTargetItem = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            submitInitialEdit(target: target)
                        }
                        .disabled(initialEditQty.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isEditingInitial)
                    }
                }
            }
        }
        .sheet(item: $recountTargetItem) { target in
            NavigationStack {
                Form {
                    Section(header: Text("复盘商品")) {
                        Text(target.productName).font(.headline)
                        if !isStoreStaff {
                            Text("账面库存：\(formatQty(target.activeSystemQty)) \(target.productUnit)").foregroundStyle(Color.muted)
                        }
                        Text("初盘数量：\(target.firstCountQty.map { "\(formatQty($0)) \(target.productUnit)" } ?? "-")").foregroundStyle(Color.muted)
                    }
                    
                    Section(header: Text("录入复盘实物数")) {
                        TextField("输入复盘数量", text: $recountInputQty)
                            .keyboardType(.decimalPad)
                    }
                }
                .navigationTitle("复盘实录")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { recountTargetItem = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("提交") {
                            submitRecount(targetId: target.id)
                        }
                        .disabled(recountInputQty.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isRecounting)
                    }
                }
            }
        }
        .background(Color.pageBackground.ignoresSafeArea(.all))
        .navigationTitle("盘点明细")
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadDetail() }
        .refreshable {
            ApiClient.shared.invalidateCache(prefixes: ["/admin/yd-goods-check/\(checkId)"])
            await loadDetail()
        }
        .onDisappear {
            searchTask?.cancel()
            detailLoadTask?.cancel()
        }
    }
    
    private func filterCell(title: String, count: Int, key: String, isWarning: Bool = false, isDanger: Bool = false) -> some View {
        Button(action: {
            itemFilter = key
            detailPage = 1
            startLoadDetail()
        }) {
            VStack(spacing: 2) {
                Text(title).scaledFont(11).foregroundStyle(Color.muted)
                Text("\(count)").scaledFont(13, weight: .bold)
                    .foregroundStyle(isDanger ? Color.danger : (isWarning ? Color.warning : (itemFilter == key ? Color.appPrimary : Color.ink)))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(itemFilter == key ? Color.appPrimarySoft : Color.surfaceVariant)
            .clipShape(.rect(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(itemFilter == key ? Color.appPrimary : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(PlainButtonStyle())
    }

    private func startLoadDetail() {
        detailLoadTask?.cancel()
        detailLoadTask = Task { await loadDetail() }
    }
    
    private func loadDetail() async {
        let taskID = UUID()
        currentTaskID = taskID
        isLoading = true
        errorMessage = nil
        do {
            let filterParam = itemFilter == "all" ? "" : (itemFilter == "diff" ? "adjustment" : itemFilter)
            let fetched = try await ApiClient.shared.fetchStocktakingDetail(id: checkId, status: filterParam, page: detailPage, pageSize: 20)
            guard !Task.isCancelled, currentTaskID == taskID else { return }
            let pages = max(1, fetched.pagination?.pages ?? 1)
            if detailPage > pages {
                detailPage = pages
                let clamped = try await ApiClient.shared.fetchStocktakingDetail(id: checkId, status: filterParam, page: detailPage, pageSize: 20)
                guard !Task.isCancelled, currentTaskID == taskID else { return }
                self.detail = clamped
            } else {
                self.detail = fetched
            }
        } catch is CancellationError {
            // ignore
        } catch {
            guard !Task.isCancelled, currentTaskID == taskID else { return }
            self.errorMessage = error.localizedDescription
        }
        if currentTaskID == taskID { isLoading = false }
    }
    
    private func searchCandidates(force: Bool = false) {
        let keyword = candidateKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
        searchTask?.cancel()
        candidateSearchError = nil
        if keyword.isEmpty {
            candidates = []
            isSearchingCandidates = false
            return
        }
        if !force && keyword.shouldSkipAutoSearch { return }
        searchTask = Task { @MainActor in
            if !force {
                do { try await Task.sleep(nanoseconds: 500_000_000) } catch { return }
            }
            guard !Task.isCancelled else { return }
            isSearchingCandidates = true
            defer { isSearchingCandidates = false }
            do {
                let res = try await ApiClient.shared.fetchGoodsCheckCandidates(checkId: checkId, keyword: keyword)
                guard !Task.isCancelled, candidateKeyword.trimmingCharacters(in: .whitespacesAndNewlines) == keyword else { return }
                self.candidates = res
                if res.count == 1, let single = res.first {
                    self.selectedCandidate = single
                    self.candidateCountLocation = single.countLocationCode ?? single.countLocationName ?? ""
                    if single.canEditRecount, let r = single.recountQty {
                        self.countInputQty = formatQty(r)
                    } else if single.canEditInitial, let f = single.firstCountQty {
                        self.countInputQty = formatQty(f)
                    } else {
                        self.countInputQty = ""
                    }
                }
            } catch is CancellationError {
                // ignore
            } catch {
                guard !Task.isCancelled else { return }
                self.candidates = []
                self.candidateSearchError = error.localizedDescription
            }
        }
    }

    private func parseNonNegativeQty(_ raw: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard let qty = Double(trimmed), qty.isFinite, qty >= 0 else { return nil }
        return qty
    }
    
    private func submitCandidateCount() {
        guard let cand = selectedCandidate else { return }
        guard let qty = parseNonNegativeQty(countInputQty) else {
            errorMessage = "请输入大于等于0的有效数字"
            return
        }
        let locTrimmed = candidateCountLocation.trimmingCharacters(in: .whitespacesAndNewlines)
        isAddingItem = true
        errorMessage = nil
        Task {
            do {
                if !isAddingManualBatch && (cand.canEditRecount || cand.needsRecount), let itemId = cand.checkItemId {
                    try await ApiClient.shared.recountGoodsCheckItem(itemId: itemId, quantity: qty)
                } else {
                    let targetBatch = isAddingManualBatch
                        ? manualBatchNo.trimmingCharacters(in: .whitespacesAndNewlines)
                        : cand.batchNo
                    let sysLocCode = isAddingManualBatch ? "" : cand.systemLocationCode
                    let sysLocName = isAddingManualBatch ? "" : cand.systemLocationName
                    try await ApiClient.shared.addGoodsCheckItem(
                        checkId: checkId,
                        productId: cand.productId,
                        quantity: qty,
                        itemId: (!isAddingManualBatch && cand.canEditInitial) ? cand.checkItemId : nil,
                        locationCode: sysLocCode,
                        locationName: sysLocName,
                        countLocationCode: locTrimmed,
                        batchNo: targetBatch
                    )
                }
                await MainActor.run {
                    isAddingItem = false
                    selectedCandidate = nil
                    candidateCountLocation = ""
                    isAddingManualBatch = false
                    manualBatchNo = ""
                    countInputQty = ""
                    candidates = []
                    candidateKeyword = ""
                }
                ApiClient.shared.invalidateCache(prefixes: ["/admin/yd-goods-check"])
                await loadDetail()
            } catch {
                await MainActor.run {
                    isAddingItem = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func submitInitialEdit(target: StocktakingItemModel) {
        guard let pid = target.productId, let itemId = target.itemId else { return }
        guard let qty = parseNonNegativeQty(initialEditQty) else {
            errorMessage = "请输入大于等于0的有效数字"
            return
        }
        isEditingInitial = true
        errorMessage = nil
        Task {
            do {
                try await ApiClient.shared.addGoodsCheckItem(
                    checkId: checkId,
                    productId: pid,
                    quantity: qty,
                    itemId: itemId,
                    locationCode: target.systemLocationCode,
                    locationName: target.systemLocationName,
                    countLocationCode: initialEditLocation.trimmingCharacters(in: .whitespacesAndNewlines),
                    batchNo: target.batchNo
                )
                await MainActor.run {
                    isEditingInitial = false
                    initialEditTargetItem = nil
                }
                ApiClient.shared.invalidateCache(prefixes: ["/admin/yd-goods-check"])
                await loadDetail()
            } catch {
                await MainActor.run {
                    isEditingInitial = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
    
    private func submitRecount(targetId: Int) {
        guard targetId > 0 else { return }
        guard let qty = parseNonNegativeQty(recountInputQty) else {
            errorMessage = "请输入大于等于0的有效数字"
            return
        }
        isRecounting = true
        errorMessage = nil
        Task {
            do {
                try await ApiClient.shared.recountGoodsCheckItem(itemId: targetId, quantity: qty)
                await MainActor.run {
                    isRecounting = false
                    recountTargetItem = nil
                    recountInputQty = ""
                }
                ApiClient.shared.invalidateCache(prefixes: ["/admin/yd-goods-check"])
                await loadDetail()
            } catch {
                await MainActor.run {
                    isRecounting = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
    
    private func submitLocationUpdate(targetId: Int) {
        guard targetId > 0 else { return }
        isUpdatingLocation = true
        errorMessage = nil
        Task {
            do {
                try await ApiClient.shared.updateGoodsCheckLocation(itemId: targetId, locationCode: editLocationCode)
                await MainActor.run {
                    isUpdatingLocation = false
                    editTargetItem = nil
                }
                ApiClient.shared.invalidateCache(prefixes: ["/admin/yd-goods-check"])
                await loadDetail()
            } catch {
                await MainActor.run {
                    isUpdatingLocation = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
    
    private func finishCheck() {
        isFinishing = true
        errorMessage = nil
        Task {
            do {
                try await ApiClient.shared.finishGoodsCheck(id: checkId)
                await MainActor.run {
                    isFinishing = false
                }
                ApiClient.shared.invalidateCache(prefixes: ["/admin/yd-goods-check"])
                await loadDetail()
            } catch {
                await MainActor.run {
                    isFinishing = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
    
    private func formatQty(_ val: Double?) -> String {
        guard let v = val else { return "-" }
        return String(format: "%g", v)
    }
}

// MARK: - 候选商品行
private struct CandidateRowView: View {
    let cand: StocktakingCandidateModel
    let isSelected: Bool
    var showStock: Bool = true
    let onSelect: () -> Void
    
    var body: some View {
        Button(action: onSelect) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(cand.name)
                            .scaledFont(13, weight: .semibold)
                            .foregroundStyle(Color.ink)
                        if cand.canEditRecount {
                            StatusPill(text: "修改复盘")
                        } else if cand.needsRecount {
                            StatusPill(text: "待复盘")
                        } else if cand.counted {
                            StatusPill(text: cand.reviewStatus == 2 ? "复核未通过" : (cand.reviewStatus == 1 ? "已复核" : "已初盘"))
                        }
                    }
                    
                    let spec = cand.specification ?? "-"
                    let batch = cand.batchNo?.isEmpty == false ? cand.batchNo! : "-"
                    let loc = cand.displayLocation
                    let stock = showStock ? (cand.currentStock.map { "  ·  库存: \(String(format: "%g", $0))" } ?? "") : ""
                    Text("规格: \(spec)  ·  批号: \(batch)  ·  货位: \(loc)\(stock)")
                        .scaledFont(11)
                        .foregroundStyle(Color.muted)
                }
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.appPrimary)
                }
            }
            .padding(8)
            .background(isSelected ? Color.appPrimarySoft : Color.surfaceVariant)
            .clipShape(.rect(cornerRadius: 6))
        }
        .buttonStyle(PlainButtonStyle())
    }
}
