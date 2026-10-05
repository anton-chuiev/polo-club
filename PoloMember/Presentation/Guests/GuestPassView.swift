import PoloData
import PoloDesign
import PoloDomain
import SwiftUI

/// A guest's pass: the rotating QR on the visit day, when it becomes valid before it, and cancelling while upcoming.
struct GuestPassView: View {
    let viewModel: GuestsViewModel
    let guestId: UUID

    @Environment(\.dismiss) private var dismiss
    @State private var isConfirmingCancel = false

    var body: some View {
        ScrollView {
            if let guest = viewModel.guest(id: guestId) {
                content(for: guest)
                    .padding(PoloSpacing.l)
                    .frame(maxWidth: .infinity)
            } else {
                ContentUnavailableView("Guest not found", systemImage: "person.crop.circle.badge.questionmark")
            }
        }
        .background(PoloColor.surface)
        .navigationTitle("Guest pass")
        .navigationBarTitleDisplayMode(.inline)
        .alert(
            "Couldn't cancel",
            isPresented: Binding { viewModel.cancelError != nil } set: { if !$0 { viewModel.cancelError = nil } }
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.cancelError ?? "")
        }
    }

    private func content(for guest: GuestPass) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let status = guest.sponsorship.status(at: context.date)
            VStack(spacing: PoloSpacing.l) {
                GuestCard(guest: guest, status: status)
                switch status {
                case .today:
                    PassCodeView(
                        image: viewModel.qrImage(for: guest, at: context.date),
                        secondsRemaining: viewModel.secondsRemaining(at: context.date),
                        windowLength: viewModel.windowLength
                    )
                    .fullBrightness()
                case .upcoming:
                    note("The code appears on the visit day.", systemImage: "calendar.badge.clock")
                case .past:
                    note("This visit is over.", systemImage: "checkmark.circle")
                }
                if viewModel.canCancel(guest) {
                    cancelButton(for: guest)
                }
            }
        }
    }

    private func note(_ text: String, systemImage: String) -> some View {
        Label(text, systemImage: systemImage)
            .font(PoloFont.body)
            .foregroundStyle(.secondary)
            .padding(.vertical, PoloSpacing.xl)
    }

    private func cancelButton(for guest: GuestPass) -> some View {
        Button("Cancel guest pass", role: .destructive) { isConfirmingCancel = true }
            .buttonStyle(.poloSecondary)
            .disabled(viewModel.cancellingId != nil)
            .confirmationDialog("Cancel this guest pass?", isPresented: $isConfirmingCancel, titleVisibility: .visible) {
                Button("Cancel guest pass", role: .destructive) {
                    Task {
                        if await viewModel.cancel(guest) {
                            dismiss()
                        }
                    }
                }
                Button("Keep", role: .cancel) {}
            } message: {
                Text("The pass stops working at the gate and the guest pass is returned to your allowance.")
            }
    }
}

/// The guest's name and visit day, marked as a guest pass in brass.
private struct GuestCard: View {
    let guest: GuestPass
    let status: Sponsorship.Status

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: PoloSpacing.m) {
                Label("GUEST", systemImage: "person.badge.plus")
                    .font(PoloFont.caption.weight(.bold))
                    .foregroundStyle(PoloColor.onAccent)
                    .padding(.horizontal, PoloSpacing.m)
                    .padding(.vertical, PoloSpacing.xs)
                    .background(PoloColor.accent, in: Capsule())
                Text(guest.sponsorship.guestName)
                    .font(PoloFont.title)
                HStack {
                    Text("Visit on \(guest.sponsorship.visitDate.formatted(.clubDay))")
                        .font(PoloFont.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: PoloSpacing.s)
                    GuestStatusChip(status: status)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}
