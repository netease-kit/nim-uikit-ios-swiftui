// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import AVFoundation
import CoreImage
import NEChatKit
import NEChatUIKitSwiftUI
import NEBaseUIKitSwiftUI
import NEConversationUIKitSwiftUI
import SwiftUI
import UIKit

struct ConversationQRScannerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.neCommonLocalBackAction) private var localBackAction
    @Environment(\.neAdaptiveNavigationContext) private var navigationContext
    @Environment(\.neAdaptivePageSourceActions) private var sourceActions
    @Environment(\.neChatOwnedPresentationActions) private var ownedActions
    @Environment(\.neAdaptiveMigratesNavigationControls) private var migratesControls
    @StateObject private var scanner = ConversationQRScannerController()
    @State private var toast: ConversationQRScannerToast?
    @State private var didHandleResult = false
    @State private var sourceHostID = UUID()
    @State private var sourceLifecycleID = UUID()
    @State private var navigationID = UUID()

    var token: ConversationThemeToken
    var onRoute: ((NEChatSwiftUIRoute) -> Void)?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            ConversationQRCameraPreview(session: scanner.session)
                .ignoresSafeArea()

            ConversationQRScanBeam(color: beamColor, glowColor: beamGlowColor)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            navigationBar
        }
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .demoHidesTabBar()
        .neCommonTransientOverlay(
            toast,
            placement: .center,
            onDismiss: { value in
                if toast?.id == value.id {
                    toast = nil
                }
            }
        ) { toast in
            Text(toast.message)
                .font(.system(size: 14))
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Color.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .neAdaptivePageLifecycle(onAppear: {
            sourceHostID = UUID()
            sourceActions?.appear(sourceHostID)
            scanner.onScan = handleScanResult
            scanner.start()
        }, onDisappear: {
            sourceActions?.hide(sourceHostID)
            scanner.stop()
        })
        .neAdaptivePageLifecycleScope(sourceActions == nil ? nil : navigationContext.map {
            .init(occurrenceID: sourceLifecycleID, isPresented: $0.isPresented)
        })
        .onChange(of: scanner.statusMessage) { message in
            guard let message, !message.isEmpty else {
                return
            }
            toast = ConversationQRScannerToast(message: message)
            scanner.clearStatusMessage()
        }
        .preferredColorScheme(.dark)
    }

    private var navigationBar: some View {
        ZStack {
            Text(NEConversationUIKitSwiftUIBundle.localized("scan_qr", value: "Scan QR"))
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(.white)
                .lineLimit(1)

            HStack {
                Button {
                    close()
                } label: {
                    Image("back_arrow", bundle: NEBaseUIKitSwiftUIBundle.bundle)
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 10, height: 18)
                        .foregroundColor(.white)
                        .frame(width: 50, height: 44, alignment: .leading)
                }
                .buttonStyle(.plain)
                .contentShape(Rectangle())
                .accessibilityLabel(NEConversationUIKitSwiftUIBundle.localized("cancel", value: "Cancel"))
                .opacity(migratesControls ? 0 : 1)
                .allowsHitTesting(!migratesControls)
                .accessibilityHidden(migratesControls)

                Spacer()
            }
            .padding(.horizontal, 16)
        }
        .frame(height: 44)
        .background(Color.clear)
        .neAdaptiveNavigationDescriptor(navigationDescriptor)
    }

    private var navigationDescriptor: NEAdaptiveNavigationDescriptor? {
        guard migratesControls, let navigationContext else { return nil }
        return .init(ownerID: navigationID.uuidString, context: navigationContext,
            title: NEConversationUIKitSwiftUIBundle.localized("scan_qr", value: "Scan QR"),
            back: .init(label: .init(id: "back", title: ""),
                accessibilityLabel: NEConversationUIKitSwiftUIBundle.localized("cancel", value: "Cancel"),
                perform: close))
    }

    private func close() {
        if let localBackAction { localBackAction() } else { dismiss() }
    }

    private var beamColor: UIColor {
        token.styleMode == .fun
            ? UIColor(red: 0.133, green: 0.827, blue: 0.608, alpha: 1)
            : UIColor(red: 0.275, green: 0.525, blue: 1, alpha: 1)
    }

    private var beamGlowColor: UIColor {
        token.styleMode == .fun
            ? UIColor(red: 0.365, green: 0.914, blue: 0.651, alpha: 1)
            : UIColor(red: 0.337, green: 0.659, blue: 1, alpha: 1)
    }

    @discardableResult
    private func handleScanResult(_ result: String) -> Bool {
        guard !didHandleResult else {
            return true
        }
        didHandleResult = true

        let parsed = ConversationQRCodeParser.parse(result)
        if let message = parsed.errorMessage {
            showToastThenDismiss(message)
            return true
        }

        guard parsed.qrCode != nil else {
            showToastThenDismiss(NEConversationUIKitSwiftUIBundle.localized("scan_qr_fail", value: "Scan failed, please try again"))
            return true
        }

        let route = NEChatSwiftUIRoute.aiRobot(
            .init(kind: .bind, autoBindQrCode: parsed.qrCode, sourceURL: ContactAIRobotBindRouter)
        )
        if let ownedActions {
            guard let source = sourceActions?.capture(sourceHostID) else { return true }
            defer { source.finish() }
            guard source.isCurrent() else { return true }
            _ = ownedActions.open(source, route)
            return true
        }
        dismiss()
        // Let NavigationStack finish popping the scanner before pushing the
        // binding route, matching UIKit's scan-page removal behavior.
        if let onRoute {
            onRoute(route)
        } else {
            // Keep the scanner usable when embedded by a host that does not
            // provide a handoff callback.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                NEChatUIKitSwiftUIClient.shared.router.enqueue(
                    route,
                    sourceURL: ContactAIRobotBindRouter
                )
            }
        }
        return true
    }

    private func showToastThenDismiss(_ message: String) {
        toast = ConversationQRScannerToast(message: message)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            close()
        }
    }
}

