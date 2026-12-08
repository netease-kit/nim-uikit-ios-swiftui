// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import NEBaseUIKitSwiftUI
import SwiftUI

/// POC direct login view matching IMUIKitExample PocLoginViewController.
/// Bypasses YXLogin and logs into IM SDK directly with account/token.
struct PocLoginView: View {
    @EnvironmentObject var environment: AppEnvironment
    @Environment(\.displayScale) private var displayScale
    private let usesFoldablePOCLayout = NEBaseUIKitSwiftUI.NEAdaptiveDeviceGate.isFoldableDevice
    @State private var account: String = ""
    @State private var token: String = ""
    @State private var showsClearConfirmation = false
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedField: LoginField?

    private enum LoginField: Hashable {
        case account
        case token
    }

    private var actionFont: Font {
        .system(size: usesFoldablePOCLayout ? 18 : 17)
    }

    private enum Metrics {
        static let horizontalInset: CGFloat = 20
        static let rowHeight: CGFloat = 40
        static let rowSpacing: CGFloat = 20
        static let inputHorizontalInset: CGFloat = 8
        static let foldableInputHorizontalInset: CGFloat = 7
        static let foldableInputBorder = Color(hex: 0xCCCCCC)
        static let inputCornerRadius: CGFloat = 5
        static let clearIconSize: CGFloat = 14
        // Swift POC gold measured in all three Duo postures. These are page
        // design metrics, not system safe-area or status-bar measurements.
        static let foldableHeaderHeight: CGFloat = 46
        static let backCenterBottomInset: CGFloat = 12.5
        static let backHeight: CGFloat = 32
        static let backWidth: CGFloat = 34
        static let englishBackWidth: CGFloat = 60
    }

