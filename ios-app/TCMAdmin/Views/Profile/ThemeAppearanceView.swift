import SwiftUI

// MARK: - 主题与外观
@MainActor
public struct ThemeAppearanceView: View {
    var theme = ThemeManager.shared
    
    let themeModes = [("跟随系统", 0, "circle.lefthalf.filled"),
                      ("浅色模式", 1, "sun.max.fill"),
                      ("深色模式", 2, "moon.fill")]
    
    let presets = [
        ("本草蓝", "#2563EB"),
        ("国风绿", "#059669"),
        ("典雅紫", "#7C3AED"),
        ("深砖红", "#B91C1C"),
        ("琥珀黄", "#D97706"),
        ("青黛", "#0F766E"),
        ("沉香褐", "#78350F"),
        ("胭脂红", "#BE123C"),
        ("天青蓝", "#0284C7"),
        ("石绿", "#10B981"),
        ("水墨灰", "#475569")
    ]
    
    public init() {}
    
    public var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                // 实时预览卡片 (Live Theme Preview)
                LiveThemePreviewCard()
                
                // 外观模式 (Segmented Theme Selector)
                VStack(alignment: .leading, spacing: 10) {
                    Text("外观风格")
                        .scaledFont(16, weight: .bold)
                        .foregroundStyle(Color.ink)
                        .padding(.horizontal, 4)
                    
                    HStack(spacing: 12) {
                        ForEach(themeModes, id: \.1) { mode in
                            let isSelected = theme.colorSchemeMode == mode.1
                            
                            VStack(spacing: 8) {
                                Image(systemName: mode.2)
                                    .scaledFont(20)
                                    .foregroundStyle(isSelected ? Color.appPrimary : Color.muted)
                                
                                Text(mode.0)
                                    .scaledFont(13, weight: isSelected ? .bold : .medium)
                                    .foregroundStyle(isSelected ? Color.appPrimary : Color.ink)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(isSelected ? Color.appPrimarySoft : Color.surface)
                            .clipShape(.rect(cornerRadius: 12))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(isSelected ? Color.appPrimary : Color.cardBorder, lineWidth: isSelected ? 2 : 1)
                            )
                            .onTapGesture {
                                theme.colorSchemeMode = mode.1
                            }
                        }
                    }
                }
                
                // 字体大小
                VStack(alignment: .leading, spacing: 10) {
                    Text("界面字体")
                        .scaledFont(16, weight: .bold)
                        .foregroundStyle(Color.ink)
                        .padding(.horizontal, 4)
                    
                    let fontGears = [("标准", 0), ("中大", 1), ("大号", 2), ("特大", 3)]
                    AppCard(padding: 16) {
                        HStack(spacing: 0) {
                            ForEach(fontGears, id: \.1) { gear in
                                let isSelected = theme.fontSizeGear == gear.1
                                Text(gear.0)
                                    .font(.system(size: (14 + CGFloat(gear.1)) * ThemeManager.shared.fontScale, weight: isSelected ? .bold : .medium))
                                    .foregroundStyle(isSelected ? Color.white : Color.ink)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(isSelected ? Color.appPrimary : Color.clear)
                                    .clipShape(.rect(cornerRadius: 8))
                                    .onTapGesture {
                                        theme.fontSizeGear = gear.1
                                    }
                            }
                        }
                        .padding(4)
                        .background(Color.surface)
                        .clipShape(.rect(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.cardBorder, lineWidth: 1))
                    }
                }
                
