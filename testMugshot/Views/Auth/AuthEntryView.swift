//
//  AuthEntryView.swift
//  testMugshot
//

import AuthenticationServices
import SwiftUI

struct AuthEntryView: View {
    @ObservedObject var dataManager: DataManager
    var contextTitle: String? = nil
    var contextMessage: String? = nil
    var showsCloseButton = false
    var startsCreatingAccount = false
    @EnvironmentObject private var authModel: AppAuthModel
    @Environment(\.dismiss) private var dismiss
    
    @Environment(\.dynamicTypeSize) private var typeSize
    @FocusState private var passwordFocused: Bool
    @State private var isCreatingAccount = false
    @State private var email = ""
    @State private var password = ""
    @State private var appleNonce: String?
    @State private var providerMessage: String?
    
    private var isBusy: Bool {
        if case .working = authModel.status {
            return true
        }
        return authModel.isPerformingAccountRecovery
    }
    
    private var message: String? {
        if let providerMessage {
            return providerMessage
        }
        if let error = authModel.accountRecoveryError {
            return error
        }
        if let message = authModel.accountRecoveryMessage {
            return message
        }
        switch authModel.status {
        case .signedOut(let message):
            return message
        case .failed(let message):
            return message
        case .sessionUnavailable(let message):
            return message
        default:
            return nil
        }
    }
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    if !typeSize.isAccessibilitySize {
                        MugsyAnimatedView(
                            configuration: MugsyPlacement.authentication.configuration,
                            action: .entering,
                            tapBehavior: MugsyPlacement.authentication.tapBehavior
                        )
                        .frame(width: 76, height: 76)
                        .accessibilityHidden(true)
                    }
                    Text("Mugshot")
                        .mugshotDisplay(size: 42)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(Color.espressoBrown)
                    Spacer(minLength: 0)
                    if showsCloseButton {
                        Button { dismiss() } label: {
                            Image(systemName: "xmark")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Color.espressoBrown)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Keep exploring")
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    let heading = isCreatingAccount ? "Start your sip journal." : "Welcome back"
                    Text(showsCloseButton ? (contextTitle ?? heading) : heading)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color.espressoBrown)
                        .accessibilityAddTraits(.isHeader)
                    if showsCloseButton, let contextMessage {
                        Text(contextMessage)
                            .font(typeSize == .large ? .system(size: 16, weight: .medium) : .callout.weight(.medium))
                            .foregroundStyle(Color.roastBrown)
                    }
                }

                VStack(spacing: 12) {
                    MugshotGoogleSignInButton(
                        title: "Continue with Google",
                        isDisabled: isBusy
                    ) {
                        providerMessage = nil
                        authModel.clearAccountRecoveryFeedback()
                        MugshotAnalytics.shared.capture(
                            .authenticationStarted(
                                flow: isCreatingAccount ? .signUp : .signIn,
                                method: .google
                            )
                        )
                        Task {
                            await authModel.signInWithGoogle(dataManager: dataManager)
                        }
                    }

                    SignInWithAppleButton(.continue) { request in
                        do {
                            let nonce = try AppleSignInNonce.random()
                            appleNonce = nonce
                            providerMessage = nil
                            request.requestedScopes = [.email, .fullName]
                            request.nonce = AppleSignInNonce.sha256(nonce)
                            MugshotAnalytics.shared.capture(
                                .authenticationStarted(
                                    flow: isCreatingAccount ? .signUp : .signIn,
                                    method: .apple
                                )
                            )
                        } catch {
                            appleNonce = nil
                            providerMessage = "Mugshot couldn’t prepare Apple sign-in. Please try again."
                        }
                    } onCompletion: { result in
                        handleAppleAuthorization(result)
                    }
                    .signInWithAppleButtonStyle(.black)
                    .frame(height: 50)
                    .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.control, style: .continuous))
                    .disabled(isBusy)

                    HStack(spacing: 10) {
                        Rectangle().fill(Color.mugshotLine).frame(height: 1)
                        Text("or use email")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Color.roastBrown)
                            .layoutPriority(1)
                        Rectangle().fill(Color.mugshotLine).frame(height: 1)
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Email")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.espressoBrown)

                        TextField("you@example.com", text: $email)
                            .mugshotInput()
                            .keyboardType(.emailAddress)
                            .textContentType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityLabel("Email")
                            .submitLabel(.next)
                            .onSubmit { passwordFocused = true }
                            .authFieldStyle()
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Password")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.espressoBrown)

                        SecureField("Password", text: $password)
                            .mugshotInput()
                            .textContentType(isCreatingAccount ? .newPassword : .password)
                            .focused($passwordFocused)
                            .authFieldStyle()

                        if isCreatingAccount {
                            Text("Use at least eight characters.")
                                .font(.footnote)
                                .foregroundStyle(Color.roastBrown)
                        }
                    }

                    if let message {
                        Label(message, systemImage: feedbackSymbol)
                            .font(.subheadline)
                            .foregroundStyle(Color.roastBrown)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button(action: submit) {
                        HStack {
                            if isBusy {
                                ProgressView()
                                    .tint(.foamWhite)
                            }

                            Text(isCreatingAccount ? "Create account" : "Sign in")
                                .font(.body.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!canSubmit || isBusy)

                    if !isCreatingAccount {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 16) { recoveryActions }
                                .fixedSize(horizontal: true, vertical: false)
                            VStack(spacing: 0) { recoveryActions }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(canSendEmailAction ? Color.mugshotSageText : Color.roastBrown)
                        .frame(maxWidth: .infinity)
                        .disabled(!canSendEmailAction || isBusy)
                    }

                    Button {
                        authModel.clearError()
                        providerMessage = nil
                        isCreatingAccount.toggle()
                    } label: {
                        Text(isCreatingAccount ? "Already have an account? Sign in" : "Need an account? Create one")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.mugshotSageText)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .disabled(isBusy)
                }
            }
            .padding([.horizontal, .top], DesignSystem.Space.lg)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            // Keep scrolling artwork out of the status bar during text entry.
            Color.creamWhite
                .frame(height: 1)
                .background(Color.creamWhite, ignoresSafeAreaEdges: .top)
                .accessibilityHidden(true)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaPadding(.bottom, DesignSystem.Space.lg)
        .mugshotKeyboardControls()
        .background(Color.creamWhite.ignoresSafeArea())
        .onAppear {
            if startsCreatingAccount {
                isCreatingAccount = true
            }
        }
        .onChange(of: authModel.authenticatedUser?.id) { _, userId in
            if userId != nil, showsCloseButton {
                dismiss()
            }
        }
    }
    
    private var canSubmit: Bool {
        let acceptsPassword = isCreatingAccount
            ? MugshotPasswordPolicy.acceptsNewPassword(password)
            : MugshotPasswordPolicy.acceptsExistingPassword(password)
        return email.contains("@") && acceptsPassword
    }

    private var canSendEmailAction: Bool {
        email.contains("@") && email.contains(".")
    }
    
    @ViewBuilder
    private var recoveryActions: some View {
        Button {
            Task { await authModel.requestPasswordReset(email: email) }
        } label: {
            Text("Forgot password?")
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        Button {
            Task { await authModel.resendSignupConfirmation(email: email) }
        } label: {
            Text("Resend confirmation")
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
    }

    private var feedbackSymbol: String {
        if providerMessage != nil || authModel.accountRecoveryError != nil {
            return "exclamationmark.circle"
        }
        if authModel.accountRecoveryMessage != nil { return "envelope" }
        if case .signedOut = authModel.status { return "info.circle" }
        return "exclamationmark.circle"
    }

    private func submit() {
        providerMessage = nil
        authModel.clearAccountRecoveryFeedback()
        MugshotAnalytics.shared.capture(
            .authenticationStarted(
                flow: isCreatingAccount ? .signUp : .signIn,
                method: .email
            )
        )
        Task {
            if isCreatingAccount {
                await authModel.signUp(email: email, password: password, dataManager: dataManager)
                if case .signedOut(let message?) = authModel.status,
                   message.contains("Check your email") {
                    isCreatingAccount = false
                }
            } else {
                await authModel.signIn(email: email, password: password, dataManager: dataManager)
            }
        }
    }

    private func handleAppleAuthorization(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .failure(let error):
            appleNonce = nil
            if (error as? ASAuthorizationError)?.code != .canceled {
                providerMessage = "Apple sign-in couldn’t be completed. Please try again."
            }
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let idToken = String(data: tokenData, encoding: .utf8),
                  let nonce = appleNonce else {
                appleNonce = nil
                providerMessage = "Apple returned an invalid sign-in credential. Please try again."
                return
            }

            appleNonce = nil
            let preferredDisplayName = credential.fullName.flatMap { components in
                let value = PersonNameComponentsFormatter()
                    .string(from: components)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return value.isEmpty ? nil : value
            }

            Task {
                await authModel.signInWithApple(
                    idToken: idToken,
                    nonce: nonce,
                    preferredDisplayName: preferredDisplayName,
                    dataManager: dataManager
                )
            }
        }
    }
}

