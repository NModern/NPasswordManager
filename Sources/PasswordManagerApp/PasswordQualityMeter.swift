import SwiftUI
import KdbxKit

/// Five-segment strength bar with the estimated entropy, shown under the password field.
struct PasswordQualityMeter: View {
    let password: String

    private var result: PasswordQuality.Result { PasswordQuality.evaluate(password) }

    private var color: Color {
        switch result.level {
        case .empty: return .secondary
        case .veryWeak: return .red
        case .weak: return .orange
        case .fair: return .yellow
        case .good: return .green
        case .strong: return .mint
        }
    }

    var body: some View {
        if result.level != .empty {
            HStack(spacing: 8) {
                HStack(spacing: 3) {
                    ForEach(1...5, id: \.self) { segment in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(segment <= result.level.rawValue ? color : Color.secondary.opacity(0.25))
                            .frame(height: 4)
                    }
                }
                .frame(width: 110)
                Text("\(result.level.label) · \(Int(result.bits)) bits")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Password strength: \(result.level.label), about \(Int(result.bits)) bits")
        }
    }
}
