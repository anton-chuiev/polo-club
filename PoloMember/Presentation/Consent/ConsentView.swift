import PoloData
import PoloDesign
import PoloDomain
import SwiftUI

struct ConsentView: View {
    @State private var viewModel: ConsentViewModel
    private let onSignOut: () async -> Void

    init(viewModel: ConsentViewModel, onSignOut: @escaping () async -> Void) {
        _viewModel = State(initialValue: viewModel)
        self.onSignOut = onSignOut
    }

    var body: some View {
        Group {
            switch viewModel.phase {
            case .loading:
                ProgressView("Loading the privacy notice…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .loaded(let policy):
                policyContent(policy)
            case .failed(let error):
                failure(error)
            }
        }
        .background(PoloColor.surface)
        .task { await viewModel.loadPolicy() }
    }

    private func policyContent(_ policy: ConsentPolicy) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PoloSpacing.l) {
                VStack(alignment: .leading, spacing: PoloSpacing.s) {
                    Text("Your privacy")
                        .font(PoloFont.display)
                    Text("Under POPIA the club needs your permission for each use of your personal data. Choose what you agree to — you can change this later in settings.")
                        .font(PoloFont.body)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, PoloSpacing.xl)
                ForEach(policy.items, id: \.purpose) { item in
                    ConsentItemRow(item: item, isGranted: Binding(
                        get: { viewModel.granted.contains(item.purpose) },
                        set: { viewModel.setGranted(item.purpose, $0) }
                    ))
                }
                if let error = viewModel.saveError {
                    Label(error.localizedDescription, systemImage: "exclamationmark.triangle.fill")
                        .font(PoloFont.caption)
                        .foregroundStyle(PoloColor.deny)
                }
                actions
                Text("Notice version \(policy.version)")
                    .font(PoloFont.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
            .padding(PoloSpacing.xl)
        }
    }

    private var actions: some View {
        VStack(spacing: PoloSpacing.m) {
            Button {
                Task { await viewModel.agree() }
            } label: {
                if viewModel.isSaving {
                    ProgressView().tint(PoloColor.onPrimary)
                } else {
                    Text("Agree and continue")
                }
            }
            .buttonStyle(.poloPrimary)
            .disabled(!viewModel.canAccept)
            .accessibilityIdentifier("consent.agree")
            // Without the required consent the club can't issue a pass, so the only other way out is signing out.
            Button("Not now — sign out") { Task { await onSignOut() } }
                .buttonStyle(.poloSecondary)
                .disabled(viewModel.isSaving)
        }
    }

    private func failure(_ error: ConsentError) -> some View {
        VStack(spacing: PoloSpacing.l) {
            Label(error.localizedDescription, systemImage: "exclamationmark.triangle.fill")
                .font(PoloFont.body)
                .multilineTextAlignment(.center)
            Button("Try again") { Task { await viewModel.loadPolicy() } }
                .buttonStyle(.poloPrimary)
            Button("Sign out") { Task { await onSignOut() } }
                .buttonStyle(.poloSecondary)
        }
        .padding(PoloSpacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#Preview {
    ConsentView(
        viewModel: ConsentViewModel(
            load: { () throws(APIError) in
                (ConsentPolicy(version: 1, items: [
                    .init(purpose: .accessControl, title: "Club access", summary: "Issues your pass and logs gate scans.", isRequired: true),
                    .init(purpose: .clubUpdates, title: "Club updates", summary: "Match and club news.", isRequired: false),
                ]), nil)
            },
            accept: { _, _ throws(APIError) in throw .offline },
            onAccepted: { _ in },
            onUnauthorized: {}
        ),
        onSignOut: {}
    )
}