struct MugshotGoogleSignInButton: View {
    let title: String
    var isDisabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.espressoBrown)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: DesignSystem.Radius.control))
                .overlay {
                    RoundedRectangle(cornerRadius: DesignSystem.Radius.control)
                        .stroke(Color.mugshotSage)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.6 : 1)
        .accessibilityLabel(title)
    }
}

struct PasswordRecoveryView: View {
    @EnvironmentObject private var authModel: AppAuthModel
    @ObservedObject var dataManager: DataManager
    @State private var password = ""
    @State private var confirmation = ""
    @FocusState private var confirmationFocused: Bool

    private var validationMessage: String? {
        if !confirmation.isEmpty, password != confirmation {
            return "Passwords do not match."
        }
        return authModel.accountRecoveryError
    }

    private var canSubmit: Bool {
        MugshotPasswordPolicy.acceptsNewPassword(password)
            && password == confirmation
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    MugsyAnimatedView(
                        configuration: MugsyPlacement.recovery.configuration,
                        action: .recovering,
                        isPaused: true
                    )
                    .frame(width: 74, height: 74)
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)

                    MugshotSectionTitle(
                        title: "Choose a new password",
                        subtitle: "Use at least eight characters. This change applies to your Mugshot email sign-in."
                    )

                    VStack(alignment: .leading, spacing: 8) {
                        Text("New password")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.espressoBrown)
                        SecureField("New password", text: $password)
                            .mugshotInput()
                            .textContentType(.newPassword)
                            .submitLabel(.next)
                            .onSubmit { confirmationFocused = true }
                            .authFieldStyle()
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Confirm password")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.espressoBrown)
                        SecureField("Confirm password", text: $confirmation)
                            .mugshotInput()
                            .textContentType(.newPassword)
                            .focused($confirmationFocused)
                            .authFieldStyle()
                    }

                    if let validationMessage {
                        Text(validationMessage)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.espressoBrown)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("passwordRecoveryError")
                    }

                    Button {
                        Task {
                            _ = await authModel.updateRecoveredPassword(
                                password,
                                dataManager: dataManager
                            )
                        }
                    } label: {
                        HStack {
                            if authModel.isPerformingAccountRecovery {
                                ProgressView().tint(.foamWhite)
                            }
                            Text("Update password")
                                .font(.body.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!canSubmit || authModel.isPerformingAccountRecovery)

                    Button(role: .destructive) {
                        Task { await authModel.signOut(dataManager: dataManager) }
                    } label: {
                        Text("Cancel and sign out")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.espressoBrown)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .disabled(authModel.isPerformingAccountRecovery)
                }
                .padding([.horizontal, .top], DesignSystem.Space.lg)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaPadding(.bottom, DesignSystem.Space.lg)
            .mugshotKeyboardControls()
            .background(Color.creamWhite.ignoresSafeArea())
            .navigationTitle("Password recovery")
            .navigationBarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled(authModel.requiresNewPassword)
    }
}

