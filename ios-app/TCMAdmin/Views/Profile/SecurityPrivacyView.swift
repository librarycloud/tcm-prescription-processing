import SwiftUI

@MainActor
public struct SecurityPrivacyView: View {
    @State private var sessions: [SessionItem] = []
    @State private var isLoading = true
    @State private var isRevokingId: String? = nil
    @State private var showRevokeAllAlert = false
    @State private var revokeErrorMessage: String? = nil
    
    public init() {}
    
    private func fetchSessions() async {
        do {
            isLoading = true
            let fetched = try await ApiClient.shared.fetchSessions()
            sessions = fetched.sorted {
                if $0.isCurrent != $1.isCurrent {
                    return $0.isCurrent
                }
                return $0.lastActiveAt > $1.lastActiveAt
            }
        } catch {
            print("Failed to fetch sessions: \(error)")
        }
        isLoading = false
    }
    
    private func revokeSession(jti: String) async {
        isRevokingId = jti
        do {
            try await ApiClient.shared.revokeSession(jti: jti)
            // 只有后端确认成功才从本地移除，避免幽灵记录
            sessions.removeAll { $0.jti == jti }
        } catch {
            revokeErrorMessage = "退出失败，请检查网络后重试"
        }
        isRevokingId = nil
    }
    
    private func revokeAllOtherSessions() async {
        let otherSessions = sessions.filter { !$0.isCurrent }
        for session in otherSessions {
            do {
                try await ApiClient.shared.revokeSession(jti: session.jti)
            } catch {
                print("Failed to revoke session \(session.jti): \(error)")
            }
        }
        await fetchSessions()
    }
    
    public var body: some View {
        Group {
            ScrollView {
                VStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("登录设备管理")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Color.muted)
                            .padding(.horizontal, 16)
                            .padding(.top, 16)
                        
                        AppCard(padding: 0) {
                            VStack(spacing: 0) {
                                if isLoading {
                                    ProgressView()
                                        .padding(.vertical, 24)
                                        .frame(maxWidth: .infinity)
                                } else {
                                    ForEach(Array(sessions.enumerated()), id: \.element.jti) { index, session in
                                        SessionRow(
                                            session: session,
                                            isRevoking: isRevokingId == session.jti,
                                            onRevoke: {
                                                Task {
                                                    await revokeSession(jti: session.jti)
                                                }
                                            }
                                        )
                                        
                                        if index < sessions.count - 1 {
                                            Divider().padding(.leading, 16)
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        
                        Text("这些是当前登录了你账号的设备。如果有不认识的设备，或者已经不再使用的设备，请将其退出登录。")
                            .font(.system(size: 13))
                            .foregroundColor(Color.muted)
                            .padding(.horizontal, 24)
                            .padding(.top, 4)
                    }
                    
                    if !isLoading && sessions.filter({ !$0.isCurrent }).count > 0 {
                        Button(action: { showRevokeAllAlert = true }) {
                            Text("退出所有其他设备")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(.red)
                                .frame(maxWidth: .infinity)
                                .padding()
                                .background(Color.surface)
                                .cornerRadius(12)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12)
                                        .stroke(Color.cardBorder, lineWidth: 1)
                                )
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                    }
                }
                .padding(.bottom, 32)
            }
            .background(Color.pageBackground.ignoresSafeArea())
        }
        .navigationTitle("安全与隐私")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await fetchSessions()
        }
        .alert("退出所有其他设备", isPresented: $showRevokeAllAlert) {
            Button("取消", role: .cancel) {}
            Button("确认退出", role: .destructive) {
                Task {
                    await revokeAllOtherSessions()
                }
            }
        } message: {
            Text("确认将当前账号在所有其他设备上退出登录吗？")
        }
        .alert("操作失败", isPresented: Binding(
            get: { revokeErrorMessage != nil },
            set: { if !$0 { revokeErrorMessage = nil } }
        )) {
            Button("确定", role: .cancel) {}
        } message: {
            Text(revokeErrorMessage ?? "")
        }
    }
}

@MainActor
struct SessionRow: View {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    let session: SessionItem
    let isRevoking: Bool
    let onRevoke: () -> Void
    
    @State private var showRevokeConfirm = false
    
    private var timeText: String {
        let date = Date(timeIntervalSince1970: session.lastActiveAt / 1000)
        return Self.formatter.string(from: date)
    }
    
    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(session.deviceName.isEmpty ? "未知设备" : session.deviceName)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(Color.ink)
                        
                        if session.isCurrent {
                            Text("当前设备")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(Color.success)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.success.opacity(0.1))
                                .cornerRadius(4)
                        }
                    }
                    
                    VStack(alignment: .leading, spacing: 4) {
                        let ipText = session.ip.isEmpty ? "未知 IP" : session.ip
                        Label("\(ipText) (\(session.location ?? "未知地域"))", systemImage: "network")
                            .font(.caption)
                            .foregroundColor(Color.muted)
                        
                        Label("活跃于 \(timeText)", systemImage: "clock")
                            .font(.caption)
                            .foregroundColor(Color.muted)
                    }
                }
                
                Spacer()
                
                if !session.isCurrent {
                    Button(action: { showRevokeConfirm = true }) {
                        if isRevoking {
                            ProgressView()
                                .scaleEffect(0.8)
                        } else {
                            Text("退出")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(.red)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.red.opacity(0.1))
                                .cornerRadius(8)
                        }
                    }
                    .disabled(isRevoking)
                }
            }
            .padding(16)
        }
        .background(Color.surface)
        .alert("退出登录", isPresented: $showRevokeConfirm) {
            Button("取消", role: .cancel) {}
            Button("确认", role: .destructive) {
                onRevoke()
            }
        } message: {
            Text("确认将当前账号在 \(session.deviceName.isEmpty ? "该设备" : session.deviceName) 上退出登录吗？")
        }
    }
}