    var body: some View {
        VStack(spacing: 0) {
            navigationBar

            ScrollView {
                VStack(spacing: Metrics.rowSpacing) {
                    inputRow(text: $account) {
                        TextField(localizable("poc_account_placeholder"), text: $account)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                            .focused($focusedField, equals: .account)
                            .submitLabel(.next)
                            .onSubmit {
                                focusedField = .token
                            }
                    }

                    inputRow(text: $token) {
                        SecureField(localizable("poc_password_placeholder"), text: $token)
                            .focused($focusedField, equals: .token)
                            .submitLabel(.done)
                            .onSubmit(login)
                    }

                    Button(action: login) {
                        HStack {
                            Spacer()
                            if environment.isAuthenticating {
                                ProgressView()
                                    .tint(.white)
                            }
                            Text(localizable("poc_login_action"))
                                .font(actionFont)
                            Spacer()
                        }
                        .frame(height: Metrics.rowHeight)
                        .background(NEUIKitSwiftUIStyle.ColorToken.normalTheme)
                        .foregroundColor(.white)
                    }
                    .buttonStyle(.plain)
                    .disabled(environment.isAuthenticating ||
                        (!usesFoldablePOCLayout && (account.isEmpty || token.isEmpty)))

                    Button {
                        showsClearConfirmation = true
                    } label: {
                        Text(localizable("poc_clear_config_action"))
                            .font(actionFont)
                            .frame(maxWidth: .infinity)
                            .frame(height: Metrics.rowHeight)
                            .background(NEUIKitSwiftUIStyle.ColorToken.normalTheme)
                            .foregroundColor(.white)
                    }
                    .buttonStyle(.plain)

                    if let error = environment.loginErrorMessage {
                        Text(error)
                            .foregroundColor(NEUIKitSwiftUIStyle.ColorToken.redText)
                            .font(.system(size: 12))
                    }
                }
                .font(.system(size: 17))
                .padding(.horizontal, Metrics.horizontalInset)
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.white.ignoresSafeArea())
        .ignoresSafeArea(.container, edges: usesFoldablePOCLayout ? .horizontal : [])
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .alert(NEBaseUIKitSwiftUIBundle.localized("tip", fallback: "Tips"), isPresented: $showsClearConfirmation) {
            Button(localizable("cancel"), role: .cancel) {}
            Button(NEBaseUIKitSwiftUIBundle.localized("sure", fallback: "Sure"), action: clearConfig)
        } message: {
            Text(localizable("poc_clear_config_confirmation"))
        }
        .onDisappear {
            focusedField = nil
        }
    }

    @ViewBuilder
    private var navigationBar: some View {
        if usesFoldablePOCLayout {
            HStack(spacing: 0) {
                Button { dismiss() } label: {
                    Image("back_arrow", bundle: NEBaseUIKitSwiftUIBundle.bundle)
                        .renderingMode(.original)
                        .fixedSize()
                        .frame(width: NEUIKitSwiftUILocalization.currentLanguageIdentifier.hasPrefix("en")
                            ? Metrics.englishBackWidth : Metrics.backWidth,
                            height: Metrics.backHeight, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("id.backArrow")
                .accessibilityLabel(NEBaseUIKitSwiftUIBundle.localized("common_back", fallback: "Back"))
                Spacer(minLength: 0)
            }
            .padding(.leading, Metrics.horizontalInset)
            .padding(.top, Metrics.foldableHeaderHeight - Metrics.backCenterBottomInset - Metrics.backHeight / 2)
            .frame(height: Metrics.foldableHeaderHeight, alignment: .topLeading)
        } else {
            NECommonNavigationBarView(title: "", backAction: { dismiss() },
                backgroundColor: .white, separatorColor: Color(hex: 0xE9EFF5), showsSeparator: true)
        }
    }

    private func inputRow<Content: View>(text: Binding<String>, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 4) {
            content()
                .frame(maxWidth: .infinity)
            if !text.wrappedValue.isEmpty {
                Button {
                    text.wrappedValue = ""
                } label: {
                    Image("remove", bundle: NEBaseUIKitSwiftUIBundle.bundle)
                        .renderingMode(.original)
                        .resizable()
                        .scaledToFit()
                        .frame(width: Metrics.clearIconSize, height: Metrics.clearIconSize)
                        .frame(width: 24, height: Metrics.rowHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(NEBaseUIKitSwiftUIBundle.localized("common_clear", fallback: "Clear"))
            }
        }
        .padding(.horizontal, usesFoldablePOCLayout
            ? Metrics.foldableInputHorizontalInset : Metrics.inputHorizontalInset)
        .frame(height: Metrics.rowHeight)
        .background(Color.white)
        .overlay {
            if usesFoldablePOCLayout {
                RoundedRectangle(cornerRadius: Metrics.inputCornerRadius, style: .circular)
                    .strokeBorder(Metrics.foldableInputBorder, lineWidth: 1 / max(1, displayScale))
            } else {
                RoundedRectangle(cornerRadius: Metrics.inputCornerRadius, style: .continuous)
                    .stroke(Color(hex: 0xDBE0E8), lineWidth: 1)
            }
        }
    }

    private func clearConfig() {
        do {
            try DemoPrivateCloudConfigStore.clearConfig()
            focusedField = nil
            environment.showToast(localizable("poc_clear_config_success"))
        } catch {
            environment.showToast(localizable("failed_operation"), level: .error)
        }
    }

    private func login() {
        guard !account.trimmingCharacters(in: .whitespaces).isEmpty else {
            environment.loginErrorMessage = localizable("poc_account_required")
            return
        }
        guard !token.trimmingCharacters(in: .whitespaces).isEmpty else {
            environment.loginErrorMessage = localizable("poc_token_required")
            return
        }
        focusedField = nil
        environment.loginWithPOC(account: account, token: token)
    }
}

#if DEBUG
struct PocLoginView_Previews: PreviewProvider {
    static var previews: some View {
        NavigationStack {
            PocLoginView()
                .environmentObject(PreviewMocks.mockEnvironment())
        }
    }
}
#endif
