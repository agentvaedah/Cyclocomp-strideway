import SwiftUI
import UIKit

enum BrandFont {
    static let body = Font.custom("Outfit-Regular", size: 15, relativeTo: .body)
    static let title = Font.custom("StridewaySans-BoldItalic", size: 32, relativeTo: .largeTitle)
    static let heading = Font.custom("BarlowCondensed-Bold", size: 22, relativeTo: .title2)
    static let figure = Font.custom("BarlowCondensed-Bold", size: 30, relativeTo: .title)
    static let label = Font.custom("IBMPlexMono-Medium", size: 11, relativeTo: .caption)
}

enum AppTheme: String, CaseIterable {
    case system = "Sistem"
    case light = "Terang"
    case dark = "Gelap"

    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

extension Color {
    private static func palette(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let value = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(value >> 16) / 255,
                           green: CGFloat((value >> 8) & 255) / 255,
                           blue: CGFloat(value & 255) / 255, alpha: 1)
        })
    }

    static let signal = palette(light: 0xD44100, dark: 0xFF4F00)
    static let ink = palette(light: 0xF4F5F7, dark: 0x0A0A0B)
    static let panel = palette(light: 0xFFFFFF, dark: 0x15161A)
    static let surfaceHigh = palette(light: 0xECEEF2, dark: 0x202228)
    static let outline = palette(light: 0xDFE2E8, dark: 0x2C2F38)
    static let brandText = palette(light: 0x0A0A0B, dark: 0xF6F6F8)
    static let muted = palette(light: 0x5D606B, dark: 0x9E9FA8)
}

struct StridewayTabBar: View {
    @Binding var selection: AppTab
    let recording: Bool

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color.outline.opacity(0.6)).frame(height: 1)
            HStack(spacing: 0) {
                item(.home, "Home", symbol: "Home")
                item(.routes, "Peta", symbol: "Map")
                item(.record, recording ? "Merekam" : "Rekam", symbol: nil)
                item(.training, "Latihan", symbol: "Training")
                item(.profile, "You", symbol: "You")
            }.padding(.horizontal, 6)
        }
        .background(Color.panel)
    }

    private func item(_ tab: AppTab, _ title: String, symbol: String?) -> some View {
        let selected = selection == tab
        return Button { selection = tab } label: {
            VStack(spacing: 3) {
                if let symbol {
                    Image("Nav" + symbol + (selected ? "Filled" : "Outlined"))
                        .resizable().scaledToFit().frame(width: 22, height: 22)
                        .foregroundStyle(selected ? Color.signal : .muted)
                        .padding(.horizontal, 14).padding(.vertical, 5)
                        .background(selected ? Color.signal.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 14))
                } else {
                    ZStack {
                        Circle().fill(Color.signal.opacity(selected || recording ? 0.22 : 0.12)).frame(width: 50, height: 50)
                        Circle().fill(Color.signal).frame(width: 42, height: 42)
                            .overlay { if selected { Circle().strokeBorder(Color.brandText, lineWidth: 1.5) } }
                        if recording {
                            RoundedRectangle(cornerRadius: 3).fill(.white).frame(width: 13, height: 13)
                        } else {
                            Circle().strokeBorder(.white, lineWidth: 2.5).frame(width: 16, height: 16)
                            Circle().fill(.white).frame(width: 7, height: 7)
                        }
                    }
                }
                Text(title).font(.custom("IBMPlexMono-Medium", size: 10, relativeTo: .caption2))
                    .foregroundStyle(tab == .record && (selected || recording) ? Color.signal : selected ? .brandText : .muted)
            }.frame(maxWidth: .infinity, minHeight: 72).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

extension View {
    func strideCard() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color.panel, in: RoundedRectangle(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Color.outline.opacity(0.7), lineWidth: 1) }
    }
}

struct BrandMetric: View {
    let label: String
    let value: String
    var unit = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label.uppercased()).font(BrandFont.label).foregroundStyle(Color.muted)
            (Text(value).font(BrandFont.figure) + Text(unit.isEmpty ? "" : " " + unit).font(BrandFont.label))
                .foregroundStyle(Color.brandText)
        }.frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
    }
}
