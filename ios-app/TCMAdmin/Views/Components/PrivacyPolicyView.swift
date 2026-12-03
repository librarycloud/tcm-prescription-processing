import SwiftUI
import WebKit

struct InlineWebView: UIViewRepresentable {
    let type: String

    func makeUIView(context: Context) -> WKWebView {
        return WKWebView()
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        let safeType = (type == "user_agreement") ? "user_agreement" : "privacy_policy"
        let baseUrl = ApiClient.shared.baseURL
        let encodedBaseUrl = (try? JSONEncoder().encode(baseUrl)).flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
        let encodedType = (try? JSONEncoder().encode(safeType)).flatMap { String(data: $0, encoding: .utf8) } ?? "\"privacy_policy\""
        let fallbackText = safeType == "user_agreement"
            ? """
              <h2>药房助手 用户协议</h2>
              <p>本应用为中药处方加工与药房工作台管理系统客户端，仅供授权药房工作人员使用。</p>
              <p>使用前请先在登录页右上角“服务器设置”中配置所在药房的合法后端服务地址。登录后的所有业务操作均需遵守所在机构的操作规范与数据安全管理制度。</p>
              <p>如需查看完整的机构定制版《用户协议》，请先配置有效的服务器地址并连接网络。</p>
              """
            : """
              <h2>药房助手 隐私政策</h2>
              <p>上海光影韵律科技有限公司（以下简称“我们”）非常重视您的个人信息与隐私保护。</p>
              <ul>
                <li><strong>相机与相册权限</strong>：仅在您主动使用扫码识别条码/二维码、拍摄或上传处方原件与调配凭证时调用。</li>
                <li><strong>通知权限</strong>：仅用于向您推送处方、加工状态及门店调拨的业务提醒，可在系统设置或应用内随时关闭。</li>
                <li><strong>本地网络权限</strong>：用于连接您手动配置的企业/药房内网服务器 API。</li>
                <li><strong>数据存储</strong>：登录凭证安全存储于系统钥匙串（Keychain），业务数据仅与您配置的服务器通信，不会上传至无关第三方。</li>
              </ul>
              <p>如需查看完整协议正文，请先在服务器设置中配置有效的药房后端服务地址。</p>
              """
        let encodedFallback = (try? JSONEncoder().encode(fallbackText)).flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""

        let htmlData = """
        <!DOCTYPE html>
        <html lang="zh-CN">
        <head>
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <style>
                :root { color-scheme: light dark; }
                body { font-family: -apple-system, sans-serif; line-height: 1.6; padding: 16px; color: #222; background: transparent; }
                @media (prefers-color-scheme: dark) {
                    body { color: #e5e5e7; }
                    pre { background: #1c1c1e; }
                }
                .loading { text-align: center; color: #666; margin-top: 50px; }
                .notice { font-size: 12px; color: #888; margin-bottom: 12px; }
                img { max-width: 100%; height: auto; }
                pre { background: #f6f8fa; padding: 16px; overflow: auto; border-radius: 6px; white-space: pre-wrap; }
                blockquote { border-left: 4px solid #dfe2e5; padding: 0 15px; color: #6a737d; margin: 0 0 16px 0; }
            </style>
        </head>
        <body>
            <div id="content"><div class="loading">加载中...</div></div>
            <script>
                const baseUrl = \(encodedBaseUrl);
                const docType = \(encodedType);
                const fallbackHtml = \(encodedFallback);
                function escapeHtml(str) {
                    return String(str)
                        .replace(/&/g, '&amp;')
                        .replace(/</g, '&lt;')
                        .replace(/>/g, '&gt;')
                        .replace(/"/g, '&quot;')
                        .replace(/'/g, '&#39;');
                }
                function renderSimpleMarkdown(md) {
                    const lines = String(md).split(/\\r?\\n/);
                    return lines.map(line => {
                        const t = escapeHtml(line);
                        if (t.startsWith('### ')) return '<h3>' + t.slice(4) + '</h3>';
                        if (t.startsWith('## ')) return '<h2>' + t.slice(3) + '</h2>';
                        if (t.startsWith('# ')) return '<h1>' + t.slice(2) + '</h1>';
                        if (t.startsWith('- ') || t.startsWith('* ')) return '<p>• ' + t.slice(2) + '</p>';
                        if (!t.trim()) return '<br/>';
                        return '<p>' + t + '</p>';
                    }).join('');
                }
                fetch(baseUrl + '/app/legal-docs')
                    .then(res => {
                        if (!res.ok) throw new Error('HTTP ' + res.status);
                        return res.json();
                    })
                    .then(json => {
                        const data = json.code === 0 ? json.data : (json || {});
                        const md = data[docType];
                        if (!md) {
                            document.getElementById('content').innerHTML = fallbackHtml;
                        } else {
                            document.getElementById('content').innerHTML = renderSimpleMarkdown(md);
                        }
                    })
                    .catch(() => {
                        document.getElementById('content').innerHTML = '<div class="notice">暂未连接到药房服务器，当前展示本地离线概要：</div>' + fallbackHtml;
                    });
            </script>
        </body>
        </html>
        """
        uiView.loadHTMLString(htmlData, baseURL: nil)
    }
}