                // 主题强调色 (Theme Accent)
                VStack(alignment: .leading, spacing: 10) {
                    Text("本草主题色彩")
                        .scaledFont(16, weight: .bold)
                        .foregroundStyle(Color.ink)
                        .padding(.horizontal, 4)
                    
                    AppCard(padding: 16) {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 20) {
                            ForEach(presets, id: \.1) { item in
                                let isSelected = theme.themeColorHex.uppercased() == item.1.uppercased()
                                
                                VStack(spacing: 8) {
                                    ZStack {
                                        Circle()
                                            .fill(Color(hex: item.1))
                                            .frame(width: 40, height: 40)
                                        
                                        if isSelected {
                                            Image(systemName: "checkmark")
                                                .scaledFont(14, weight: .bold)
                                                .foregroundStyle(Color.white)
                                        }
                                    }
                                    .overlay(
                                        Circle()
                                            .stroke(isSelected ? Color.ink.opacity(0.1) : Color.clear, lineWidth: 2)
                                            .frame(width: 46, height: 46)
                                    )
                                    
                                    Text(item.0)
                                        .scaledFont(12, weight: isSelected ? .bold : .regular)
                                        .foregroundStyle(isSelected ? Color.appPrimary : Color.ink)
                                }
                                .onTapGesture {
                                    theme.themeColorHex = item.1
                                }
                            }
                            
                            // 自定义颜色
                            let isCustom = !presets.contains(where: { $0.1.uppercased() == theme.themeColorHex.uppercased() })
                            VStack(spacing: 8) {
                                ZStack {
                                    ColorPicker("", selection: Binding(get: {
                                        Color(hex: theme.themeColorHex)
                                    }, set: { newColor in
                                        let uiColor = UIColor(newColor)
                                        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
                                        uiColor.getRed(&r, green: &g, blue: &b, alpha: nil)
                                        let hex = String(format: "#%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
                                        theme.themeColorHex = hex
                                    }))
                                    .labelsHidden()
                                    .scaleEffect(1.2)
                                    .frame(width: 40, height: 40)
                                    
                                    if !isCustom {
                                        Circle()
                                            .fill(Color(UIColor.systemGray5).opacity(0.8))
                                            .frame(width: 40, height: 40)
                                            .allowsHitTesting(false)
                                        
                                        Image(systemName: "paintpalette")
                                            .scaledFont(16, weight: .semibold)
                                            .foregroundStyle(Color.ink)
                                            .allowsHitTesting(false)
                                    }
                                }
                                .overlay(
                                    Circle()
                                        .stroke(isCustom ? Color.appPrimary.opacity(0.5) : Color.clear, lineWidth: 2)
                                        .frame(width: 46, height: 46)
                                )
                                
                                Text("自定义")
                                    .scaledFont(12, weight: isCustom ? .bold : .regular)
                                    .foregroundStyle(isCustom ? Color.appPrimary : Color.ink)
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(Color.pageBackground)
        .navigationTitle("主题与外观")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 实时预览卡片
struct LiveThemePreviewCard: View {
    var body: some View {
        AppCard(padding: 16) {
            VStack(spacing: 16) {
                HStack {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(Color.appPrimary)
                            .frame(width: 8, height: 8)
                        Text("界面实时渲染预览")
                            .scaledFont(13, weight: .semibold)
                            .foregroundStyle(Color.ink)
                    }
                    Spacer()
                    Text("实时生效")
                        .scaledFont(11, weight: .bold)
                        .foregroundStyle(Color.appPrimary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.appPrimarySoft)
                        .clipShape(.rect(cornerRadius: 6))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color.appPrimary.opacity(0.3), lineWidth: 0.5)
                        )
                }
                
                // Simulated Mini TCM App Card
                VStack(spacing: 12) {
                    HStack {
                        HStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color.appPrimary)
                                .frame(width: 28, height: 28)
                                .overlay(
                                    Image(systemName: "checkmark")
                                        .scaledFont(14, weight: .bold)
                                        .foregroundStyle(Color.white)
                                )
                            
                            VStack(alignment: .leading, spacing: 2) {
                                Text("补中益气汤加减")
                                    .scaledFont(14, weight: .bold)
                                    .foregroundStyle(Color.ink)
                                Text("处方号 RX-2026-088 · 3剂")
                                    .scaledFont(11)
                                    .foregroundStyle(Color.muted)
                            }
                        }
                        
                        Spacer()
                        
                        Text("调剂完成")
                            .scaledFont(11, weight: .semibold)
                            .foregroundStyle(Color.appPrimary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.appPrimarySoft)
                            .clipShape(.rect(cornerRadius: 12))
                    }
                    
                    // Herb Tags
                    HStack(spacing: 8) {
                        ForEach(["黄芪 15g", "党参 10g", "白术 10g", "甘草 6g"], id: \.self) { herb in
                            Text(herb)
                                .scaledFont(11)
                                .foregroundStyle(Color.ink)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.surface)
                                .clipShape(.rect(cornerRadius: 6))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(Color.cardBorder, lineWidth: 0.5)
                                )
                        }
                        Spacer()
                    }
                    
                    // Action Buttons
                    HStack(spacing: 10) {
                        Button(action: {}) {
                            Text("出库发药")
                                .scaledFont(13, weight: .medium)
                                .foregroundStyle(Color.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 32)
                                .background(Color.appPrimary)
                                .clipShape(.rect(cornerRadius: 8))
                        }
                        
                        Button(action: {}) {
                            Text("打印药签")
                                .scaledFont(13, weight: .medium)
                                .foregroundStyle(Color.appPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 32)
                                .background(Color.clear)
                                .clipShape(.rect(cornerRadius: 8))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(Color.appPrimary, lineWidth: 1)
                                )
                        }
                    }
                }
                .padding(14)
                .background(Color.pageBackground)
                .clipShape(.rect(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.cardBorder, lineWidth: 1)
                )
            }
        }
    }
}
