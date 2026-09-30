import AVFoundation
import UIKit

/// Thin wrapper around AVFoundation's capture session. The Simulator has
/// no camera hardware (`isAvailable` is false there), so `CaptureView`
/// falls back to the recents picker only — see CLAUDE.md "Simulator /
/// Device Testing Notes".
@Observable
final class CameraController: NSObject {
    let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private var photoContinuation: CheckedContinuation<UIImage?, Never>?
    private var isConfigured = false

    private var currentInput: AVCaptureDeviceInput?
    private(set) var position: AVCaptureDevice.Position = .back
    private(set) var flashMode: AVCaptureDevice.FlashMode = .off
    private(set) var hasFlash = false

    private static func device(at position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position)
    }

    var isAvailable: Bool {
        Self.device(at: .back) != nil
    }

    var canFlip: Bool {
        Self.device(at: .back) != nil && Self.device(at: .front) != nil
    }

    func configureIfNeeded() async {
        guard isAvailable, !isConfigured else { return }

        let granted = await AVCaptureDevice.requestAccess(for: .video)
        guard granted else { return }

        session.beginConfiguration()
        session.sessionPreset = .photo
        attachInput(for: position)
        if session.canAddOutput(output) {
            session.addOutput(output)
        }
        session.commitConfiguration()
        applyMirroring()
        isConfigured = true
    }

    /// Swaps between the front and back camera while the session runs.
    func flip() {
        guard isConfigured, canFlip else { return }
        position = position == .back ? .front : .back
        session.beginConfiguration()
        if let currentInput { session.removeInput(currentInput) }
        attachInput(for: position)
        session.commitConfiguration()
        applyMirroring()
    }

    /// Off -> auto -> on. Only meaningful when the current camera has a
    /// flash (the front camera and some iPads don't).
    func cycleFlash() {
        guard hasFlash else { return }
        switch flashMode {
        case .off: flashMode = .auto
        case .auto: flashMode = .on
        default: flashMode = .off
        }
    }

    private func attachInput(for position: AVCaptureDevice.Position) {
        guard let device = Self.device(at: position),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return }
        session.addInput(input)
        currentInput = input
        hasFlash = device.hasFlash
        if !hasFlash { flashMode = .off }
    }

    /// Match the saved photo to the selfie-style mirrored preview.
    private func applyMirroring() {
        guard let connection = output.connection(with: .video), connection.isVideoMirroringSupported else { return }
        connection.automaticallyAdjustsVideoMirroring = false
        connection.isVideoMirrored = position == .front
    }

    func start() {
        guard isConfigured, !session.isRunning else { return }
        let session = session
        Task.detached(priority: .userInitiated) {
            session.startRunning()
        }
    }

    func stop() {
        guard session.isRunning else { return }
        let session = session
        Task.detached(priority: .userInitiated) {
            session.stopRunning()
        }
    }

    /// Returns nil if a capture is already in flight: a double-tapped
    /// shutter used to overwrite the first capture's continuation, so that
    /// first call never returned.
    func capturePhoto() async -> UIImage? {
        guard isConfigured, photoContinuation == nil else { return nil }
        return await withCheckedContinuation { continuation in
            self.photoContinuation = continuation
            let settings = AVCapturePhotoSettings()
            if output.supportedFlashModes.contains(flashMode) {
                settings.flashMode = flashMode
            }
            output.capturePhoto(with: settings, delegate: self)
        }
    }
}

extension CameraController: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let image: UIImage? = {
            guard error == nil, let data = photo.fileDataRepresentation() else { return nil }
            return UIImage(data: data)
        }()
        DispatchQueue.main.async { [weak self] in
            self?.photoContinuation?.resume(returning: image)
            self?.photoContinuation = nil
        }
    }
}
