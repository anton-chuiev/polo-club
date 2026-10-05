import PoloData
import PoloDesign
import PoloDomain
import SwiftUI

struct PassView: View {
    @State private var viewModel: PassViewModel
    private let actions: MemberMenuActions

    init(viewModel: PassViewModel, actions: MemberMenuActions) {
        _viewModel = State(initialValue: viewModel)
        self.actions = actions
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: PoloSpacing.l) {
                    if viewModel.isOffline {
                        StatusChip(.offline, title: "Offline · your pass still works at the gate")
                    }
                    content
                }
                .padding(PoloSpacing.l)
                .frame(maxWidth: .infinity)
            }
            .refreshable { await viewModel.refresh() }
            .background(PoloColor.surface)
            .navigationTitle("Pass")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    MoreMenu(onPrivacy: actions.openPrivacy, onSignOut: actions.signOut, demoItems: demoItems)
                }
            }
        }
        // Runs on every appearance, so a revoked or renewed pass shows up when the member opens the tab.
        .task { await viewModel.refresh() }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.phase {
        case .loading:
            ProgressView("Setting up your pass…")
                .padding(.top, PoloSpacing.xxl)
        case .ready(let memberPass):
            ReadyPassView(viewModel: viewModel, memberPass: memberPass)
        case .noActivePass:
            unavailable(
                "No active pass",
                systemImage: "person.crop.rectangle.badge.xmark",
                description: "The club has no active pass for you. Contact the club office if you think this is a mistake."
            )
        case .failed(let error):
            unavailable("Pass unavailable", systemImage: "exclamationmark.triangle", description: error.errorDescription ?? "")
        }
    }

    private func unavailable(_ title: String, systemImage: String, description: String) -> some View {
        VStack(spacing: PoloSpacing.l) {
            ContentUnavailableView(title, systemImage: systemImage, description: Text(description))
            Button("Try again") { Task { await viewModel.refresh() } }
                .buttonStyle(.poloPrimary)
                .disabled(viewModel.isRefreshing)
        }
    }

    private var demoItems: [MoreMenu.DemoItem] {
        var items: [MoreMenu.DemoItem] = []
        if let publishNewPolicy = actions.publishNewPolicy {
            items.append(.init(title: "Publish new privacy notice", systemImage: "doc.badge.plus", action: publishNewPolicy))
        }
        if let revokePass = actions.revokePass, case .ready(let memberPass) = viewModel.phase {
            items.append(.init(title: "Revoke my pass", systemImage: "xmark.seal") { [viewModel] in
                await revokePass(memberPass.pass.id)
                await viewModel.refresh()
            })
        }
        return items
    }
}
