import PoloDesign
import PoloDomain
import SwiftUI

/// How each category reads in the feed: tag text, symbol and colour. Urgent uses the amber status colour.
extension Announcement.Category {
    var title: String {
        switch self {
        case .match: "Match"
        case .facilities: "Facilities"
        case .members: "Members"
        case .urgent: "Urgent"
        }
    }

    var systemImage: String {
        switch self {
        case .match: "figure.equestrian.sports"
        case .facilities: "wrench.and.screwdriver"
        case .members: "person.2"
        case .urgent: "exclamationmark.triangle.fill"
        }
    }

    var color: Color {
        switch self {
        case .match: PoloColor.primary
        case .facilities: .secondary
        case .members: PoloColor.accent
        case .urgent: PoloColor.pending
        }
    }
}

/// The small category label on a card and on the detail screen.
struct CategoryTag: View {
    let category: Announcement.Category

    var body: some View {
        Label(category.title, systemImage: category.systemImage)
            .font(PoloFont.caption.weight(.semibold))
            .foregroundStyle(category.color)
    }
}
