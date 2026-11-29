import SwiftUI

/// Control Center–style slider: thin capsule track, white fill, white knob, symbols at both ends.
/// Stateless (the drag position maps straight to a value), so it needs no SwiftUI macros.
struct ControlSlider: View {
    let value: Double
    var leadingSymbol = "sun.min"
    var trailingSymbol: String? = "sun.max"
    var dimmed = false
    /// When set, the leading symbol becomes a button (used for mute).
    var onLeadingTap: (() -> Void)?
    let onChange: (Double) -> Void

    private let trackHeight: CGFloat = 6
    private let knobSize: CGFloat = 20

    var body: some View {
        HStack(spacing: 10) {
            leadingIcon
            GeometryReader { geo in
                let usable = max(geo.size.width - knobSize, 1)
                let x = knobSize / 2 + CGFloat(value) * usable
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.12))
                        .frame(height: trackHeight)
                    Capsule()
                        .fill(Color.white.opacity(dimmed ? 0.45 : 1))
                        .frame(width: x, height: trackHeight)
                    Circle()
                        .fill(Color.white)
                        .shadow(color: .black.opacity(0.28), radius: 1.5, y: 0.5)
                        .frame(width: knobSize, height: knobSize)
                        .offset(x: x - knobSize / 2)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { drag in
                        onChange(min(max(Double((drag.location.x - knobSize / 2) / usable), 0), 1))
                    }
                )
            }
            .frame(height: knobSize)
            if let trailingSymbol {
                symbol(trailingSymbol)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityValue("\(Int((value * 100).rounded())) percent")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onChange(min(value + 0.05, 1))
            case .decrement: onChange(max(value - 0.05, 0))
            @unknown default: break
            }
        }
    }

    @ViewBuilder
    private var leadingIcon: some View {
        if let onLeadingTap {
            Button(action: onLeadingTap) { symbol(leadingSymbol) }
                .buttonStyle(.plain)
        } else {
            symbol(leadingSymbol)
        }
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(width: 18)
    }
}
