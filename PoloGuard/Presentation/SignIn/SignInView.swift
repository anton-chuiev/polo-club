import PoloData
import PoloDesign
import SwiftUI

struct SignInView: View {
    @State private var viewModel: SignInViewModel
    @ScaledMetric(relativeTo: .largeTitle) private var heroIconSize = 56
    @FocusState private var focusedField: Field?

    private enum Field {
        case gate, pin
    }

    init(viewModel: SignInViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: PoloSpacing.xl) {
                header
                GlassCard {
                    VStack(spacing: PoloSpacing.l) {
                        fields
                        if case .failed(let error) = viewModel.state {
                            Label(error.localizedDescription, systemImage: "exclamationmark.triangle.fill")
                                .font(PoloFont.caption)
                                .foregroundStyle(PoloColor.deny)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        signInButton
                    }
                }
                #if DEBUG
                Text("Demo: main-gate · 4321, stables-gate · 8765")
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
            Image(systemName: "shield.lefthalf.filled")
                .font(.system(size: heroIconSize))
                .foregroundStyle(PoloColor.primary)
                .accessibilityHidden(true)
            Text("PoloGuard")
                .font(PoloFont.display)
            Text("Sign in at your gate")
                .font(PoloFont.body)
                .foregroundStyle(.secondary)
        }
        .padding(.top, PoloSpacing.xxl)
    }

    private var fields: some View {
        VStack(spacing: PoloSpacing.m) {
            TextField("Gate ID", text: $viewModel.gateId)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textContentType(.username)
                .focused($focusedField, equals: .gate)
                .accessibilityIdentifier("signIn.gateId")
                .submitLabel(.next)
                .onSubmit { focusedField = .pin }
            Divider()
            SecureField("PIN", text: $viewModel.pin)
                .keyboardType(.numberPad)
                .textContentType(.password)
                .focused($focusedField, equals: .pin)
                .accessibilityIdentifier("signIn.pin")
        }
        .font(PoloFont.body)
        .frame(minHeight: PoloTapTarget.regular)
    }

    private var signInButton: some View {
        Button {
            focusedField = nil
            Task { await viewModel.signIn() }
        } label: {
            if viewModel.state == .signingIn {
                ProgressView().tint(PoloColor.onPrimary)
            } else {
                Text("Sign in")
            }
        }
        .buttonStyle(.poloPrimary)
        .disabled(!viewModel.canSubmit)
        .accessibilityIdentifier("signIn.submit")
    }
}

#Preview {
    SignInView(viewModel: SignInViewModel(authenticate: { _, _ throws(APIError) in throw .unauthorized }, onSignedIn: { _ in }))
}
