import SwiftUI

@MainActor
public struct E6ImportsView: View {
    @Bindable private var router = Router.shared
    var session = SessionManager.shared
    @State private var searchText = ""
    @State private var selectedStatus: Int? = nil
    @State private var orderDate: String = E6ImportsView.dateFormatter.string(from: Date())
    
    @State private var page: Int = 1
    @State private var hasMore: Bool = true
    @State private var isLoadingMore: Bool = false
    @State private var loadMoreError: String? = nil
    @State private var totalCount: Int = 0
    @State private var showDatePicker = false
    @State private var tempPickerDate = Date()
    @State private var e6Imports: [E6ImportItem] = []
    @State private var selectedIds: Set<Int> = []
    @State private var isLoading = false
    @State private var errorMessage: String? = nil
    @State private var currentTaskID: UUID = UUID()
    
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var gridColumns: [GridItem] {
        if sizeClass == .regular {
            return [GridItem(.adaptive(minimum: 340, maximum: .infinity), spacing: 12, alignment: .top)]
        } else {
            return [GridItem(.flexible())]
        }
    }
    @State private var loadTask: Task<Void, Never>? = nil
    @State private var splitSelectedDetailId: Int? = nil
    @State private var successNotice: String? = nil
    
    // 驳回弹窗
    @State private var rejectTargetId: Int? = nil
    @State private var rejectionReason = ""
    @State private var isRejecting = false
    
    // 确认排产 / 合并排产 Sheet
    @State private var confirmTargetItems: [E6ImportItem]? = nil
    
    private let statusOptions: [(Int?, String)] = [
        (nil, "全部"), (0, "待确认"), (1, "待映射"), (2, "导入异常"),
        (3, "已生成处方"), (4, "已驳回"), (5, "已取消"), (6, "数据冲突"), (7, "处理中")
    ]
    
    private var todayString: String {
        return E6ImportsView.dateFormatter.string(from: Date())
    }
    
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
    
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
                                Text("E6导入详情")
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
                            
