import SwiftUI

// MARK: - 关于药房助手
@MainActor
public struct AboutView: View {
    var updateManager = UpdateManager.shared
    @State private var showingUpdateAlert = false
    @State private var updateMessage = ""
    @State private var updateUrl: String? = nil
    @State private var webUrlToShow: String?
    
    public init() {}
    
    public var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 20) {
                    Spacer().frame(height: 16)
                    
                    RoundedRectangle(cornerRadius: 16)
                        .fill(Color.appPrimary)
                        .frame(width: 80, height: 80)
                        .overlay(
                            Image(systemName: "cross.case.fill")
                                .scaledFont(40)
                                .foregroundStyle(Color.white)
                        )
                        .shadow(color: Color.appPrimary.opacity(0.3), radius: 8, x: 0, y: 4)
                    
                    VStack(spacing: 6) {
                        Text("药房助手 iOS 端")
                            .scaledFont(20, weight: .bold)
                        Text("Version \(Bundle.appVersion) (Build \(Bundle.appBuild))")
                            .scaledFont(13)
                            .foregroundStyle(Color.muted)
                    }
                    
                    Button(action: checkUpdate) {
                        if updateManager.isChecking {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        } else {
                            Text("检查新版本")
                                .scaledFont(15, weight: .bold)
                        }
                    }
                    .foregroundStyle(Color.white)
                    .frame(width: 160, height: 44)
                    .background(Color.appPrimary)
                    .clipShape(.rect(cornerRadius: 22))
                    .disabled(updateManager.isChecking)
                    
                    AppCard(padding: 16) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("功能特性").scaledFont(14, weight: .bold)
                            Text("• 现代化 SwiftUI 全量原生重构\n• 本地 OCR 与条码识别\n• 4路智能条码扫码分发（取货码、加工计划、设备、库存）\n• 适配 iOS 18 及以上版本")
                                .scaledFont(13)
                                .foregroundStyle(Color.muted)
                                .lineSpacing(4)
                        }
                    }
                    .padding(.horizontal, 16)
                    
                    Spacer(minLength: 24)
                    
                    VStack(spacing: 4) {
                        HStack(spacing: 12) {
                            Button("《隐私政策》") {
                                webUrlToShow = "privacy_policy"
                            }
                            Text("·")
                                .foregroundStyle(Color.muted)
                            Button("《用户协议》") {
                                webUrlToShow = "user_agreement"
                            }
                        }
                        .scaledFont(12)
                        .foregroundStyle(Color.appPrimary)
                        
                        if let beianURL = URL(string: "https://beian.miit.gov.cn/") {
                            Link("沪ICP备2026040883号-2A", destination: beianURL)
                                .scaledFont(11.5)
                                .foregroundStyle(Color.muted)
                        }
                        
                        Text("上海光影韵律科技有限公司 版权所有")
                            .scaledFont(11)
                            .foregroundStyle(Color.muted.opacity(0.8))
                    }
                    .padding(.bottom, 16)
                }
                .frame(minHeight: geometry.size.height)
            }
        }
        .background(Color.pageBackground.ignoresSafeArea())
        .navigationTitle("关于药房助手")
        .navigationBarTitleDisplayMode(.inline)
        .alert("检查更新", isPresented: $showingUpdateAlert) {
            if let urlStr = updateUrl, let url = URL(string: urlStr) {
                Button("前往更新") {
                    UIApplication.shared.open(url)
                }
            }
            Button("确定", role: .cancel) {}
        } message: {
            Text(updateMessage)
        }
        .sheet(item: Binding<String?>(
            get: { webUrlToShow },
            set: { webUrlToShow = $0 }
        )) { type in
            NavigationStack {
                InlineWebView(type: type)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("关闭") {
                                webUrlToShow = nil
                            }
                        }
                    }
            }
        }
    }
    
    private func checkUpdate() {
        Task { @MainActor in
            do {
                // 手动点击检查新版本，强制忽略时间间隔限制
                let info = try await updateManager.checkUpdate(force: true)
                if info.hasUpdate {
                    let notes = info.releaseNotes?.joined(separator: "\n") ?? "有新版本发布，请前往更新。"
                    self.updateMessage = "发现新版本: \(info.versionName ?? "")\n\n\(notes)"
                    self.updateUrl = info.downloadUrl
                } else {
                    self.updateMessage = "当前已是最新版本"
                    self.updateUrl = nil
                }
                self.showingUpdateAlert = true
            } catch {
                self.updateMessage = "检查更新失败: \(error.localizedDescription)"
                self.updateUrl = nil
                self.showingUpdateAlert = true
            }
        }
    }
}