// MARK: - 隐私政策提示弹窗
public struct PrivacyPolicyView: View {
    public var onAgree: () -> Void
    public var onDisagree: (() -> Void)? = nil
    @State private var webUrlToShow: String?
    @State private var showDisagreeAlert = false
    @State private var isRejected = false

    public init(onAgree: @escaping () -> Void, onDisagree: (() -> Void)? = nil) {
        self.onAgree = onAgree
        self.onDisagree = onDisagree
    }

    public var body: some View {
        ZStack {
            Color.black.opacity(0.4).ignoresSafeArea()

            if isRejected {
                // 拒绝后友好禁用态，杜绝 exit(0) 导致苹果拒审
                VStack(spacing: 20) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(Color.appPrimary)

                    Text("服务暂未开启")
                        .font(.title3)
                        .fontWeight(.bold)
                        .foregroundStyle(Color.ink)

                    Text("由于您暂未同意《隐私政策》与《用户协议》，药房助手暂无法向您提供处方管理及加工流转服务。\n\n如需继续使用，请点击下方按钮重新阅读并同意协议。若暂不使用，可直接上滑或按 Home 键退出。")
                        .font(.subheadline)
                        .foregroundStyle(Color.muted)
                        .multilineTextAlignment(.center)
                        .lineSpacing(4)

                    Button(action: {
                        isRejected = false
                    }) {
                        Text("重新阅读协议并同意")
                            .bold()
                            .padding(.horizontal, 24)
                            .padding(.vertical, 12)
                            .background(Color.appPrimary)
                            .foregroundStyle(Color.white)
                            .clipShape(.rect(cornerRadius: 10))
                    }
                    .padding(.top, 8)
                }
                .padding(28)
                .background(Color(UIColor.systemBackground))
                .clipShape(.rect(cornerRadius: 16))
                .padding(32)
                .shadow(radius: 12)
            } else {
                VStack(spacing: 20) {
                    Text("隐私政策与用户协议")
                        .font(.headline)
                        .fontWeight(.bold)

                    Text("感谢您使用本应用！我们非常重视您的个人信息和隐私保护。在您使用本应用前，请仔细阅读[《隐私政策》](privacy_policy)和[《用户协议》](user_agreement)。\n\n我们将在获得您的明确同意后，在您使用对应功能时申请相机、相册或通知等必要权限。")
                        .font(.body)
                        .tint(.blue)
                        .environment(\.openURL, OpenURLAction { url in
                            self.webUrlToShow = url.absoluteString
                            return .handled
                        })

                    HStack(spacing: 40) {
                        Button(action: {
                            showDisagreeAlert = true
                        }) {
                            Text("暂不同意")
                                .foregroundStyle(Color.gray)
                        }

                        Button(action: onAgree) {
                            Text("同 意")
                                .bold()
                                .padding(.horizontal, 20)
                                .padding(.vertical, 8)
                                .background(Color.blue)
                                .foregroundStyle(Color.white)
                                .clipShape(.rect(cornerRadius: 8))
                        }
                    }
                }
                .padding(24)
                .background(Color(UIColor.systemBackground))
                .clipShape(.rect(cornerRadius: 16))
                .padding(32)
            }
        }
        .alert("温馨提示", isPresented: $showDisagreeAlert) {
            Button("重新阅读", role: .cancel) {}
            Button("暂不使用", role: .destructive) {
                isRejected = true
                onDisagree?()
            }
        } message: {
            Text("若不同意《隐私政策》和《用户协议》，应用将无法提供相关核心服务。您可以按手机 Home 键退出应用或重新阅读协议。")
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
}

extension String: @retroactive Identifiable {
    public var id: String { self }
}