                            E6ImportDetailView(id: detailId)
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
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                // 顶部标题与搜索操作栏
                VStack(spacing: 10) {
                    SectionHeader(title: "E6诊所处方导入", subtitle: "核对E6订单，确认后生成处方与加工计划") {
                        Button(action: { startLoadE6Imports() }) {
                            HStack(spacing: 4) {
                                if isLoading {
                                    ProgressView().scaleEffect(0.7).tint(.appPrimary)
                                } else {
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                }
                                Text(isLoading ? "同步中" : "同步")
                            }
                            .scaledFont(13, weight: .semibold)
                            .foregroundStyle(isLoading ? Color.muted : Color.appPrimary)
                        }
                        .disabled(isLoading)
                    }
                    
                    SearchBarField(
                        text: $searchText,
                        placeholder: "搜索订单号、顾客、电话或销售员号",
                        onSearch: { startLoadE6Imports() },
                        onScan: { router.presentScanner() }
                    )
                    
                    // 日期快捷切换与日期选择（选择与展示合二为一）
                    HStack(spacing: 8) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                Button(action: {
                                    orderDate = orderDate == todayString ? "" : todayString
                                    startLoadE6Imports()
                                }) {
                                    Text("今日订单")
                                        .scaledFont(12, weight: orderDate == todayString ? .semibold : .medium)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                        .foregroundStyle(orderDate == todayString ? Color.appPrimary : Color.ink)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(orderDate == todayString ? Color.appPrimarySoft : Color.surface)
                                        .clipShape(.rect(cornerRadius: 6))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6)
                                                .stroke(orderDate == todayString ? Color.appPrimary.opacity(0.4) : Color.cardBorder, lineWidth: 1)
                                        )
                                }
                                
                                Button(action: {
                                    orderDate = ""
                                    startLoadE6Imports()
                                }) {
                                    Text("全部日期")
                                        .scaledFont(12, weight: orderDate.isEmpty ? .semibold : .medium)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                        .foregroundStyle(orderDate.isEmpty ? Color.appPrimary : Color.ink)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(orderDate.isEmpty ? Color.appPrimarySoft : Color.surface)
                                        .clipShape(.rect(cornerRadius: 6))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6)
                                                .stroke(orderDate.isEmpty ? Color.appPrimary.opacity(0.4) : Color.cardBorder, lineWidth: 1)
                                        )
                                }
                            }
                        }
                        
                        Spacer(minLength: 4)
                        
                        // 自定义日期选择与当前日期展示合二为一
                        Button(action: {
                            let formatter = DateFormatter()
                            formatter.dateFormat = "yyyy-MM-dd"
                            tempPickerDate = formatter.date(from: orderDate) ?? Date()
                            showDatePicker = true
                        }) {
                            HStack(spacing: 5) {
                                Image(systemName: "calendar")
                                    .scaledFont(12)
                                    .foregroundStyle(orderDate.isEmpty ? Color.ink : Color.appPrimary)
                                
                                Text(orderDate.isEmpty ? "选择日期" : "日期: \(orderDate)")
                                    .scaledFont(12, weight: orderDate.isEmpty ? .medium : .semibold)
                                    .foregroundStyle(orderDate.isEmpty ? Color.ink : Color.appPrimary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                
                                if !orderDate.isEmpty {
                                    Button(action: {
                                        orderDate = ""
                                        startLoadE6Imports()
                                    }) {
                                        Image(systemName: "xmark.circle.fill")
                                            .scaledFont(11)
                                            .foregroundStyle(Color.appPrimary.opacity(0.8))
                                    }
                                    .buttonStyle(.plain)
                                } else {
                                    // 占位符保证按钮不显示时宽度完全一致
                                    Image(systemName: "xmark.circle.fill")
                                        .scaledFont(11)
                                        .opacity(0)
                                }
                            }
                            .frame(width: 140)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(orderDate.isEmpty ? Color.surface : Color.appPrimarySoft)
                            .clipShape(.rect(cornerRadius: 6))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(orderDate.isEmpty ? Color.cardBorder : Color.appPrimary.opacity(0.4), lineWidth: 1)
                            )
                        }
                    }
                    
                    // 状态筛选 Chips
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(statusOptions, id: \.1) { opt in
                                SegmentedButton(
                                    label: opt.1,
                                    isSelected: selectedStatus == opt.0,
                                    action: {
                                        selectedStatus = opt.0
                                        startLoadE6Imports()
                                    }
                                )
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 8)
                .onChange(of: selectedStatus) { _, _ in NotificationCenter.default.post(name: NSNotification.Name("ScrollToTop"), object: nil) }
        .background(Color.pageBackground.ignoresSafeArea(.all))
                
                // 提示栏
                if let notice = successNotice {
                    Text(notice)
                        .scaledFont(13)
                        .foregroundStyle(Color.success)
                        .padding(.vertical, 4)
                }
                
                // 导入订单列表
                if isLoading && e6Imports.isEmpty {
                    ProgressView("正在同步 E6 处方导入记录...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.pageBackground.ignoresSafeArea(.all))
                } else if let error = errorMessage, !error.isEmpty {
                    Spacer()
                    Text(error).foregroundStyle(Color.danger).scaledFont(14).padding()
                    Spacer()
                } else if e6Imports.isEmpty {
                    Spacer()
                    VStack(spacing: 12) {
                        Image(systemName: "icloud.and.arrow.down")
                            .scaledFont(48)
                            .foregroundStyle(Color.muted)
                        Text("暂无符合条件的 E6 处方单")
                            .scaledFont(15)
                            .foregroundStyle(Color.muted)
                    }
                    Spacer()
                } else {
                    AppScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            Text("共 \(totalCount) 条记录")
                                .scaledFont(12)
                                .foregroundStyle(Color.muted)
                                .padding(.horizontal, 4)
                            
                            LazyVGrid(columns: self.gridColumns, spacing: 12) {
                                ForEach(e6Imports) { item in
                                AppCard(padding: 16) {
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack(alignment: .center) {
                                            // 多选勾选框
                                            if item.canReview {
                                                Button(action: {
                                                    if selectedIds.contains(item.id) {
                                                        selectedIds.remove(item.id)
                                                    } else {
                                                        selectedIds.insert(item.id)
                                                    }
                                                }) {
                                                    Image(systemName: selectedIds.contains(item.id) ? "checkmark.circle.fill" : "circle")
                                                        .foregroundStyle(selectedIds.contains(item.id) ? .appPrimary : .muted)
                                                        .scaledFont(18)
                                                }
                                                .buttonStyle(PlainButtonStyle())
                                                .padding(.trailing, 2)
                                            }
                                            
                                            Text(item.displayCustomer)
                                                .scaledFont(16, weight: .bold)
                                                .foregroundStyle(Color.ink)
                                            Spacer()
                                            HStack(spacing: 6) {
                                                StatusPill(text: item.isPaidBool ? "已付款" : "未付款")
                                                StatusPill(text: item.statusText)
                                            }
                                        }
                                        
                                        let phoneStr = item.displayPhone
                                        let maskedPhone = phoneStr.count == 11 ? "\(phoneStr.prefix(3))****\(phoneStr.suffix(4))" : phoneStr
                                        Text("\(maskedPhone)  ·  单号：\(item.displayOrderNo)")
                                            .scaledFont(12.5)
                                            .foregroundStyle(Color.ink)
                                        
                                        Text("\(formatDateTimeToMinute(item.displayDate))  ·  \(item.displayDose)剂  ·  ¥\(String(format: "%.2f", item.displayPrice))")
                                            .scaledFont(12)
                                            .foregroundStyle(Color.muted)
                                        
                                        Text("操作员：\(item.displayOperator)  ·  销售员：\(item.displaySalesperson)")
                                            .scaledFont(12)
                                            .foregroundStyle(Color.muted)
                                            .lineLimit(1)
                                        
                                        if let err = item.errorMessage, !err.isEmpty {
                                            HStack(alignment: .top, spacing: 4) {
                                                Image(systemName: "exclamationmark.triangle.fill")
                                                    .foregroundStyle(Color.danger)
                                                    .scaledFont(12)
                                                Text(err)
                                                    .scaledFont(12)
                                                    .foregroundStyle(Color.danger)
                                                    .lineLimit(2)
                                            }
                                            .padding(6)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .background(Color.dangerSoft)
                                            .clipShape(.rect(cornerRadius: 6))
                                        }
                                        
                                        // 操作栏按钮
                                        Divider().foregroundStyle(Color.cardBorder).padding(.top, 2)
                                        
                                        HStack(spacing: 8) {
                                            if item.canReview {
                                                Button(action: {
                                                    rejectTargetId = item.id
                                                    rejectionReason = ""
                                                }) {
                                                    Text("驳回")
                                                        .scaledFont(12, weight: .medium)
                                                        .foregroundStyle(Color.danger)
                                                        .padding(.horizontal, 10)
                                                        .padding(.vertical, 6)
                                                        .background(Color.dangerSoft)
                                                        .clipShape(.rect(cornerRadius: 6))
                                                }
                                            }
                                            
                                            if item.canReview {
                                                Button(action: { revalidate(id: item.id) }) {
                                                    Text("重校验")
                                                        .scaledFont(12, weight: .medium)
                                                        .foregroundStyle(Color.appPrimary)
                                                        .padding(.horizontal, 10)
                                                        .padding(.vertical, 6)
                                                        .background(Color.appPrimarySoft)
                                                        .clipShape(.rect(cornerRadius: 6))
                                                }
                                            }
                                            
                                            Spacer()
                                            
                                            if item.canConfirm {
                                                Button(action: {
                                                    confirmTargetItems = [item]
                                                }) {
                                                    HStack(spacing: 4) {
                                                        Image(systemName: "checkmark.circle.fill")
                                                        Text("确认导入")
                                                    }
                                                    .scaledFont(12.5, weight: .bold)
                                                    .foregroundStyle(Color.white)
                                                    .padding(.horizontal, 12)
                                                    .padding(.vertical, 6)
                                                    .background(Color.appPrimary)
                                                    .clipShape(.rect(cornerRadius: 6))
                                                }
                                            }
                                        }
                                    }
                                }
                                .onTapGesture {
                                    hideKeyboard()
                                    if sizeClass == .regular {
                                        splitSelectedDetailId = item.id
                                    } else {
                                        router.navigate(to: .e6ImportDetail(id: item.id))
                                    }
                                }
                            }
                            }
                            Group {
                                if hasMore && !e6Imports.isEmpty {
                                    if loadMoreError != nil {
                                        Button(action: {
                                            loadMoreError = nil
                                            Task { await loadMoreE6Imports() }
                                        }) {
                                            HStack(spacing: 6) {
                                                Image(systemName: "arrow.clockwise")
                                                Text("加载更多失败，点击重试")
                                            }
                                            .scaledFont(13)
                                            .foregroundStyle(Color.muted)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 16)
                                        }
                                    } else if !isLoading {
                                        ProgressView()
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 16)
                                            .task(id: "\(page)-\(e6Imports.count)-\(isLoading)") {
                                                await loadMoreE6Imports()
                                            }
                                    }
                                }
                            }
                            .padding(.bottom, selectedIds.isEmpty ? 0 : 64)
                        }
                        .padding(16)
                    }
                    .refreshable {
                        loadTask?.cancel()
                        ApiClient.shared.invalidateCache(prefixes: ["/admin/e6/imports"])
                        loadMoreError = nil
                        await loadE6Imports(targetPage: 1, isLoadMore: false)
                    }
                
                    .background(Color.pageBackground.ignoresSafeArea(.all))
                }
            }
            
            // 底部多选批量合并浮动条
            if !selectedIds.isEmpty {
                VStack {
                    HStack {
                        Text("已选择 \(selectedIds.count) 项")
                            .scaledFont(14, weight: .bold)
                            .foregroundStyle(Color.white)
                        Spacer()
                        Button(action: {
                            let items = e6Imports.filter { selectedIds.contains($0.id) }
                            confirmTargetItems = items
                        }) {
                            Text("合并为单处方")
                                .scaledFont(13, weight: .bold)
                                .foregroundStyle(Color.appPrimary)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(Color.white)
                                .clipShape(.rect(cornerRadius: 8))
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Color.appPrimary)
                    .clipShape(.rect(cornerRadius: 12))
                    .shadow(radius: 6)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                }
            }
        }
        .sheet(item: Binding<IdentifiableIntWrapper?>(
            get: { rejectTargetId.map { IdentifiableIntWrapper(id: $0) } },
            set: { rejectTargetId = $0?.id }
        )) { wrapper in
            NavigationStack {
                Form {
                    Section(header: Text("驳回原因"), footer: Text("驳回后该订单将无法自动导入排产")) {
                        TextField("请输入驳回原因", text: $rejectionReason)
                    }
                }
                .navigationTitle("驳回 E6 订单")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { rejectTargetId = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("确认驳回") {
                            submitReject(id: wrapper.id)
                        }
                        .foregroundStyle(Color.danger)
                        .disabled(rejectionReason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isRejecting)
                    }
                }
            }
        }
        .sheet(item: Binding<E6ConfirmItemsWrapper?>(
            get: { confirmTargetItems.map { E6ConfirmItemsWrapper(items: $0) } },
            set: { confirmTargetItems = $0?.items }
        )) { wrapper in
            E6ConfirmFormSheet(items: wrapper.items) {
                selectedIds.removeAll()
                confirmTargetItems = nil
                startLoadE6Imports()
            }
        }
        .sheet(isPresented: $showDatePicker) {
            NavigationStack {
                VStack(spacing: 0) {
                    DatePicker("选择订单日期", selection: $tempPickerDate, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .environment(\.locale, Locale(identifier: "zh_CN"))
                        .padding()
                    Spacer()
                }
                .navigationTitle("选择订单日期")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { showDatePicker = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("确定") {
                            let formatter = DateFormatter()
                            formatter.dateFormat = "yyyy-MM-dd"
                            orderDate = formatter.string(from: tempPickerDate)
                            showDatePicker = false
                            startLoadE6Imports()
                        }
                    }
                }
            }
            .presentationDetents([.height(450)])
        }
        .onChange(of: session.selectedStoreId) { _, _ in
            startLoadE6Imports()
        }
        .scrollDismissesKeyboard(.interactively)
        .task {
            await loadE6Imports()
        }
        .onDisappear {
            loadTask?.cancel()
        }
        .storeScopedToolbar(title: "E6诊所处方导入")
    }
    
    private func startLoadE6Imports() {
        loadTask?.cancel()
        loadMoreError = nil
        loadTask = Task { await loadE6Imports(targetPage: 1, isLoadMore: false) }
    }
    
    private func loadMoreE6Imports() async {
        guard hasMore && !isLoadingMore && !isLoading && loadMoreError == nil else { return }
        await loadE6Imports(targetPage: page + 1, isLoadMore: true)
    }

    private func loadE6Imports(targetPage: Int = 1, isLoadMore: Bool = false) async {
        let taskID = UUID()
        currentTaskID = taskID
        if !isLoadMore {
            isLoading = true
            errorMessage = nil
            loadMoreError = nil
        } else {
            isLoadingMore = true
            loadMoreError = nil
        }
        defer {
            if currentTaskID == taskID {
                isLoading = false
                isLoadingMore = false
            }
        }
        do {
            let res = try await ApiClient.shared.fetchE6Imports(
                keyword: searchText.trimmingCharacters(in: .whitespacesAndNewlines),
                status: selectedStatus,
                orderDate: orderDate,
                storeId: session.selectedStoreId,
                page: targetPage,
                pageSize: 20
            )
            guard !Task.isCancelled, currentTaskID == taskID else { return }
            
            self.page = targetPage
            if isLoadMore {
                let existingIds = Set(self.e6Imports.map(\.id))
                let uniqueNewItems = res.items.filter { !existingIds.contains($0.id) }
                self.e6Imports.append(contentsOf: uniqueNewItems)
                self.totalCount = res.total
                self.hasMore = !uniqueNewItems.isEmpty && self.e6Imports.count < res.total
            } else {
                self.e6Imports = res.items
                self.totalCount = res.total
                self.hasMore = !res.items.isEmpty && self.e6Imports.count < res.total
            }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, currentTaskID == taskID else { return }
            if isLoadMore {
                self.loadMoreError = error.localizedDescription
            } else {
                self.errorMessage = error.localizedDescription
            }
        }
    }
    
    private func revalidate(id: Int) {
        Task {
            do {
                try await ApiClient.shared.revalidateE6Import(id: id)
                await MainActor.run {
                    successNotice = "已完成重校验"
                }
                startLoadE6Imports()
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
    
    private func submitReject(id: Int) {
        isRejecting = true
        Task {
            do {
                try await ApiClient.shared.rejectE6Import(id: id, reason: rejectionReason)
                await MainActor.run {
                    isRejecting = false
                    rejectTargetId = nil
                    successNotice = "已成功驳回订单"
                }
                startLoadE6Imports()
            } catch {
                await MainActor.run {
                    isRejecting = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}

// 辅助包装器
private struct IdentifiableIntWrapper: Identifiable {
    let id: Int
}

private struct E6ConfirmItemsWrapper: Identifiable {
    var id: String { items.map { "\($0.id)" }.joined(separator: "_") }
    let items: [E6ImportItem]
}


struct BatchDraftDatePicker: View {
    @Binding var draft: BatchDraft

    var body: some View {
        DatePicker(
            "加工日期",
            selection: $draft.processDate,
            displayedComponents: .date
        )
        .environment(\.locale, Locale(identifier: "zh_CN"))
        .id(draft.datePickerId)
        .onChange(of: draft.processDate) { _, _ in
            draft.datePickerId = UUID()
        }
        .scaledFont(13)
        .padding(.horizontal, 6)
    }
}

// MARK: - E6 确认排产 / 合并排产表单 Sheet (对齐 Android E6ImportConfirmScreen)
struct BatchDraft: Identifiable {
    let id: UUID
    var dose: String
    var processTypeId: Int = 0
    var scheduleType: Int // 1: 指定日期, 2: 等待通知
    var processDate: Date
    var datePickerId = UUID()
    
    init(id: UUID = UUID(), dose: String = "1", scheduleType: Int = 1, processDate: Date = Date()) {
        self.id = id
        self.dose = dose
        self.scheduleType = scheduleType
        self.processDate = processDate
    }
}

struct E6ConfirmFormSheet: View {
    @Environment(\.dismiss) private var dismiss
    let items: [E6ImportItem]
    let onDone: () -> Void
    
    @State private var customerName = ""
    @State private var phone = ""
    @State private var prescriptionRemark = ""
    @State private var totalDoseStr = "1"
    @State private var batchCountStr = "1"
    @State private var selectedDoctorId = 0
    @State private var selectedProcessTypeId = 0
    @State private var bagsPerDose = "2"
    @State private var volumeMl = "200"
    @State private var pickupMethod = 0
    @State private var batchDrafts: [BatchDraft] = []
    
    @State private var doctors: [DoctorItem] = []
    @State private var processTypes: [DictionaryItem] = []
    @State private var isSubmitting = false
    @State private var errorMessage: String? = nil
    @State private var currentTaskID: UUID = UUID()
    
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var gridColumns: [GridItem] {
        if sizeClass == .regular {
            return [GridItem(.adaptive(minimum: 340, maximum: .infinity), spacing: 12, alignment: .top)]
        } else {
            return [GridItem(.flexible())]
        }
    }
    
    private var isMerge: Bool { items.count > 1 }
    private var hasPrescription: Bool {
        items.first?.prescriptionId != nil && (items.first?.prescriptionId ?? 0) > 0
    }
    
    private var selectedProcessType: DictionaryItem? {
        processTypes.first { $0.id == selectedProcessTypeId }
    }
    
    private var isDecoction: Bool {
        guard let pt = selectedProcessType else { return true }
        let code = pt.code?.uppercased() ?? ""
        let name = pt.name
        return code == "DECOCTION" || name.contains("代煎") || name.contains("煎")
    }
    
    private var totalDose: Int {
        Int(totalDoseStr) ?? 0
    }
    
    private var allocatedDose: Int {
        batchDrafts.reduce(0) { $0 + (Int($1.dose) ?? 0) }
    }
    
    private var validBatches: Bool {
        totalDose > 0 &&
        allocatedDose == totalDose &&
        !batchDrafts.isEmpty &&
        batchDrafts.allSatisfy { (Int($0.dose) ?? 0) > 0 }
    }
    
    private var canSubmit: Bool {
        !isSubmitting &&
        !customerName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        (hasPrescription || selectedDoctorId > 0) &&
        selectedProcessTypeId > 0 &&
        validBatches &&
        (!isDecoction || ((Int(bagsPerDose) ?? 0) > 0 && (Int(volumeMl) ?? 0) > 0))
    }
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    // 顶部标题
                    SectionHeader(
                        title: isMerge ? "合并订单并生成处方" : "确认导入并生成加工计划",
                        subtitle: isMerge ? "已选择 \(items.count) 个E6订单" : "核对信息后提交，生成处方和加工计划"
                    )
                    
                    if let err = errorMessage {
                        AppCard(padding: 12) {
                            HStack {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(Color.danger)
                                Text(err)
                                    .scaledFont(13)
                                    .foregroundStyle(Color.danger)
                                Spacer()
                                Button("关闭") { errorMessage = nil }
                                    .scaledFont(12, weight: .bold)
                                    .foregroundStyle(Color.appPrimary)
                            }
                        }
                    }
                    
                    // 1. 顾客与处方卡片
                    AppCard(padding: 16) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("顾客与处方")
                                .scaledFont(15, weight: .bold)
                                .foregroundStyle(Color.ink)
                            
                            Divider().foregroundStyle(Color.cardBorder)
                            
                            InputField(title: "顾客姓名 *", placeholder: "请输入顾客姓名", text: $customerName)
                            
                            InputField(title: "手机号", placeholder: "请输入手机号", text: $phone, keyboardType: .phonePad)
                            
                            HStack(spacing: 12) {
                                InputField(
                                    title: "总剂数 *",
                                    placeholder: "剂数",
                                    text: Binding(
                                        get: { totalDoseStr },
                                        set: { val in
                                            let filtered = val.filter { $0.isNumber }
                                            totalDoseStr = filtered
                                            autoAllocateBatches(total: Int(filtered), count: Int(batchCountStr))
                                        }
                                    ),
                                    keyboardType: .numberPad
                                )
                                
                                InputField(
                                    title: "批次数",
                                    placeholder: "批次",
                                    text: Binding(
                                        get: { batchCountStr },
                                        set: { val in
                                            let filtered = val.filter { $0.isNumber }
                                            batchCountStr = filtered
                                            autoAllocateBatches(total: Int(totalDoseStr), count: Int(filtered))
                                        }
                                    ),
                                    keyboardType: .numberPad
                                )
                            }
                            
                            // 系统医生选择
                            VStack(alignment: .leading, spacing: 6) {
                                Text("系统医生\(hasPrescription ? "" : " *")")
                                    .scaledFont(13, weight: .medium)
                                    .foregroundStyle(Color.ink)
                                
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        ForEach(doctors) { doc in
                                            SegmentedButton(
                                                label: doc.name,
                                                isSelected: selectedDoctorId == doc.id
                                            ) {
                                                selectedDoctorId = doc.id
                                            }
                                        }
                                    }
                                    .padding(2) // 防止阴影和描边被裁切
                                }
                            }
                            .padding(.top, 4)
                            
                            // 加工方式选择
                            VStack(alignment: .leading, spacing: 6) {
                                Text("加工方式 *")
                                    .scaledFont(13, weight: .medium)
                                    .foregroundStyle(Color.ink)
                                
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        ForEach(processTypes) { pt in
                                            SegmentedButton(
                                                label: pt.name,
                                                isSelected: selectedProcessTypeId == pt.id
                                            ) {
                                                selectedProcessTypeId = pt.id
                                                for i in batchDrafts.indices {
                                                    batchDrafts[i].processTypeId = 0
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            .padding(.top, 4)
                        }
                    }
                    
                    // 2. 加工批次卡片
                    AppCard(padding: 16) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(alignment: .center) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("加工批次")
                                        .scaledFont(15, weight: .bold)
                                        .foregroundStyle(Color.ink)
                                    Text("系统已自动分配，可逐批设置剂数、日期或等待通知")
                                        .scaledFont(12)
                                        .foregroundStyle(Color.muted)
                                }
                                Spacer()
                                Button(action: {
                                    autoAllocateBatches(total: Int(totalDoseStr), count: batchDrafts.count)
                                }) {
                                    Text("重新自动分配")
                                        .scaledFont(12, weight: .semibold)
                                        .foregroundStyle(Color.appPrimary)
                                }
                            }
                            
                            Divider().foregroundStyle(Color.cardBorder)
                            
                            ForEach(Array(batchDrafts.enumerated()), id: \.element.id) { index, draft in
                                if index < batchDrafts.count {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack(spacing: 8) {
                                        Text("第\(index + 1)批")
                                            .scaledFont(13, weight: .bold)
                                            .foregroundStyle(Color.ink)
                                            .frame(minWidth: 46, alignment: .leading)
                                        
                                        HStack {
                                            Text("剂数:")
                                                .scaledFont(13)
                                                .foregroundStyle(Color.muted)
                                            TextField("剂数", text: $batchDrafts[index].dose)
                                                .keyboardType(.numberPad)
                                                .scaledFont(14, weight: .semibold)
                                                .foregroundStyle(Color.ink)
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(Color.surface)
                                        .clipShape(.rect(cornerRadius: 8))
                                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.cardBorder, lineWidth: 1))
                                        
                                        if batchDrafts.count > 1 {
                                            Button(action: {
                                                deleteBatch(at: index)
                                            }) {
                                                Text("删除")
                                                    .scaledFont(12, weight: .medium)
                                                    .foregroundStyle(Color.danger)
                                                    .padding(.horizontal, 8)
                                                    .padding(.vertical, 6)
                                            }
                                        }
                                    }
                                    
                                    HStack(spacing: 8) {
                                        SegmentedButton(
                                            label: "指定日期",
                                            isSelected: batchDrafts[index].scheduleType == 1
                                        ) {
                                            batchDrafts[index].scheduleType = 1
                                        }
                                        .frame(maxWidth: .infinity)
                                        
                                        SegmentedButton(
                                            label: "等待通知",
                                            isSelected: batchDrafts[index].scheduleType == 2
                                        ) {
                                            batchDrafts[index].scheduleType = 2
                                        }
                                        .frame(maxWidth: .infinity)
                                    }
                                    
                                    HStack(spacing: 6) {
                                        Text("加工")
                                            .scaledFont(12)
                                            .foregroundStyle(Color.muted)
                                        ScrollView(.horizontal, showsIndicators: false) {
                                            HStack(spacing: 6) {
                                                ForEach(processTypes, id: \.id) { type in
                                                    let isSelected = batchDrafts[index].processTypeId == type.id || (batchDrafts[index].processTypeId == 0 && selectedProcessTypeId == type.id)
                                                    SegmentedButton(
                                                        label: type.name.isEmpty ? "加工" : type.name,
                                                        isSelected: isSelected
                                                    ) {
                                                        batchDrafts[index].processTypeId = type.id
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    .padding(.top, 4)
                                    
                                    if batchDrafts[index].scheduleType == 1 {
                                        BatchDraftDatePicker(draft: $batchDrafts[index])
                                    }
                                }
                                .padding(10)
                                .background(Color.pageBackground.opacity(0.6))
                                .clipShape(.rect(cornerRadius: 8))
                                }
                            }
                            
                            HStack {
                                Text("已分配 \(allocatedDose) / \(totalDose) 剂")
                                    .scaledFont(13, weight: .bold)
                                    .foregroundStyle(allocatedDose == totalDose ? Color.success : Color.danger)
                                
                                Spacer()
                                
                                if totalDose > 0 && batchDrafts.count < totalDose {
                                    Button(action: addBatch) {
                                        HStack(spacing: 4) {
                                            Image(systemName: "plus.circle.fill")
                                            Text("新增批次")
                                        }
                                        .scaledFont(13, weight: .semibold)
                                        .foregroundStyle(Color.appPrimary)
                                    }
                                }
                            }
                            .padding(.top, 4)
                        }
                    }
                    
                    // 3. 代煎参数卡片 (当工艺为代煎时)
                    if isDecoction {
                        AppCard(padding: 16) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("代煎参数")
                                    .scaledFont(15, weight: .bold)
                                    .foregroundStyle(Color.ink)
                                
                                Divider().foregroundStyle(Color.cardBorder)
                                
                                HStack(spacing: 12) {
                                    InputField(
                                        title: "每剂袋数 *",
                                        placeholder: "默认2袋",
                                        text: $bagsPerDose,
                                        keyboardType: .numberPad
                                    )
                                    
                                    InputField(
                                        title: "每袋毫升 *",
                                        placeholder: "默认200ml",
                                        text: $volumeMl,
                                        keyboardType: .numberPad
                                    )
                                }
                            }
                        }
                    }
                    
                    // 4. 取货方式卡片
                    AppCard(padding: 16) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("取货方式 *")
                                .scaledFont(15, weight: .bold)
                                .foregroundStyle(Color.ink)
                            
                            HStack(spacing: 8) {
                                let methods = ["自提", "跑腿", "快递"]
                                ForEach(Array(methods.enumerated()), id: \.offset) { idx, name in
                                    SegmentedButton(
                                        label: name,
                                        isSelected: pickupMethod == idx
                                    ) {
                                        pickupMethod = idx
                                    }
                                }
                            }
                        }
                    }
                    
                    // 5. 提交按钮
                    Button(action: submit) {
                        HStack {
                            if isSubmitting {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                    .padding(.trailing, 4)
                            }
                            Text(isMerge ? "确认合并并生成" : "确认导入并生成加工计划")
                                .scaledFont(15, weight: .bold)
                                .foregroundStyle(Color.white)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(canSubmit ? Color.appPrimary : Color.muted.opacity(0.4))
                        .clipShape(.rect(cornerRadius: 10))
                    }
                    .disabled(!canSubmit)
                    .padding(.top, 6)
                    .padding(.bottom, 20)
                }
                .padding(16)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Color.pageBackground.ignoresSafeArea(.all))
            .navigationTitle(isMerge ? "合并订单" : "确认导入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .task {
                initDefaults()
                await loadBaseData()
            }
        }
    }
    
    private func initDefaults() {
        if let first = items.first {
            customerName = first.customerName ?? first.patientName ?? ""
            phone = first.phone ?? ""
            prescriptionRemark = first.remark ?? ""
            if let dId = first.doctorMapping?.doctorId ?? first.doctorMapping?.doctor?.id, dId > 0 {
                selectedDoctorId = dId
            }
        }
        let sumDoses = items.reduce(0) { $0 + $1.displayDose }
        totalDoseStr = "\(max(sumDoses, 1))"
        batchCountStr = "1"
        autoAllocateBatches(total: max(sumDoses, 1), count: 1)
    }
    
    private func autoAllocateBatches(total: Int? = nil, count: Int? = nil) {
        let tDose = max(total ?? (Int(totalDoseStr) ?? 1), 1)
        let bCount = min(max(count ?? (Int(batchCountStr) ?? 1), 1), tDose)
        let base = tDose / bCount
        let remainder = tDose % bCount
        var curDate = Date()
        var newBatches: [BatchDraft] = []
        
        for i in 0..<bCount {
            let bDose = base + (i < remainder ? 1 : 0)
            let bDate = curDate
            newBatches.append(BatchDraft(
                id: UUID(),
                dose: "\(bDose)",
                scheduleType: 1,
                processDate: bDate
            ))
            // 顺延天数：按照前一批剂数递增日期，贴合患者服药周期
            curDate = Calendar.current.date(byAdding: .day, value: bDose, to: curDate) ?? curDate
        }
        self.batchDrafts = newBatches
        self.batchCountStr = "\(bCount)"
    }
    
    private func addBatch() {
        var nextDate = Date()
        if let last = batchDrafts.last {
            let lastDose = Int(last.dose) ?? 1
            nextDate = Calendar.current.date(byAdding: .day, value: lastDose, to: last.processDate) ?? Date()
        }
        batchDrafts.append(BatchDraft(
            id: UUID(),
            dose: "1",
            scheduleType: 1,
            processDate: nextDate
        ))
        batchCountStr = "\(batchDrafts.count)"
    }
    
    private func deleteBatch(at index: Int) {
        guard batchDrafts.count > 1 else { return }
        batchDrafts.remove(at: index)
        batchCountStr = "\(batchDrafts.count)"
    }
    
    private func loadBaseData() async {
        do {
            async let d = ApiClient.shared.fetchDoctors()
            async let pt = ApiClient.shared.fetchProcessTypes()
            let (docList, ptList) = try await (d, pt)
            self.doctors = docList
            self.processTypes = ptList
            if selectedProcessTypeId == 0, let firstPt = ptList.first {
                self.selectedProcessTypeId = firstPt.id
            }
            if selectedDoctorId == 0, let firstDoc = docList.first {
                self.selectedDoctorId = firstDoc.id
            }
        } catch { errorMessage = error.localizedDescription }
    }
    
    private func submit() {
        guard canSubmit else { return }
        isSubmitting = true
        errorMessage = nil
        
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        
        let bags = Int(bagsPerDose) ?? 2
        let volume = Int(volumeMl) ?? 200
        
        var batches: [[String: Any]] = []
        for draft in batchDrafts {
            let bDose = Int(draft.dose) ?? 1
            var b: [String: Any] = [
                "totalDose": bDose,
                "scheduleType": draft.scheduleType
            ]
            if draft.processTypeId > 0 {
                b["processTypeId"] = draft.processTypeId
            }
            if draft.scheduleType == 1 {
                b["processDate"] = dateFormatter.string(from: draft.processDate)
            }
            if isDecoction {
                b["bagCount"] = bDose * bags
                b["volumeMl"] = volume
            }
            batches.append(b)
        }
        
        let firstBatch = batchDrafts.first
        let firstScheduleType = firstBatch?.scheduleType ?? 1
        let firstProcessDate = (firstScheduleType == 1 && firstBatch != nil) ? dateFormatter.string(from: firstBatch!.processDate) : nil
        
        var payload: [String: Any] = [
            "customerName": customerName.trimmingCharacters(in: .whitespacesAndNewlines),
            "phone": phone.trimmingCharacters(in: .whitespacesAndNewlines),
            "prescriptionRemark": prescriptionRemark.trimmingCharacters(in: .whitespacesAndNewlines),
            "remark": prescriptionRemark.trimmingCharacters(in: .whitespacesAndNewlines),
            "totalDose": totalDose,
            "doseCount": totalDose,
            "pickupMethod": pickupMethod,
            "scheduleType": firstScheduleType,
            "batches": batches
        ]
        if let fDate = firstProcessDate {
            payload["processDate"] = fDate
        }
        if isDecoction {
            payload["bagsPerDose"] = bags
            payload["volumeMl"] = volume
        }
        if selectedDoctorId > 0 { payload["doctorId"] = selectedDoctorId }
        if selectedProcessTypeId > 0 { payload["processTypeId"] = selectedProcessTypeId }
        
        Task {
            do {
                if isMerge {
                    let ids = items.map { $0.id }
                    payload["ids"] = ids
                    payload["importIds"] = ids
                    try await ApiClient.shared.mergeE6Imports(payload: payload)
                } else if let single = items.first {
                    try await ApiClient.shared.confirmE6Import(id: single.id, payload: payload)
                }
                await MainActor.run {
                    isSubmitting = false
                    dismiss()
                    onDone()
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

// MARK: - E6 导入确认详情 (对齐 Android E6ImportDetailScreen)
@MainActor
public struct E6ImportDetailView: View {
    public let id: Int
    @Bindable private var router = Router.shared
    @Environment(\.dismiss) private var dismiss
    @State private var isSuccess = false
    @State private var isLoading = false
    @State private var isConfirming = false
    @State private var isShowingConfirmSheet = false
    @State private var detail: E6ImportItem? = nil
    @State private var errorMessage: String? = nil
    @State private var currentTaskID: UUID = UUID()
    
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var gridColumns: [GridItem] {
        if sizeClass == .regular {
            return [GridItem(.adaptive(minimum: 340, maximum: .infinity), spacing: 12, alignment: .top)]
        } else {
            return [GridItem(.flexible())]
        }
    }
    
    public init(id: Int) {
        self.id = id
    }
    
    public var body: some View {
        ScrollView {
            LazyVGrid(columns: self.gridColumns, spacing: 14) {
                if isLoading && detail == nil {
                    ProgressView("正在加载订单详情...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.pageBackground.ignoresSafeArea(.all))
                } else if detail == nil {
                    VStack(spacing: 12) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .scaledFont(36)
                            .foregroundStyle(Color.muted)
                        Text(errorMessage ?? "未能加载订单详情")
                            .scaledFont(14)
                            .foregroundStyle(Color.muted)
                            .multilineTextAlignment(.center)
                        Button("点击重试") {
                            Task { await loadDetail() }
                        }
                        .scaledFont(14, weight: .bold)
                        .foregroundStyle(Color.appPrimary)
                        .padding(.top, 4)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
                } else if let item = detail {
                    if let err = errorMessage {
                        AppCard(padding: 12) {
                            HStack {
                                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.danger)
                                Text(err).scaledFont(13).foregroundStyle(Color.danger)
                                Spacer()
                                Button("关闭") { errorMessage = nil }.scaledFont(12, weight: .bold)
                            }
                        }
                    }
                    
                    // 1. 订单基本信息卡片
                    AppCard(padding: 16) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("订单信息")
                                    .scaledFont(15, weight: .bold)
                                    .foregroundStyle(Color.ink)
                                Spacer()
                                StatusPill(text: item.statusText)
                            }
                            
                            Divider().foregroundStyle(Color.cardBorder)
                            
                            E6DetailLine(label: "E6订单号", value: item.displayOrderNo)
                            // 日期不带时间
                            E6DetailLine(label: "订单时间", value: formatDateTimeToMinute(item.displayDate))
                            E6DetailLine(label: "顾客", value: item.displayCustomer)
                            
                            let phoneStr = item.displayPhone
                            let maskedPhone = phoneStr.count == 11 ? "\(phoneStr.prefix(3))****\(phoneStr.suffix(4))" : phoneStr
                            E6DetailLine(label: "手机号", value: maskedPhone.isEmpty ? "-" : maskedPhone)
                            E6DetailLine(label: "操作员", value: item.displayOperator)
                            E6DetailLine(label: "销售员", value: item.displaySalesperson)
                            
                            E6DetailLine(label: "剂数", value: "\(item.displayDose)剂")
                            E6DetailLine(label: "付款", value: item.isPaidBool ? "已付款" : "未付款", valueColor: item.isPaidBool ? .success : .orange, isBold: true)
                            E6DetailLine(label: "总价", value: "¥\(String(format: "%.2f", item.displayPrice))", valueColor: .danger, isBold: true)
                            
                            if let rem = item.remark, !rem.isEmpty {
                                E6DetailLine(label: "备注", value: rem)
                            }
                            if let err = item.errorMessage, !err.isEmpty {
                                E6DetailLine(label: "错误信息", value: err, valueColor: .danger, isBold: true)
                            }
                        }
                    }
                    
                    // 2. 对应处方卡片 (如果已有对应处方)
                    if let rx = item.prescription {
                        AppCard(padding: 16) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("对应处方")
                                    .scaledFont(15, weight: .bold)
                                    .foregroundStyle(Color.ink)
                                
                                Divider().foregroundStyle(Color.cardBorder)
                                
                                E6DetailLine(label: "处方号", value: rx.prescriptionNo ?? "CF-\(rx.id)")
                                E6DetailLine(label: "状态", value: rx.statusText)
                                
                                Button(action: {
                                    router.navigate(to: .prescriptionDetail(id: rx.id))
                                }) {
                                    Text("查看对应处方")
                                        .scaledFont(13, weight: .semibold)
                                        .foregroundStyle(Color.white)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 38)
                                        .background(Color.appPrimary)
                                        .clipShape(.rect(cornerRadius: 8))
                                }
                                .padding(.top, 4)
                            }
                        }
                    }
                    
                    // 3. 加工计划卡片 (如果已有加工计划)
                    if let plan = item.processingPlan {
                        AppCard(padding: 16) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("加工计划")
                                    .scaledFont(15, weight: .bold)
                                    .foregroundStyle(Color.ink)
                                
                                Divider().foregroundStyle(Color.cardBorder)
                                
                                InfoRowItem(label: "计划状态", value: plan.statusText)
                                InfoRowItem(label: "加工剂数", value: "\(plan.totalDose ?? 0)剂")
                                if let pRem = plan.processRemark, !pRem.isEmpty {
                                    InfoRowItem(label: "加工备注", value: pRem)
                                }
                            }
                        }
                    }
                    
                    // 4. E6处方明细卡片
                    if let rawItems = item.rawPayload?.items, !rawItems.isEmpty {
                        AppCard(padding: 16) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("E6处方明细（\(rawItems.count)项）")
                                    .scaledFont(15, weight: .bold)
                                    .foregroundStyle(Color.ink)
                                
                                Divider().foregroundStyle(Color.cardBorder)
                                
                                // 表头
                                HStack {
                                    Text("药材名称").scaledFont(11).foregroundStyle(Color.muted).frame(maxWidth: .infinity, alignment: .leading)
                                    Text("剂数").scaledFont(11).foregroundStyle(Color.muted).frame(width: 40, alignment: .trailing)
                                    Text("单剂量").scaledFont(11).foregroundStyle(Color.muted).frame(width: 60, alignment: .trailing)
                                    Text("总量").scaledFont(11).foregroundStyle(Color.muted).frame(width: 60, alignment: .trailing)
                                }
                                
                                ForEach(Array(rawItems.enumerated()), id: \.offset) { index, rItem in
                                    HStack {
                                        Text("\(index + 1). \(rItem.name ?? "-")")
                                            .scaledFont(12)
                                            .foregroundStyle(Color.ink)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        Text(String(format: "%g", rItem.doseCount ?? 0))
                                            .scaledFont(12)
                                            .foregroundStyle(Color.ink)
                                            .frame(width: 40, alignment: .trailing)
                                        Text("\(String(format: "%g", rItem.quantity ?? 0))\(rItem.unit ?? "")")
                                            .scaledFont(12)
                                            .foregroundStyle(Color.ink)
                                            .frame(width: 60, alignment: .trailing)
                                        Text("\(String(format: "%g", rItem.totalQuantity ?? 0))\(rItem.unit ?? "")")
                                            .scaledFont(12, weight: .semibold)
                                            .foregroundStyle(Color.ink)
                                            .frame(width: 60, alignment: .trailing)
                                    }
                                    .padding(.vertical, 3)
                                }
                            }
                        }
                    }
                    
                    // 5. 确认操作按钮 (弹出完整排产表单)
                    if item.status == 0 {
                        Button(action: { isShowingConfirmSheet = true }) {
                            HStack {
                                Text(item.prescriptionId == nil ? "确认导入并生成加工计划" : "重新生成加工计划")
                                    .scaledFont(15, weight: .bold)
                                    .foregroundStyle(Color.white)
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(Color.appPrimary)
                            .clipShape(.rect(cornerRadius: 10))
                        }
                        .padding(.top, 6)
                    }
                    
                    if item.canReview {
                        Button(action: {
                            Task {
                                do {
                                    try await ApiClient.shared.revalidateE6Import(id: item.id)
                                    await loadDetail()
                                } catch {
                                    await MainActor.run {
                                        self.errorMessage = "重校验失败: \(error.localizedDescription)"
                                    }
                                }
                            }
                        }) {
                            Text("重校验")
                                .scaledFont(15, weight: .bold)
                                .foregroundStyle(Color.appPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                                .background(Color.appPrimarySoft)
                                .clipShape(.rect(cornerRadius: 10))
                        }
                        .padding(.top, 6)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .scrollDismissesKeyboard(.immediately)
        .background(Color.pageBackground.ignoresSafeArea(.all))
        .navigationTitle("订单详情")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $isShowingConfirmSheet) {
            if let item = detail {
                E6ConfirmFormSheet(items: [item]) {
                    Task { await loadDetail() }
                }
            }
        }
        .task { await loadDetail() }
        .refreshable {
            ApiClient.shared.invalidateCache(prefixes: ["/admin/e6/imports/\(id)"])
            await loadDetail()
        }
    }
    
    private func loadDetail() async {
        let taskID = UUID()
        currentTaskID = taskID
        isLoading = true
        errorMessage = nil
        defer {
            if currentTaskID == taskID {
                isLoading = false
            }
        }
        do {
            let res = try await ApiClient.shared.fetchE6ImportDetail(id: id)
            guard !Task.isCancelled else { return }
            self.detail = res
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            let desc = error.localizedDescription
            if !desc.lowercased().contains("cancel") && !desc.isEmpty {
                self.errorMessage = desc
            }
        }
    }
    
    private func confirmAction() {
        HapticManager.shared.impact()
        isConfirming = true
        errorMessage = nil
        Task {
            do {
                try await ApiClient.shared.confirmE6Import(id: id)
                await MainActor.run {
                    isConfirming = false
                    isSuccess = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                        dismiss()
                    }
                }
            } catch {
                await MainActor.run {
                    isConfirming = false
                    errorMessage = "导入失败: \(error.localizedDescription)"
                }
            }
        }
    }
}

struct E6DetailLine: View {
    var label: String
    var value: String
    var valueColor: Color = .ink
    var isBold: Bool = false
    
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .scaledFont(14)
                .foregroundStyle(Color.muted)
                .frame(width: 76, alignment: .leading)
            Text(value)
                .scaledFont(14, weight: isBold ? .semibold : .regular)
                .foregroundStyle(valueColor)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 3)
    }
}
