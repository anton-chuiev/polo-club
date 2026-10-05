import PoloDesign
import PoloDomain
import SwiftUI

struct ScheduleView: View {
    @State private var viewModel: ScheduleViewModel
    private let actions: MemberMenuActions

    init(viewModel: ScheduleViewModel, actions: MemberMenuActions) {
        _viewModel = State(initialValue: viewModel)
        self.actions = actions
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: PoloSpacing.l) {
                    Picker("View", selection: $viewModel.mode) {
                        Text("List").tag(ScheduleViewModel.Mode.list)
                        Text("Calendar").tag(ScheduleViewModel.Mode.calendar)
                    }
                    .pickerStyle(.segmented)
                    if viewModel.isOffline {
                        StatusChip(.offline, title: "Offline · showing the last saved schedule")
                    }
                    content
                }
                .padding(PoloSpacing.l)
                .frame(maxWidth: .infinity)
            }
            .refreshable { await viewModel.refresh() }
            .background(PoloColor.surface)
            .navigationTitle("Schedule")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    MoreMenu(onPrivacy: actions.openPrivacy, onSignOut: actions.signOut, demoItems: demoItems)
                }
            }
            .sheet(item: $viewModel.eventToAdd) { event in
                AddToCalendarSheet(event: event, store: viewModel.eventStore) { saved in
                    viewModel.didFinishAdding(event, saved: saved)
                }
                .ignoresSafeArea()
            }
        }
        // Runs on every appearance, so changes to the schedule show up when the member opens the tab.
        .task { await viewModel.refresh() }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.phase {
        case .loading:
            ProgressView("Loading the schedule…")
                .padding(.top, PoloSpacing.xxl)
        case .ready:
            switch viewModel.mode {
            case .list: ScheduleListView(viewModel: viewModel)
            case .calendar: ScheduleCalendarView(viewModel: viewModel)
            }
        case .failed(let error):
            VStack(spacing: PoloSpacing.l) {
                ContentUnavailableView(
                    "Schedule unavailable", systemImage: "exclamationmark.triangle",
                    description: Text(error.errorDescription ?? "")
                )
                Button("Try again") { Task { await viewModel.refresh() } }
                    .buttonStyle(.poloPrimary)
                    .disabled(viewModel.isRefreshing)
            }
        }
    }

    private var demoItems: [MoreMenu.DemoItem] {
        guard let publishNewPolicy = actions.publishNewPolicy else { return [] }
        return [.init(title: "Publish new privacy notice", systemImage: "doc.badge.plus", action: publishNewPolicy)]
    }
}
