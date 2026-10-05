import PoloData
import PoloDesign
import SwiftUI

/// Card, rotating code and Wallet button. Re-evaluated every second for the countdown;
/// the view model keeps one QR image per rotation window.
struct ReadyPassView: View {
    let viewModel: PassViewModel
    let memberPass: MemberPass

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let status = viewModel.status(at: context.date) ?? .expired
            VStack(spacing: PoloSpacing.l) {
                PassCardView(memberPass: memberPass, status: status)
                if status == .active {
                    PassCodeView(
                        image: viewModel.qrImage(at: context.date),
                        secondsRemaining: viewModel.secondsRemaining(at: context.date),
                        windowLength: viewModel.windowLength
                    )
                    .fullBrightness()
                }
                wallet
            }
        }
    }

    @ViewBuilder
    private var wallet: some View {
        if viewModel.isInWallet {
            Label("Added to Wallet", systemImage: "checkmark.circle.fill")
                .font(PoloFont.headline)
                .foregroundStyle(PoloColor.primary)
        } else if viewModel.canAddToWallet {
            AddPassToWalletButton { Task { await viewModel.addToWallet() } }
                .frame(height: PoloTapTarget.regular)
                .frame(maxWidth: 320)
        }
    }
}
