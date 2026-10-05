import PoloDesign
import SwiftUI

/// Name and visit day — all the club needs. No ID or plate: nothing at the gate uses them.
struct SponsorGuestSheet: View {
    @Bindable var viewModel: GuestsViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Full name", text: $viewModel.guestName)
                        .textContentType(.name)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                } header: {
                    Text("Guest")
                } footer: {
                    Text("Only shown to you in this app — never on the pass or at the gate.")
                }
                Section {
                    if let days = viewModel.bookableDays {
                        DatePicker("Visit date", selection: $viewModel.visitDate, in: days, displayedComponents: .date)
                            // Days as the club counts them, wherever the phone is.
                            .environment(\.timeZone, viewModel.calendar.timeZone)
                            .environment(\.calendar, viewModel.calendar)
                    }
                } footer: {
                    if let hint = viewModel.formHint {
                        Label(hint, systemImage: "exclamationmark.circle")
                            .foregroundStyle(PoloColor.deny)
                    } else {
                        Text("The pass is valid on this day only. Show it from your phone when you arrive together.")
                    }
                }
                if let error = viewModel.formError {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(PoloColor.deny)
                    }
                }
            }
            .navigationTitle("Sponsor a guest")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(viewModel.isSubmitting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if viewModel.isSubmitting {
                        ProgressView()
                    } else {
                        Button("Create pass") { Task { await viewModel.submit() } }
                            .disabled(!viewModel.canSubmit)
                    }
                }
            }
            .interactiveDismissDisabled(viewModel.isSubmitting)
        }
    }
}
