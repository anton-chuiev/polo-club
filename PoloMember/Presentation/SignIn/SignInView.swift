import PoloData
import PoloDesign
import SwiftUI

struct SignInView: View {
    @State private var viewModel: SignInViewModel
    @ScaledMetric(relativeTo: .largeTitle) private var heroIconSize = 56

    init(viewModel: SignInViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: PoloSpacing.xl) {
                header
                GlassCard {
                    VStack(spacing: PoloSpacing.l) {
                        switch viewModel.step {
                        case .phone: PhoneStepView(viewModel: viewModel)
                        case .code(let phone): CodeStepView(viewModel: viewModel, phone: phone)
                        }
                        if case .failed(let error) = viewModel.state {
                            Label(error.localizedDescription, systemImage: "exclamationmark.triangle.fill")
                                .font(PoloFont.caption)
                                .foregroundStyle(PoloColor.deny)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .animation(.easeOut(duration: 0.2), value: viewModel.step)
                #if DEBUG
                Text("Demo: 082 000 0001 or 082 000 0002 · code 123456")
                    .font(PoloFont.caption)
                    .foregroundStyle(.secondary)
                #endif
            }
            .padding(PoloSpacing.xl)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(PoloColor.surface)
    }

    private var header: some View {
        VStack(spacing: PoloSpacing.s) {
            Image(systemName: "figure.equestrian.sports")
                .font(.system(size: heroIconSize))
                .foregroundStyle(PoloColor.primary)
                .accessibilityHidden(true)
            Text("PoloClub")
                .font(PoloFont.display)
            Text("Sign in with your mobile number")
                .font(PoloFont.body)
                .foregroundStyle(.secondary)
        }
        .padding(.top, PoloSpacing.xxl)
    }
}

/// The primary button's label: a spinner while a request is running.
struct SendingLabel: View {
    let title: String
    let isSending: Bool

    var body: some View {
        if isSending {
            ProgressView().tint(PoloColor.onPrimary)
        } else {
            Text(title)
        }
    }
}

#Preview {
    SignInView(viewModel: SignInViewModel(
        requestCode: { _ throws(APIError) in },
        verifyCode: { _, _ throws(APIError) in throw .unauthorized },
        onSignedIn: { _ in }
    ))
}
