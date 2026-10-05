import PoloDesign
import SwiftUI

/// Export, withdrawal of club access and account deletion — each destructive step behind a confirmation
/// that says what happens.
struct DataRightsSections: View {
    let viewModel: PrivacyViewModel

    @State private var isConfirmingWithdrawal = false
    @State private var isConfirmingDeletion = false

    var body: some View {
        Group {
            sections
        }
        .disabled(viewModel.operation != nil)
    }

    @ViewBuilder
    private var sections: some View {
        Section {
            if let file = viewModel.exportFile {
                ShareLink(item: file) {
                    Label("Share \(file.lastPathComponent)", systemImage: "square.and.arrow.up")
                }
            } else {
                Button {
                    Task { await viewModel.exportData() }
                } label: {
                    HStack {
                        Label("Download my data", systemImage: "arrow.down.doc")
                        if viewModel.operation == .exporting {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
            }
        } header: {
            Text("Your data")
        } footer: {
            Text("A JSON copy of what the club holds about you: profile, consent history, passes, guests and gate scans.")
        }

        Section {
            Button("Withdraw club access", role: .destructive) { isConfirmingWithdrawal = true }
                .confirmationDialog("Withdraw club access?", isPresented: $isConfirmingWithdrawal, titleVisibility: .visible) {
                    Button("Withdraw", role: .destructive) { Task { await viewModel.withdrawAccess() } }
                } message: {
                    Text("Your pass and upcoming guest passes are revoked at every gate. You can agree again later to get a new pass.")
                }
        } footer: {
            Text("The club stops using your data for access control. Your pass and upcoming guest passes stop working.")
        }

        Section {
            Button("Delete account", role: .destructive) { isConfirmingDeletion = true }
                .confirmationDialog("Delete your account?", isPresented: $isConfirmingDeletion, titleVisibility: .visible) {
                    Button("Delete account", role: .destructive) { Task { await viewModel.deleteAccount() } }
                } message: {
                    Text("This can't be undone. Your pass and guest passes stop working and you're signed out.")
                }
        } footer: {
            Text("Erases your personal data at the club. Gate records keep only a pass number.")
        }
    }
}
