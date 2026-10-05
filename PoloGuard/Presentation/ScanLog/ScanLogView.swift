import PoloDesign
import PoloDomain
import SwiftUI

struct ScanLogView: View {
    @State private var viewModel: ScanLogViewModel
    @Environment(\.dismiss) private var dismiss

    init(viewModel: ScanLogViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Scan log")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
                .task { await viewModel.load() }
                .refreshable { await viewModel.load() }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .loading:
            ProgressView()
        case .failed:
            ContentUnavailableView("Scan log unavailable", systemImage: "exclamationmark.triangle", description: Text("The device couldn't read its scan log."))
        case .loaded(let entries) where entries.isEmpty:
            ContentUnavailableView("No scans yet", systemImage: "qrcode.viewfinder", description: Text("Scans appear here as soon as they're made."))
        case .loaded(let entries):
            List(entries) { entry in
                ScanLogRow(content: ScanLogRowContent(entry))
                    .accessibilityIdentifier("scanLog.row")
            }
        }
    }
}

private struct ScanLogRow: View {
    let content: ScanLogRowContent

    var body: some View {
        HStack(spacing: PoloSpacing.m) {
            VStack(alignment: .leading, spacing: PoloSpacing.xs) {
                StatusChip(content.chip, title: content.title)
                Text(content.detail)
                    .font(PoloFont.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Label(content.isSynced ? "Synced" : "Pending", systemImage: content.isSynced ? "checkmark.icloud" : "icloud.and.arrow.up")
                .labelStyle(.iconOnly)
                .foregroundStyle(content.isSynced ? Color.secondary : PoloColor.pending)
                .accessibilityLabel(content.isSynced ? "Uploaded" : "Waiting to upload")
        }
        .accessibilityElement(children: .combine)
    }
}
