// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import Foundation

/// SwiftUI 基础层通用本地化入口，与 UIKit `commonLocalizable` 同名。
public func commonLocalizable(_ key: String) -> String {
    NEBaseUIKitSwiftUIBundle.localized(key)
}

public func commonLocalizable(_ key: String, fallback: String) -> String {
    NEBaseUIKitSwiftUIBundle.localized(key, fallback: fallback)
}
