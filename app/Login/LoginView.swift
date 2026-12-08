// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import NEBaseUIKitSwiftUI
import SwiftUI

/// Login screen matching IMUIKitExample NELoginViewController.
/// Open-source POC login with the same adaptive welcome layout.
struct LoginView: View {
    @EnvironmentObject var environment: AppEnvironment
    private let usesFoldableWelcomeLayout = NEBaseUIKitSwiftUI.NEAdaptiveDeviceGate.isFoldableDevice

    var body: some View {
        NavigationStack {
            NEAdaptiveGeometryReader { snapshot in
                welcome(snapshot)
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private enum Metrics {
        static let brandingTop: CGFloat = 145
        // Matches the Swift demo's login child navigation guide in all three
        // measured Duo postures. This is a welcome design metric, not a system safe area.
        static let foldableWelcomeTopInset: CGFloat = 24
        static let titleTop: CGFloat = -12
        static let buttonTop: CGFloat = 20
        static let buttonHorizontalInset: CGFloat = 40
        static let buttonHeight: CGFloat = 44
        static let buttonCornerRadius: CGFloat = 8
        static let footerHorizontalInset: CGFloat = 20
        static let footerSpacing: CGFloat = 8
        static let footerHeight: CGFloat = 44
        static let footerBottom: CGFloat = 70
        static let loginRailWidth: CGFloat = 72
    }

    private func welcome(_ snapshot: NEAdaptiveGeometrySnapshot) -> some View {
        let columnWidth = min(snapshot.size.width, 400)
        let footerWidth = max(0, columnWidth - Metrics.footerHorizontalInset * 2)
        let welcomeTopInset = usesFoldableWelcomeLayout
            ? Metrics.foldableWelcomeTopInset : snapshot.safeAreaInsets.top
        return ZStack(alignment: .top) {
            VStack(spacing: 0) {
                Image("launchIcon")
                    .fixedSize()

                Text(localizable("appName"))
                    .font(.system(size: 24))
                    .foregroundColor(NEUIKitSwiftUIStyle.ColorToken.darkText)
                    .padding(.top, Metrics.titleTop)
                    .accessibilityIdentifier("id.appYunxin")

                Button(action: loginWithConfiguredAccount) {
                    HStack {
                        if environment.isAuthenticating {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        }
                        Text(localizable("register_login"))
                            .font(.system(size: 15))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: Metrics.buttonHeight)
                    .background(NEUIKitSwiftUIStyle.ColorToken.normalTheme)
                    .foregroundColor(.white)
                    .cornerRadius(Metrics.buttonCornerRadius)
                }
                .buttonStyle(.plain)
                .disabled(environment.isAuthenticating)
                .padding(.horizontal, Metrics.buttonHorizontalInset)
                .padding(.top, Metrics.buttonTop)
                .accessibilityIdentifier("id.loginButton")

                if let error = environment.loginErrorMessage {
                    Text(error)
                        .font(.system(size: 12))
                        .foregroundColor(NEUIKitSwiftUIStyle.ColorToken.redText)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                        .padding(.top, 12)
                }
            }
            .frame(width: columnWidth)
            .padding(.top, welcomeTopInset + Metrics.brandingTop)

            footer(width: footerWidth)
                .frame(width: footerWidth, height: Metrics.footerHeight)
                .position(x: snapshot.size.width / 2,
                          y: snapshot.size.height - Metrics.footerBottom - Metrics.footerHeight / 2)
        }
        .frame(width: snapshot.size.width, height: snapshot.size.height, alignment: .top)
        .background(Color.white)
    }

    private func footer(width: CGFloat) -> some View {
        let itemWidth = max(0, (width - Metrics.footerSpacing * 2) / 3)
        return HStack(spacing: Metrics.footerSpacing) {
            NavigationLink(destination: NodeSelectionView()) {
                Text(localizable("node_select"))
                    .frame(width: itemWidth, height: Metrics.footerHeight)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("id.serverConfig")

            NavigationLink(destination: PrivateCloudConfigView()) {
                Text(localizable("privatized_configuration"))
                    .frame(width: itemWidth, height: Metrics.footerHeight)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("id.pocSetting")

            NavigationLink(destination: PocLoginView()) {
                Text(localizable("login_by_account"))
                    .frame(width: itemWidth, height: Metrics.footerHeight)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("id.pocLogin")
        }
        .font(.system(size: 12))
        .foregroundColor(NEUIKitSwiftUIStyle.ColorToken.lightText)
        .lineLimit(1)
        .buttonStyle(.plain)
    }

    private func loginWithConfiguredAccount() {
        let account = AppKey.accountId.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = AppKey.token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !account.isEmpty else {
            environment.loginErrorMessage = localizable("poc_account_required")
            return
        }
        guard !token.isEmpty else {
            environment.loginErrorMessage = localizable("poc_token_required")
            return
        }
        environment.loginWithPOC(account: account, token: token)
    }
}

#if DEBUG
struct LoginView_Previews: PreviewProvider {
    static var previews: some View {
        LoginView()
            .environmentObject(PreviewMocks.mockEnvironment())
    }
}
#endif
