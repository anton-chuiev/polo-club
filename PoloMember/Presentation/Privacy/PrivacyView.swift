import PoloDesign
import PoloDomain
import SwiftUI

/// Presented as a sheet from the More menu.
struct PrivacyView: View {
    @State private var viewModel: PrivacyViewModel
    @Environment(\.dismiss) private var dismiss

    init(viewModel: PrivacyViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Privacy")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
                .alert(
                    "Nothing was changed",
                    isPresented: $viewModel.isShowingActionError,
                    presenting: viewModel.actionError
                ) { _ in
                    Button("OK", role: .cancel) {}
                } message: { error in
                    Text(error.localizedDescription)
                }
        }
        // A pull-down dismiss mid-request would leave the member unsure whether it went through.
        .interactiveDismissDisabled(viewModel.operation != nil)
        .task { await viewModel.loadConsent() }
        .onDisappear { viewModel.discardExport() }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.phase {
        case .loading:
            ProgressView("Loading your privacy settings…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded(let policy, let record):
            PrivacyList(viewModel: viewModel, policy: policy, record: record)
        case .failed(let error):
            ContentUnavailableView {
                Label("Can't load your settings", systemImage: "exclamationmark.triangle")
            } description: {
                Text(error.localizedDescription)
            } actions: {
                Button("Try again") { Task { await viewModel.loadConsent() } }
            }
        }
    }
}

/// The loaded screen: the recorded consent, optional purposes, and the member's data rights.
private struct PrivacyList: View {
    let viewModel: PrivacyViewModel
    let policy: ConsentPolicy
    let record: ConsentRecord

    var body: some View {
        List {
            Section {
                LabeledContent("Privacy notice", value: "Version \(policy.version)")
                LabeledContent("Recorded", value: record.recordedAt.formatted(date: .abbreviated, time: .shortened))
            } header: {
                Text("Your consent")
            } footer: {
                Text("Club access is required for your pass. Everything else is optional and can be changed at any time.")
            }
            Section("Optional") {
                ForEach(viewModel.optionalItems, id: \.purpose) { item in
                    OptionalPurposeToggle(viewModel: viewModel, item: item)
                }
            }
            DataRightsSections(viewModel: viewModel)
        }
    }
}

private struct OptionalPurposeToggle: View {
    let viewModel: PrivacyViewModel
    let item: ConsentPolicy.Item

    var body: some View {
        Toggle(isOn: Binding(
            get: { viewModel.isGranted(item.purpose) },
            set: { isOn in Task { await viewModel.setGranted(item.purpose, isOn) } }
        )) {
            VStack(alignment: .leading, spacing: PoloSpacing.xs) {
                HStack(spacing: PoloSpacing.s) {
                    Text(item.title)
                    if viewModel.operation == .savingConsent(item.purpose) {
                        ProgressView()
                    }
                }
                Text(item.summary)
                    .font(PoloFont.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .disabled(viewModel.operation != nil)
    }
}
