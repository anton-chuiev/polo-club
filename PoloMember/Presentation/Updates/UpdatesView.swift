import PoloDesign
import PoloDomain
import SwiftUI

struct UpdatesView: View {
    let viewModel: UpdatesViewModel
    @Bindable var router: HomeRouter
    let actions: MemberMenuActions

    var body: some View {
        @Bindable var viewModel = viewModel
        NavigationStack(path: $router.updatesPath) {
            ScrollView {
                VStack(spacing: PoloSpacing.m) {
                    if viewModel.isOffline {
                        StatusChip(.offline, title: "Offline · showing the last saved updates")
                    }
                    content
                }
                .padding(PoloSpacing.l)
                .frame(maxWidth: .infinity)
            }
            .refreshable { await viewModel.refresh() }
            .background(PoloColor.surface)
            .navigationTitle("Updates")
            .navigationDestination(for: UUID.self) { id in
                AnnouncementDestination(viewModel: viewModel, id: id)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    MoreMenu(onPrivacy: actions.openPrivacy, onSignOut: actions.signOut)
                }
            }
            .sheet(item: $viewModel.eventToAdd) { event in
                AddToCalendarSheet(event: event, store: viewModel.eventStore) { saved in
                    viewModel.didFinishAdding(event, saved: saved)
                }
                .ignoresSafeArea()
            }
        }
        // Runs on every appearance, so new announcements show up when the member opens the tab.
        .task { await viewModel.refresh() }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.phase {
        case .loading:
            ProgressView("Loading club updates…")
                .padding(.top, PoloSpacing.xxl)
        case .ready:
            if viewModel.announcements.isEmpty {
                ContentUnavailableView(
                    "No updates yet", systemImage: "megaphone",
                    description: Text("Club news and notices will appear here.")
                )
            } else {
                LazyVStack(spacing: PoloSpacing.m) {
                    ForEach(viewModel.announcements) { announcement in
                        NavigationLink(value: announcement.id) {
                            AnnouncementCardView(
                                announcement: announcement,
                                isUnread: viewModel.isUnread(announcement),
                                now: viewModel.currentDate
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        case .failed(let error):
            VStack(spacing: PoloSpacing.l) {
                ContentUnavailableView(
                    "Updates unavailable", systemImage: "exclamationmark.triangle",
                    description: Text(error.errorDescription ?? "")
                )
                Button("Try again") { Task { await viewModel.refresh() } }
                    .buttonStyle(.poloPrimary)
                    .disabled(viewModel.isRefreshing)
            }
        }
    }
}