private final class ConversationQRScannerController: NSObject, ObservableObject {
    let session = AVCaptureSession()
    var onScan: ((String) -> Bool)?

    @Published var statusMessage: String?

    private let sessionQueue = DispatchQueue(label: "com.netease.imuikit.swiftui.example.qrscanner")
    private let scanQueue = DispatchQueue(label: "com.netease.imuikit.swiftui.example.qrscanner.detect")
    private var isHandlingScanResult = false
    private var isConfigured = false
    private var videoDataOutput: AVCaptureVideoDataOutput?
    private lazy var qrDetector = CIDetector(
        ofType: CIDetectorTypeQRCode,
        context: nil,
        options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
    )

    func start() {
        isHandlingScanResult = false
        requestPermissionAndConfigure()
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else {
                return
            }
            self.session.stopRunning()
        }
    }

    func clearStatusMessage() {
        statusMessage = nil
    }

    private func requestPermissionAndConfigure() {
        Task {
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized:
                configureIfNeeded()
            case .notDetermined:
                let granted = await withCheckedContinuation { continuation in
                    AVCaptureDevice.requestAccess(for: .video) { granted in
                        continuation.resume(returning: granted)
                    }
                }
                granted ? configureIfNeeded() : showNoPermission()
            default:
                showNoPermission()
            }
        }
    }

    private func showNoPermission() {
        Task { @MainActor in
            statusMessage = NEConversationUIKitSwiftUIBundle.localized("scan_qr_no_camera_permission", value: "Please enable camera permission in Settings")
        }
    }

    private func configureIfNeeded() {
        sessionQueue.async { [weak self] in
            guard let self else {
                return
            }
            if self.isConfigured {
                self.startRunning()
                return
            }

            self.session.beginConfiguration()
            self.session.sessionPreset = .high

            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device),
                  self.session.canAddInput(input)
            else {
                self.session.commitConfiguration()
                self.showFailure()
                return
            }
            self.session.addInput(input)

            let metadataOutput = AVCaptureMetadataOutput()
            guard self.session.canAddOutput(metadataOutput) else {
                self.session.commitConfiguration()
                self.showFailure()
                return
            }
            self.session.addOutput(metadataOutput)
            metadataOutput.setMetadataObjectsDelegate(self, queue: .main)
            let supportedTypes: [AVMetadataObject.ObjectType] = [
                .qr, .ean13, .ean8, .code128, .code39, .code93, .aztec, .pdf417, .dataMatrix,
            ]
            metadataOutput.metadataObjectTypes = supportedTypes.filter {
                metadataOutput.availableMetadataObjectTypes.contains($0)
            }
            metadataOutput.rectOfInterest = CGRect(x: 0, y: 0, width: 1, height: 1)

            // Metadata scanning is the primary path. Core Image keeps scanning
            // usable on devices where AVCaptureMetadataOutput misses a frame.
            let videoOutput = AVCaptureVideoDataOutput()
            videoOutput.alwaysDiscardsLateVideoFrames = true
            videoOutput.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            ]
            if self.session.canAddOutput(videoOutput) {
                self.session.addOutput(videoOutput)
                videoOutput.setSampleBufferDelegate(self, queue: self.scanQueue)
                self.videoDataOutput = videoOutput
            }

            self.session.commitConfiguration()
            self.isConfigured = true
            self.startRunning()
        }
    }

    private func startRunning() {
        Task { @MainActor in
            statusMessage = nil
        }
        guard !session.isRunning else {
            return
        }
        session.startRunning()
    }

    private func showFailure() {
        Task { @MainActor in
            statusMessage = NEConversationUIKitSwiftUIBundle.localized("scan_qr_fail", value: "Scan failed, please try again")
        }
    }

    private func handleDetectedQRCode(_ value: String) {
        guard !value.isEmpty, !isHandlingScanResult else {
            return
        }
        isHandlingScanResult = true
        stop()
        UINotificationFeedbackGenerator().notificationOccurred(.success)

        let handled = onScan?(value) ?? false
        if !handled {
            isHandlingScanResult = false
            startRunning()
        }
    }
}

