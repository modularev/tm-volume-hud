import SwiftUI

struct HUDView: View {
    let content: HUDContent
    let theme: HUDTheme

    /// Muted outputs keep showing their level, faded, so it's clear what you'll hear after unmuting.
    private var levelOpacity: Double { content.isMuted ? 0.35 : 1 }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4)
                .fill(theme.background)
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(LinearGradient(colors: [.white.opacity(0.15), .black.opacity(0.4)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                )

            VStack(spacing: 6) {
                HStack(spacing: 4) {
                    Text("VOLUME MONITOR")
                        .font(.custom("ShareTechMono-Regular", size: 10))
                        .foregroundColor(theme.foreground)
                    Spacer()
                    if content.isDimmed { StatusBadge(text: "DIM", color: theme.warning) }
                    if content.isMuted { StatusBadge(text: "MUTE", color: theme.critical) }
                }
                // Fixed height, so a badge appearing doesn't resize the window.
                .frame(height: 14)
                .padding(.horizontal, 14)
                .padding(.top, 10)

                VStack(spacing: 0) {
                    Text(content.label)
                        .font(.custom("Michroma", size: 12))
                        .tracking(2.0)
                        .foregroundColor(theme.foreground.opacity(0.5))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.horizontal, 10)
                        .padding(.top, 6)
                    
                    Text(content.dbValue)
                        .font(.custom("Michroma", size: 48))
                        .foregroundColor(theme.foreground.opacity(levelOpacity))
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                    
                    SegmentedMeterView(rawValue: content.rawValue, theme: theme)
                        .opacity(levelOpacity)
                        .padding(.top, 6)
                        .padding(.bottom, 12)
                        .padding(.horizontal, 10)
                }
                .frame(maxWidth: .infinity)
                .background(Color.black.opacity(0.25))
                .cornerRadius(2)
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
            }
        }
    }
}

/// Outlined tag in the header, e.g. "DIM" or "MUTE".
struct StatusBadge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.custom("ShareTechMono-Regular", size: 10))
            .foregroundColor(color)
            .padding(.horizontal, 5)
            .frame(height: 14)
            .overlay(RoundedRectangle(cornerRadius: 2).stroke(color, lineWidth: 1))
    }
}

struct SegmentedMeterView: View {
    let rawValue: Double
    let theme: HUDTheme
    let totalSegments = 71
    let segmentWidth: CGFloat = 3.0
    let spacing: CGFloat = 1.0
    
    var totalWidth: CGFloat {
        CGFloat(totalSegments) * (segmentWidth + spacing) - spacing
    }
    
    var activeSegments: Int {
        if rawValue <= -64.5 { return 0 }
        
        let clamped = max(-64.5, min(6, rawValue))
        return Int(floor(clamped + 65.5))
    }
    
    func positionFor(index: Int) -> CGFloat {
        let segmentOffset = CGFloat(index) * (segmentWidth + spacing)
        return segmentOffset + (segmentWidth / 2)
    }
    
    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: spacing) {
                ForEach(0..<totalSegments, id: \.self) { i in
                    Rectangle()
                        .fill(getSegmentColor(index: i))
                        .frame(width: segmentWidth, height: 10)
                }
            }
            
            ZStack(alignment: .trailing) {
                LabelView(text: "∞", x: positionFor(index: 0), isBold: false)
                LabelView(text: "50", x: positionFor(index: 14), isBold: false)
                LabelView(text: "40", x: positionFor(index: 24), isBold: false)
                LabelView(text: "30", x: positionFor(index: 34), isBold: false)
                LabelView(text: "20", x: positionFor(index: 44), isBold: false)
                LabelView(text: "10", x: positionFor(index: 54), isBold: false)
                LabelView(text: "0", x: positionFor(index: 64), isBold: true)
            }
            .foregroundColor(theme.foreground.opacity(0.4))
            .frame(width: totalWidth, height: 10, alignment: .trailing)
        }
    }
    
    private func getSegmentColor(index: Int) -> Color {
        let isActive = index < activeSegments
        let activeOpacity: Double = 1.0
        let inactiveOpacity: Double = 0.12
        
        let baseColor: Color
        
        if index >= 65 {
            baseColor = theme.critical
        } else if index >= 45 {
            baseColor = theme.warning
        } else {
            baseColor = theme.foreground
        }
        
        return baseColor.opacity(isActive ? activeOpacity : inactiveOpacity)
    }
    
    struct LabelView: View {
        let text: String
        let x: CGFloat
        let isBold: Bool
        
        var body: some View {
            Text(text)
                .font(.custom("ShareTechMono-Regular", size: isBold ? 12 : 10))
                .fixedSize()
                .position(x: x, y: 5)
        }
    }
}

#Preview("Dimmed") {
    HUDView(content: HUDContent(dbValue: "-30.0 dB", rawValue: -30, label: "MAIN OUT", isDimmed: true),
            theme: .proOrange)
        .frame(width: 340, height: 140)
}

#Preview("Muted") {
    HUDView(content: HUDContent(dbValue: "-10.0 dB", rawValue: -10, label: "MAIN OUT", isMuted: true),
            theme: .classicBlue)
        .frame(width: 340, height: 140)
}
