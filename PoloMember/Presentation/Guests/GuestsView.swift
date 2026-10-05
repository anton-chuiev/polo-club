import PoloData
import PoloDesign
import SwiftUI

struct GuestsView: View {
    @State private var viewModel: GuestsViewModel
    private let actions: MemberMenuActions

    init(viewModel: GuestsViewModel, actions: MemberMenuActions) {
        _viewModel = State(initialValue: viewModel)
        self.actions = actions
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: PoloSpacing.l) {
                    if viewModel.isOffline {
                        StatusChip(.offline, title: "Offline · your guests' passes still work at the gate")
                    }
                    content
                }
                .padding(PoloSpacing.l)
                .frame(maxWidth: .infinity)
            }
            .refreshable { await viewModel.refresh() }
            .background(PoloColor.surface)
            .navigationTitle("Guests")
            .navigationDestination(for: UUID.self) { id in
                GuestPassView(viewModel: viewModel, guestId: id)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    MoreMenu(onPrivacy: actions.openPrivacy, onSignOut: actions.signOut, demoItems: demoItems)
                }
            }
            .sheet(isPresented: $viewModel.isSponsorFormShown) {
                SponsorGuestSheet(viewModel: viewModel)
            }
        }
        // Runs on every appearance, so a guest sponsored or cancelled elsewhere shows up when the member opens the tab.
        .task { await viewModel.refresh() }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.phase {
        case .loading:
            ProgressView("Loading your guests…")
                .padding(.top, PoloSpacing.xxl)
        case .ready:
            ready
        case .failed(let error):
            VStack(spacing: PoloSpacing.l) {
                ContentUnavailableView(
                    "Guests unavailable", systemImage: "exclamationmark.triangle",
                    description: Text(error.errorDescription ?? "")
                )
                Button("Try again") { Task { await viewModel.refresh() } }
                    .buttonStyle(.poloPrimary)
                    .disabled(viewModel.isRefreshing)
            }
        }
    }

    private var ready: some View {
        VStack(spacing: PoloSpacing.l) {
            if let allowance = viewModel.allowance, let title = viewModel.allowanceTitle {
                AllowanceHeader(used: allowance.used, limit: allowance.limit, title: title)
            }
            Button("Sponsor a guest", systemImage: "person.badge.plus") { viewModel.startSponsoring() }
                .buttonStyle(.poloPrimary)
            if viewModel.guests.isEmpty {
                ContentUnavailableView(
                    "No guests yet", systemImage: "person.2",
                    description: Text("A guest gets a pass for the day of their visit. Show it from this phone at the gate.")
                )
            } else {
                ForEach(viewModel.guests) { guest in
                    NavigationLink(value: guest.id) {
                        GuestRow(guest: guest, status: viewModel.status(of: guest))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var demoItems: [MoreMenu.DemoItem] {
        guard let publishNewPolicy = actions.publishNewPolicy else { return [] }
        return [.init(title: "Publish new privacy notice", systemImage: "doc.badge.plus", action: publishNewPolicy)]
    }
}

/// "2 of 4 guest passes used in October" with a brass ring.
private struct AllowanceHeader: View {
    let used: Int
    let limit: Int
    let title: String

    var body: some View {
        GlassCard {
            HStack(spacing: PoloSpacing.l) {
                ZStack {
                    Circle().stroke(PoloColor.accent.opacity(0.25), lineWidth: 6)
                    Circle()
                        .trim(from: 0, to: limit > 0 ? CGFloat(used) / CGFloat(limit) : 0)
                        .stroke(PoloColor.accent, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(limit - used)")
                        .font(PoloFont.headline)
                        .monospacedDigit()
                }
                .frame(width: 48, height: 48)
                // The title already says how many are used; the ring would be read as a stray number.
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: PoloSpacing.xxs) {
                    Text(title)
                        .font(PoloFont.headline)
                    Text("Each guest pass is valid on the visit day only.")
                        .font(PoloFont.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
