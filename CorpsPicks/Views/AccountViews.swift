import AuthenticationServices
import CryptoKit
import SwiftUI

struct SignInCard: View {
    @Environment(PlayerStore.self) private var player
    @State private var nonce = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DrillField()
                .frame(height: 210)
                .overlay(alignment: .bottomLeading) {
                    Image("figures").resizable().scaledToFit().frame(height: 178).accessibilityHidden(true)
                }
                .clipped()
            VStack(alignment: .leading, spacing: 10) {
                Text("Beat your old section").font(.poster(.largeTitle))
                Text("Sign in to start a private league, share the code, and see who really knows drum corps. Picks you've already made come with you.")
                SignInWithAppleButton(.continue) { request in
                    nonce = UUID().uuidString + UUID().uuidString
                    request.requestedScopes = [.fullName]
                    request.nonce = SHA256.hash(data: Data(nonce.utf8)).map { String(format: "%02x", $0) }.joined()
                } onCompletion: { result in
                    finish(result)
                }
                .signInWithAppleButtonStyle(.black)
                .frame(height: 50)
                .padding(.top, 6)
                Text("Leagues are for players 13 and up. Keep names friendly: anyone in your league can report one.")
                    .font(.footnote)
                HelpLinks()
            }
            .foregroundStyle(Color.night)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.chalk)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private func finish(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let data = credential.identityToken, let token = String(data: data, encoding: .utf8) else {
                player.errorMessage = "Apple didn't finish signing you in. Try again."
                return
            }
            Task { await player.signIn(appleToken: token, nonce: nonce, givenName: credential.fullName?.givenName) }
        case .failure(let error):
            // Closing Apple's sheet isn't a problem worth mentioning.
            if (error as? ASAuthorizationError)?.code == .canceled { return }
            player.errorMessage = "Couldn't sign in with Apple. Check that you're signed in to iCloud, then try again."
        }
    }
}

struct NameCard: View {
    let suggestion: String
    @Environment(PlayerStore.self) private var player
    @State private var name = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("What should your leagues call you?").font(.poster(.title))
            NameField(name: $name)
            BigButton(title: "Continue") { await player.setName(name) }
                .disabled(!NameField.isValid(name))
                .opacity(NameField.isValid(name) ? 1 : 0.5)
        }
        .onAppear { if name.isEmpty { name = suggestion } }
    }
}

struct NameField: View {
    @Binding var name: String

    static func isValid(_ name: String) -> Bool {
        (2...24).contains(name.trimmingCharacters(in: .whitespacesAndNewlines).count)
    }

    var body: some View {
        TextField("Your name", text: $name, prompt: Text("Your name").foregroundStyle(Color.haze))
            .font(.poster(.title))
            .textContentType(.nickname)
            .autocorrectionDisabled()
            .padding(14)
            .background(Color.panel, in: RoundedRectangle(cornerRadius: 12))
    }
}

struct AccountView: View {
    @Environment(PlayerStore.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var isConfirmingDelete = false
    @State private var isDeleting = false
    @State private var blocked: [BlockedPlayer] = []
    @Environment(\.authorizationController) private var authorizationController

    private var currentName: String {
        if case .ready(let name) = player.account { return name }
        return ""
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Other players in your leagues see this name.").foregroundStyle(Color.haze)
                    NameField(name: $name)
                    if name != currentName && NameField.isValid(name) {
                        BigButton(title: "Save Name") { if await player.setName(name) { dismiss() } }
                    }
                    if let message = player.errorMessage { Notice(message: message) }

                    if !blocked.isEmpty {
                        SectionTitle("Blocked players").padding(.top, 10)
                        ForEach(blocked) { person in
                            HStack {
                                Text(person.displayName).font(.poster(.title3))
                                Spacer()
                                Button("Unblock") {
                                    Task { if await player.unblock(person) { blocked.removeAll { $0 == person } } }
                                }
                                .foregroundStyle(Color.leaf)
                                .frame(minHeight: 44)
                            }
                            .padding(.horizontal, 14)
                            .background(Color.panel, in: RoundedRectangle(cornerRadius: 12))
                        }
                    }

                    BigButton(title: "Sign Out", flag: .white) {
                        await player.signOut()
                        dismiss()
                    }
                    .padding(.top, 20)
                    Button(isDeleting ? "Deleting…" : "Delete Account", role: .destructive) { isConfirmingDelete = true }
                        .foregroundStyle(Color.flare)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .disabled(isDeleting)
                    HelpLinks()
                        .foregroundStyle(Color.haze)
                        .frame(maxWidth: .infinity)
                }
                .padding(16)
            }
            .nightBackground()
            .navigationTitle("Your Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .alert("Delete your account?", isPresented: $isConfirmingDelete) {
                Button("Delete Account", role: .destructive) {
                    Task { await deleteAccount() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your picks, points and league memberships are erased. This can't be undone. Leagues you own pass to another player. Apple will ask you to confirm it's you.")
            }
            .onAppear { name = currentName }
            .task { blocked = (try? await player.service.blockedPlayers()) ?? [] }
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(isDeleting)
    }

    /// Asks Apple for a one-time code, which lets the server disconnect Sign in with Apple as well.
    private func deleteAccount() async {
        isDeleting = true
        defer { isDeleting = false }
        var code: String?
        do {
            let result = try await authorizationController.performRequest(ASAuthorizationAppleIDProvider().createRequest())
            if case .appleID(let credential) = result {
                code = credential.authorizationCode.flatMap { String(data: $0, encoding: .utf8) }
            }
        } catch let error as ASAuthorizationError where error.code == .canceled {
            return
        } catch {
            // Apple being unavailable shouldn't stop anyone from deleting their account.
        }
        await player.deleteAccount(appleCode: code)
        if player.account == .signedOut { dismiss() }
    }
}
