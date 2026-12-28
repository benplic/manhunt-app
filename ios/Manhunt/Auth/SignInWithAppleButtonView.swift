import AuthenticationServices
import SwiftUI

/// Native Sign in with Apple control for the Release sign-in screen.
struct SignInWithAppleButtonView: View {
    var onIdentityToken: (String, String) -> Void
    var onFailure: ((Error) -> Void)?

    @State private var currentRawNonce: String?

    var body: some View {
        SignInWithAppleButton(.signIn) { request in
            // Full name is optional on later sign-ins. Email is not requested.
            let pair = AppleSignIn.makeNonce()
            currentRawNonce = pair.raw
            request.nonce = pair.hashedForRequest
            request.requestedScopes = [.fullName]
        } onCompletion: { result in
            switch result {
            case let .success(authorization):
                guard let rawNonce = currentRawNonce else {
                    currentRawNonce = nil
                    onFailure?(AppleSignInError.missingNonce)
                    return
                }
                currentRawNonce = nil
                guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                      let token = AppleSignIn.identityToken(from: credential) else {
                    onFailure?(AppleSignInError.missingIdentityToken)
                    return
                }
                onIdentityToken(token, rawNonce)
            case let .failure(error):
                currentRawNonce = nil
                onFailure?(error)
            }
        }
        .signInWithAppleButtonStyle(.white)
        .frame(maxWidth: .infinity, minHeight: 54, maxHeight: 54)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityIdentifier("sign-in-with-apple")
    }
}