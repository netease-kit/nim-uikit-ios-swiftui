// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import SwiftUI
import UIKit

public extension View {
  func aiWordSearchPresenter(client: NEAISearchSwiftUIClient = .shared) -> some View {
    modifier(AIWordSearchPresenter(client: client))
  }

  /// Presents inside a finite content column whose safe area and rail are
  /// already handled by the host. Install only one presenter for a client.
  @MainActor
  func aiWordSearchColumnPresenter(
    client: NEAISearchSwiftUIClient = .shared,
    showsCancelButton: Bool = false,
    viewModelFactory: @escaping @MainActor (AIWordSearchRoute) -> AIWordSearchViewModel
      = { AIWordSearchViewModel(route: $0) }
  ) -> some View {
    modifier(AIWordSearchColumnPresenter(client: client,
                                        showsCancelButton: showsCancelButton,
                                        viewModelFactory: viewModelFactory))
  }
}

@MainActor
private struct AIWordSearchColumnPresenter: ViewModifier {
  @ObservedObject var client: NEAISearchSwiftUIClient
  var showsCancelButton: Bool
  var viewModelFactory: @MainActor (AIWordSearchRoute) -> AIWordSearchViewModel

  func body(content: Content) -> some View {
    content
      .onAppear { client.registerColumnHost() }
      .onDisappear { client.unregisterColumnHost() }
      .overlay {
        // Only mount the overlay while it has content: an always-present
        // GeometryReader + contentShape over the host swallows touches meant
        // for pages pushed above it (e.g. chat settings).
        if client.activeRoute != nil || client.toastMessage != nil {
          GeometryReader { geometry in
            ZStack(alignment: .top) {
              if let route = client.activeRoute {
                ZStack {
                  Color.black.opacity(NEAISearchSwiftUIConstants.columnDimOpacity)

                  VStack(spacing: 0) {
                    // Only the region outside the panel owns the dim tap.
                    Color.clear
                      .contentShape(Rectangle())
                      .onTapGesture { client.dismissRoute(ifCurrentID: route.id) }
                      .accessibilityIdentifier("ai.word.search.column.dim")

                    AIWordSearchView(route: route, viewModelFactory: viewModelFactory) {
                      client.dismissRoute(ifCurrentID: route.id)
                    }
                    .environment(\.aiWordSearchColumnPresentation,
                                 AIWordSearchColumnPresentationContext(
                                   maximumPanelHeight: max(0, geometry.size.height),
                                   showsCancelButton: showsCancelButton
                                 ))
                    .id(route.id)
                    .accessibilityIdentifier("ai.word.search.column.panel")
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                  }
                }
              }

              if let toast = client.toastMessage {
                AIWordSearchPresenterToastView(message: toast)
                  .padding(.top, 56)
                  .allowsHitTesting(false)
                  .transition(.move(edge: .top).combined(with: .opacity))
                  .onAppear {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                      client.consumeToast()
                    }
                  }
              }
            }
            .frame(width: max(0, geometry.size.width), height: max(0, geometry.size.height))
            // Visual clipping alone does not limit descendant hit regions.
            .contentShape(Rectangle())
            .clipped()
          }
        }
      }
      .animation(.easeInOut(duration: 0.25), value: client.activeRoute?.id)
      .animation(.easeInOut(duration: 0.2), value: client.toastMessage)
      // 与 Swift `NEAISearchManager.presentInColumn` 对齐：面板出现前结束聊天
      // 输入的编辑态，否则面板首次展开时聊天输入框会重挂载并抢走焦点。
      .onChange(of: client.activeRoute?.id) { routeID in
        guard routeID != nil else { return }
        UIApplication.shared.sendAction(
          #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil
        )
      }
  }
}

private struct AIWordSearchPresenter: ViewModifier {
  @ObservedObject var client: NEAISearchSwiftUIClient

  func body(content: Content) -> some View {
    content
      .overlay {
        // A mounted column presenter owns the route; rendering again here would
        // duplicate the panel at window scope.
        if client.columnHostCount == 0, let route = client.activeRoute {
          ZStack(alignment: .bottom) {
            Color.black.opacity(0.25)
              .ignoresSafeArea()
              .onTapGesture {
                client.dismissActiveRoute()
              }

            AIWordSearchView(route: route) {
              client.dismissActiveRoute()
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
          }
          .ignoresSafeArea(edges: .bottom)
        }
      }
      .overlay(alignment: .top) {
        if client.columnHostCount == 0, let toast = client.toastMessage {
          AIWordSearchPresenterToastView(message: toast)
            .padding(.top, 56)
            .transition(.move(edge: .top).combined(with: .opacity))
            .onAppear {
              DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                client.consumeToast()
              }
            }
        }
      }
      .animation(.easeInOut(duration: 0.25), value: client.activeRoute?.id)
      .animation(.easeInOut(duration: 0.2), value: client.toastMessage)
  }
}

private struct AIWordSearchPresenterToastView: View {
  var message: String

  var body: some View {
    Text(message)
      .font(.system(size: 14))
      .foregroundStyle(Color.white)
      .multilineTextAlignment(.center)
      .padding(.horizontal, 14)
      .padding(.vertical, 8)
      .background(Color.black.opacity(0.76), in: Capsule())
      .padding(.horizontal, 24)
  }
}
