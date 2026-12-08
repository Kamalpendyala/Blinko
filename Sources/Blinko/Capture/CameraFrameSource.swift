import Foundation
import AVFoundation
import CoreMedia
import CoreVideo
import BlinkoCore

/// AVFoundation-backed frame source.
///
/// Configured for the lowest preset Vision handles reliably, drops late frames,
/// and fully stops the session when `stop()` is called so the camera indicator
/// goes dark between bursts.
public final class CameraFrameSource: NSObject, FrameSource {
    public var onFrame: ((VideoFrame) -> Void)?
    public var onError: ((FrameSourceError) -> Void)?

    public var isRunning: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return running
    }

    private let session = AVCaptureSession()
    private let captureQueue = DispatchQueue(label: "blinko.camera")
    private let stateLock = NSLock()
    private var running = false
    private var configured = false
    /// Stable identifier of the configured camera, used to invalidate a
    /// posture baseline captured with a different device.
    public private(set) var deviceID: String?

    public override init() {
        super.init()
    }

    /// Requests camera access, delivering the result on the main queue.
    public static func requestCameraAccess(_ completion: @escaping (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            completion(true)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async { completion(granted) }
            }
        default:
            completion(false)
        }
    }

    public func start() throws {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
            throw FrameSourceError.permissionDenied
        }

        try configureIfNeeded()

        stateLock.lock()
        running = true
        stateLock.unlock()

        captureQueue.async { [session] in
            if !session.isRunning {
                session.startRunning()
            }
        }
    }

    /// Stops frame delivery immediately without tearing the session down.
    ///
    /// Burst end splits stop into two steps so it can drain in-flight work
    /// between them: `waitForCallbacks()` only queues behind frame callbacks,
    /// not behind the (potentially slow) `stopRunning()` call.
    public func stopDelivering() {
        stateLock.lock()
        running = false
        stateLock.unlock()
    }

    /// Tears the capture session down. Enqueued on the capture queue so it
    /// stays ordered with `start()`; safe to call after `stopDelivering()`.
    public func finishStopping() {
        captureQueue.async { [session] in
            if session.isRunning {
                session.stopRunning()
            }
        }
    }

    public func stop() {
        stopDelivering()
        finishStopping()
    }

    /// Blocks until any capture callback already in flight has returned. The
    /// pipeline calls this at burst end so no new frame can be enqueued after
    /// its final delivery drain.
    func waitForCallbacks() {
        captureQueue.sync { }
    }

    // MARK: - Configuration

    private func configureIfNeeded() throws {
        guard !configured else { return }

        let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
            ?? AVCaptureDevice.default(for: .video)
        guard let device else {
            throw FrameSourceError.cameraUnavailable
        }
        deviceID = device.uniqueID

        let input: AVCaptureDeviceInput
        do {
            input = try AVCaptureDeviceInput(device: device)
        } catch {
            throw FrameSourceError.configurationFailed(error.localizedDescription)
        }

        session.beginConfiguration()
        defer { session.commitConfiguration() }

        // Lowest preset Vision still handles reliably (spec §4.1).
        if session.canSetSessionPreset(.vga640x480) {
            session.sessionPreset = .vga640x480
        } else if session.canSetSessionPreset(.medium) {
            session.sessionPreset = .medium
        }

        guard session.canAddInput(input) else {
            throw FrameSourceError.configurationFailed("camera input was rejected")
        }
        session.addInput(input)

        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
        ]
        output.setSampleBufferDelegate(self, queue: captureQueue)

        guard session.canAddOutput(output) else {
            throw FrameSourceError.configurationFailed("video output was rejected")
        }
        session.addOutput(output)

        // A 15 fps cap is ample for 100–400 ms blinks and halves the number of
        // Vision requests (and BGRA buffers) allocated during each burst.
        // Configure it after the input is attached: adding an input (and setting
        // the preset above) can make the session reselect the device's active
        // format, so checking activeFormat earlier can target the wrong format.
        let targetFPS = 15.0
        let supportsTargetFPS = device.activeFormat.videoSupportedFrameRateRanges.contains {
            $0.minFrameRate <= targetFPS && targetFPS <= $0.maxFrameRate
        }
        if supportsTargetFPS {
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                let frameDuration = CMTime(value: 1, timescale: Int32(targetFPS))
                if device.activeVideoMinFrameDuration != frameDuration {
                    device.activeVideoMinFrameDuration = frameDuration
                }
                if device.activeVideoMaxFrameDuration != frameDuration {
                    device.activeVideoMaxFrameDuration = frameDuration
                }
            } catch {
                // Keep the camera's default rate if the device refuses the cap.
            }
        }

        configured = true
    }
}

extension CameraFrameSource: AVCaptureVideoDataOutputSampleBufferDelegate {
    public func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        autoreleasepool {
            guard isRunning,
                  let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
                return
            }
            let frame = VideoFrame(
                timestamp: ProcessInfo.processInfo.systemUptime,
                pixelBuffer: pixelBuffer
            )
            onFrame?(frame)
        }
    }
}