struct SupabaseConfigurationRequiredView: View {
    let message: String
    
    var body: some View {
        ZStack {
            Color.creamWhite.ignoresSafeArea()
            
            ScrollView {
                VStack(spacing: 18) {
                    MugsyAnimatedView(
                        configuration: MugsyPlacement.recovery.configuration,
                        action: .recovering,
                        isPaused: true
                    )
                    .frame(width: 112, height: 112)
                    .accessibilityHidden(true)

                    Text("Mugshot")
                        .mugshotDisplay(size: 40)
                        .foregroundColor(.espressoBrown)

                    Text("Sign-in is unavailable")
                        .font(.title2.weight(.semibold))
                        .foregroundColor(.espressoBrown)

                    Text(releaseMessage)
                        .font(.body)
                        .foregroundStyle(Color.roastBrown)
                        .multilineTextAlignment(.center)

                    Text("Try again in a moment, or contact support@mugshot.app.")
                        .font(.subheadline)
                        .foregroundStyle(Color.roastBrown)
                        .textSelection(.enabled)
                        .multilineTextAlignment(.center)
                }
                .padding(28)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var releaseMessage: String {
        #if DEBUG
        return message
        #else
        return "Mugshot is temporarily unavailable."
        #endif
    }
}

struct AuthLoadingView: View {
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.mugshotReduceMotionOverride) private var motionOverride
    @State private var showsMugsy = false

    var body: some View {
        ZStack {
            Color.creamWhite.ignoresSafeArea()
            
            VStack(spacing: 16) {
                MugsyAnimatedView(
                    configuration: MugsyModelConfiguration(expression: .delighted),
                    action: .resting,
                    isPaused: true
                )
                .frame(width: 92, height: 92)
                .opacity(showsMugsy ? 1 : 0)
                .accessibilityHidden(true)

                ProgressView()
                    .tint(.mugshotSage)
                
                Text("Opening your journal")
                    .font(.body.weight(.medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
                    .foregroundStyle(Color.roastBrown)
            }
        }
        .task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            withAnimation((motionOverride ?? systemReduceMotion) ? nil : MugshotMotion.reveal) {
                showsMugsy = true
            }
        }
    }
}

private extension View {
    func authFieldStyle() -> some View {
        mugshotFormField()
    }
}
