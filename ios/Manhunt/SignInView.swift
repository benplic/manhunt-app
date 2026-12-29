import SwiftUI

struct SignInView: View {
    @Environment(AppStore.self) private var store
    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case displayName
        case serverURL
        case age
        case homeKey
    }

    var body: some View {
        @Bindable var store = store
        return ZStack(alignment: .bottom) {
            TopoField()
                .contentShape(Rectangle())
                .onTapGesture { focusedField = nil }

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Spacer(minLength: 40)
                    Text("TagSprint")
                        .font(HuntFont.wordmark(68))
                        .foregroundStyle(HuntColor.paper)
                    Text("with friends")
                        .font(.caption.weight(.bold))
                        .tracking(2)
                        .foregroundStyle(HuntColor.signal)
                    VStack(alignment: .leading, spacing: 8) {
                        rule("Hiders run. Seekers hunt.")
                    }
                    .padding(.top, 8)
                    .padding(.bottom, 8)

                    if let invite = store.pendingInviteCode {
                        Text("Sign in to join game \(invite).")
                            .font(.headline)
                            .foregroundStyle(HuntColor.paper)
                            .accessibilityIdentifier("sign-in-pending-invite")
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Display name")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(HuntColor.muted)
                        TextField("Your name", text: $store.displayName)
                            .textInputAutocapitalization(.words)
                            .focused($focusedField, equals: .displayName)
                            .padding(12)
                            .background(HuntColor.ink, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundStyle(HuntColor.paper)
                            .accessibilityIdentifier("display-name")

                        Text("Age")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(HuntColor.muted)
                        TextField("Your age", text: $store.ageYears)
                            .keyboardType(.numberPad)
                            .focused($focusedField, equals: .age)
                            .padding(12)
                            .background(HuntColor.ink, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundStyle(HuntColor.paper)
                            .accessibilityIdentifier("sign-in-age")

                        #if DEBUG
                        Text("Server URL")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(HuntColor.muted)
                        TextField("http://localhost:8000", text: $store.serverURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .focused($focusedField, equals: .serverURL)
                            .padding(12)
                            .background(HuntColor.ink, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundStyle(HuntColor.paper)
                            .accessibilityIdentifier("server-url")

                        Text("Home key")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(HuntColor.muted)
                        SecureField("From the home server .env", text: $store.devAuthSecret)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focusedField, equals: .homeKey)
                            .padding(12)
                            .background(HuntColor.ink, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundStyle(HuntColor.paper)
                            .accessibilityIdentifier("dev-auth-secret")

                        Button(action: store.signIn) {
                            Text("Play (dev)")
                                .font(.body.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 54)
                                .foregroundStyle(.black)
                                .background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.huntPress(.medium))
                        .accessibilityIdentifier("sign-in")
                        #else
                        SignInWithAppleButtonView(
                            onIdentityToken: { token, nonce in
                                store.signInWithApple(identityToken: token, nonce: nonce)
                            },
                            onFailure: { error in
                                store.note = error.localizedDescription
                            }
                        )
                        #endif

                        Toggle(isOn: rememberSignInBinding) {
                            Text("Stay signed in")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(HuntColor.paper)
                        }
                        .tint(HuntColor.signal)
                        .accessibilityIdentifier("remember-sign-in")
                        Text("Skip this screen next time until you tap Sign out.")
                            .font(.footnote)
                            .foregroundStyle(HuntColor.muted)
                    }

                    if let url = AppStore.privacyPolicyURL() {
                        Link("Privacy policy", destination: url)
                            .font(.footnote)
                            .foregroundStyle(HuntColor.signal)
                            .accessibilityIdentifier("privacy-policy-link")
                    }
                    if let url = AppStore.termsURL() {
                        Link("Terms of use", destination: url)
                            .font(.footnote)
                            .foregroundStyle(HuntColor.signal)
                            .accessibilityIdentifier("terms-link")
                    }

                    if let note = store.note {
                        Text(note)
                            .font(.footnote)
                            .foregroundStyle(HuntColor.warning)
                    }

                    Text("Precise location stays on during a game. TagSprint does not ask for Always.")
                        .font(.footnote)
                        .foregroundStyle(HuntColor.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    BuildNumberLabel(identifier: "sign-in-build-number")
                }
                .padding(24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private var rememberSignInBinding: Binding<Bool> {
        Binding(
            get: { store.rememberSignIn },
            set: { store.setRememberSignIn($0) }
        )
    }

    private func rule(_ text: String) -> some View {
        Text(text)
            .font(.title3)
            .foregroundStyle(HuntColor.paper.opacity(0.92))
    }
}