extension ConversationQRScannerController: AVCaptureMetadataOutputObjectsDelegate, AVCaptureVideoDataOutputSampleBufferDelegate {
    func metadataOutput(_: AVCaptureMetadataOutput,
                        didOutput metadataObjects: [AVMetadataObject],
                        from _: AVCaptureConnection)
    {
        for object in metadataObjects {
            guard let readableObject = object as? AVMetadataMachineReadableCodeObject,
                  let value = readableObject.stringValue,
                  !value.isEmpty else {
                continue
            }
            handleDetectedQRCode(value)
            return
        }
    }

    func captureOutput(_: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from _: AVCaptureConnection)
    {
        guard !isHandlingScanResult,
              let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              let features = qrDetector?.features(in: CIImage(cvPixelBuffer: imageBuffer)) else {
            return
        }

        for feature in features {
            guard let qrFeature = feature as? CIQRCodeFeature,
                  let value = qrFeature.messageString,
                  !value.isEmpty else {
                continue
            }
            DispatchQueue.main.async { [weak self] in
                self?.handleDetectedQRCode(value)
            }
            return
        }
    }
}

private struct ConversationQRCameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context _: Context) -> PreviewView {
        let view = PreviewView()
        view.videoPreviewLayer.session = session
        view.videoPreviewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewView, context _: Context) {
        uiView.videoPreviewLayer.session = session
    }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass {
            AVCaptureVideoPreviewLayer.self
        }

        var videoPreviewLayer: AVCaptureVideoPreviewLayer {
            layer as! AVCaptureVideoPreviewLayer
        }
    }
}

