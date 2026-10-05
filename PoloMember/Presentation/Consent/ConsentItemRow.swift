import PoloDesign
import PoloDomain
import SwiftUI

/// One purpose of the consent policy with its own explicit toggle.
struct ConsentItemRow: View {
    let item: ConsentPolicy.Item
    @Binding var isGranted: Bool

    var body: some View {
        GlassCard {
            Toggle(isOn: $isGranted) {
                VStack(alignment: .leading, spacing: PoloSpacing.xs) {
                    HStack(spacing: PoloSpacing.s) {
                        Text(item.title)
                            .font(PoloFont.headline)
                        Text(item.isRequired ? "Required" : "Optional")
                            .font(PoloFont.caption.weight(.semibold))
                            .foregroundStyle(item.isRequired ? PoloColor.primary : .secondary)
                    }
                    Text(item.summary)
                        .font(PoloFont.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(PoloColor.primary)
            .accessibilityIdentifier("consent.\(item.purpose.rawValue)")
        }
    }
}
