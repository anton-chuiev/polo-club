import PoloDesign
import SwiftUI

struct PhoneStepView: View {
    @Bindable var viewModel: SignInViewModel
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: PoloSpacing.l) {
            VStack(alignment: .leading, spacing: PoloSpacing.xs) {
                HStack(spacing: PoloSpacing.s) {
                    Text("+27")
                        .foregroundStyle(.secondary)
                    TextField("82 000 0001", text: $viewModel.phoneInput)
                        .keyboardType(.phonePad)
                        .textContentType(.telephoneNumber)
                        .focused($isFocused)
                        .accessibilityLabel("Mobile number")
                        .accessibilityIdentifier("signIn.phone")
                }
                .font(PoloFont.body)
                .frame(minHeight: PoloTapTarget.regular)
                if viewModel.isPhoneInvalid {
                    Text("Enter a South African mobile number.")
                        .font(PoloFont.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Button {
                isFocused = false
                Task { await viewModel.sendCode() }
            } label: {
                SendingLabel(title: "Send code", isSending: viewModel.state == .sending)
            }
            .buttonStyle(.poloPrimary)
            .disabled(!viewModel.canRequestCode)
            .accessibilityIdentifier("signIn.sendCode")
        }
    }
}

struct CodeStepView: View {
    @Bindable var viewModel: SignInViewModel
    let phone: String
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: PoloSpacing.l) {
            Text("Enter the code sent to \(phone)")
                .font(PoloFont.body)
                .frame(maxWidth: .infinity, alignment: .leading)
            TextField("6-digit code", text: $viewModel.code)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .font(PoloFont.title.monospacedDigit())
                .multilineTextAlignment(.center)
                .frame(minHeight: PoloTapTarget.regular)
                .focused($isFocused)
                .onAppear { isFocused = true }
                .accessibilityIdentifier("signIn.code")
            Button {
                isFocused = false
                Task { await viewModel.verify() }
            } label: {
                SendingLabel(title: "Sign in", isSending: viewModel.state == .sending)
            }
            .buttonStyle(.poloPrimary)
            .disabled(!viewModel.canVerify)
            .accessibilityIdentifier("signIn.verify")
            HStack {
                Button("Change number") { viewModel.changeNumber() }
                Spacer()
                Button("Send a new code") { Task { await viewModel.resendCode() } }
            }
            .font(PoloFont.caption.weight(.semibold))
            .tint(PoloColor.primary)
            .disabled(viewModel.state == .sending)
        }
    }
}
