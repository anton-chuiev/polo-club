import PoloDesign
import PoloDomain
import SwiftUI

/// One event: time and venue, title, the two teams for a match, and "Add to Calendar".
struct EventCardView: View {
    let event: ClubEvent
    let timeZone: TimeZone
    let isAdded: Bool
    let onAdd: () -> Void

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: PoloSpacing.s) {
                VStack(alignment: .leading, spacing: PoloSpacing.xs) {
                    Text("\(timeText) · \(event.venue)")
                        .font(PoloFont.caption)
                        .foregroundStyle(.secondary)
                    Text(event.title)
                        .font(PoloFont.headline)
                    if case .match(let home, let away) = event.kind {
                        teams(home: home, away: away)
                    }
                }
                .accessibilityElement(children: .combine)
                addButton
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var timeText: String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = timeZone
        return "\(event.start.formatted(style)) – \(event.end.formatted(style))"
    }

    private func teams(home: ClubEvent.Team, away: ClubEvent.Team) -> some View {
        HStack(spacing: PoloSpacing.s) {
            team(home)
            Text("vs")
                .font(PoloFont.caption)
                .foregroundStyle(.secondary)
            team(away)
        }
    }

    private func team(_ team: ClubEvent.Team) -> some View {
        HStack(spacing: PoloSpacing.xs) {
            Circle()
                .fill(Color(hex: team.jerseyColor) ?? .secondary)
                .frame(width: 10, height: 10)
                .accessibilityHidden(true)
            Text(team.name)
                .font(PoloFont.body)
        }
    }

    @ViewBuilder
    private var addButton: some View {
        if isAdded {
            Label("Added to Calendar", systemImage: "checkmark.circle.fill")
                .font(PoloFont.caption.weight(.semibold))
                .foregroundStyle(PoloColor.allow)
        } else {
            Button("Add to Calendar", systemImage: "calendar.badge.plus", action: onAdd)
                .font(PoloFont.caption.weight(.semibold))
                .buttonStyle(.bordered)
                .tint(PoloColor.primary)
        }
    }
}