private struct ConversationQRScanBeam: View {
    var color: UIColor
    var glowColor: UIColor
    @State private var offset: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            ConversationQRScanBeamRepresentable(color: color, glowColor: glowColor)
                .frame(height: 64)
                .offset(y: offset)
                .onAppear {
                    let startY = proxy.safeAreaInsets.top + 44
                    offset = startY
                    withAnimation(.linear(duration: 2.5).repeatForever(autoreverses: false)) {
                        offset = proxy.size.height
                    }
                }
        }
        .clipped()
    }
}

private struct ConversationQRScanBeamRepresentable: UIViewRepresentable {
    let color: UIColor
    let glowColor: UIColor

    func makeUIView(context _: Context) -> ConversationQRScanBeamUIKitView {
        ConversationQRScanBeamUIKitView(color: color, glowColor: glowColor)
    }

    func updateUIView(_ uiView: ConversationQRScanBeamUIKitView, context _: Context) {
        uiView.color = color
        uiView.glowColor = glowColor
    }
}

/// UIKit's scanner uses two elliptical radial gradients. Keeping the same
/// Core Graphics drawing here prevents the SwiftUI scanner from drifting
/// visually from the Swift implementation.
private final class ConversationQRScanBeamUIKitView: UIView {
    var color: UIColor {
        didSet { setNeedsDisplay() }
    }

    var glowColor: UIColor {
        didSet { setNeedsDisplay() }
    }

    init(color: UIColor, glowColor: UIColor) {
        self.color = color
        self.glowColor = glowColor
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
    }

    required init?(coder: NSCoder) {
        color = .systemBlue
        glowColor = .systemBlue
        super.init(coder: coder)
        backgroundColor = .clear
        isOpaque = false
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else {
            return
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let center = CGPoint(x: rect.midX, y: rect.maxY)

        drawEllipticalGradient(
            context: context,
            colorSpace: colorSpace,
            colors: [glowColor, glowColor.withAlphaComponent(0.28), .clear],
            locations: [0, 0.50, 1],
            center: center,
            horizontalRadius: rect.width * 0.53,
            verticalRadius: rect.height * 0.96
        )
        drawEllipticalGradient(
            context: context,
            colorSpace: colorSpace,
            colors: [color, color.withAlphaComponent(0.22), .clear],
            locations: [0, 0.42, 1],
            center: center,
            horizontalRadius: rect.width * 0.36,
            verticalRadius: rect.height * 0.53
        )
    }

    private func drawEllipticalGradient(context: CGContext,
                                        colorSpace: CGColorSpace,
                                        colors: [UIColor],
                                        locations: [CGFloat],
                                        center: CGPoint,
                                        horizontalRadius: CGFloat,
                                        verticalRadius: CGFloat) {
        guard verticalRadius > 0,
              let gradient = CGGradient(
                colorsSpace: colorSpace,
                colors: colors.map(\.cgColor) as CFArray,
                locations: locations
              ) else {
            return
        }

        context.saveGState()
        context.translateBy(x: center.x, y: center.y)
        context.scaleBy(x: horizontalRadius / verticalRadius, y: 1)
        context.drawRadialGradient(
            gradient,
            startCenter: .zero,
            startRadius: 0,
            endCenter: .zero,
            endRadius: verticalRadius,
            options: .drawsBeforeStartLocation
        )
        context.restoreGState()
    }
}

private enum ConversationQRCodeParser {
    static func parse(_ rawValue: String) -> (qrCode: String?, errorMessage: String?) {
        guard let data = rawValue.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let qrCode = dict["qrCode"] as? String,
              !qrCode.isEmpty
        else {
            return (nil, nil)
        }

        if let expireAt = dict["expireAt"] as? TimeInterval,
           Date(timeIntervalSince1970: expireAt / 1000) < Date()
        {
            return (
                nil,
                NEConversationUIKitSwiftUIBundle.localized("qr_code_expired", value: "QR code has expired")
            )
        }

        return (qrCode, nil)
    }
}

private struct ConversationQRScannerToast: Identifiable, Equatable {
    var id = UUID().uuidString
    var message: String
}
