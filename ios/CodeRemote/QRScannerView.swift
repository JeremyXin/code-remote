import SwiftUI
@preconcurrency import AVFoundation

/// Sendable box for an immutable, retained camera frame handed from videoQueue to the main actor renderer.
private struct SampleBufferBox: @unchecked Sendable {
    let value: CMSampleBuffer
}

struct QRScannerView: UIViewControllerRepresentable {
    let onCode: (String) -> Void

    func makeUIViewController(context: Context) -> ScannerViewController {
        let controller = ScannerViewController()
        controller.onCode = onCode
        return controller
    }

    func updateUIViewController(_ uiViewController: ScannerViewController, context: Context) {}
}

/// QR scanner preview fed from `AVCaptureVideoDataOutput` into an `AVSampleBufferDisplayLayer`.
/// (`AVCaptureVideoPreviewLayer` can remain black while a Mac Device Hub session owns the
/// device camera; the video-data path still renders frames once the device camera is free.)
final class ScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate, AVCaptureVideoDataOutputSampleBufferDelegate {
    var onCode: ((String) -> Void)?

    // AVCaptureSession is configured once on the main thread and start/stop is serialized on sessionQueue.
    nonisolated(unsafe) private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "dev.coderemote.qr.session")
    private let videoQueue = DispatchQueue(label: "dev.coderemote.qr.video")
    private let previewView = UIView()
    private let displayLayer = AVSampleBufferDisplayLayer()
    private let guideView = UIView()
    private let messageLabel = UILabel()
    private var configured = false
    private var handled = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        previewView.translatesAutoresizingMaskIntoConstraints = false
        previewView.backgroundColor = .black
        previewView.layer.masksToBounds = true
        displayLayer.videoGravity = .resizeAspectFill
        displayLayer.backgroundColor = UIColor.black.cgColor
        previewView.layer.addSublayer(displayLayer)
        view.addSubview(previewView)

        guideView.translatesAutoresizingMaskIntoConstraints = false
        guideView.layer.borderColor = UIColor.white.withAlphaComponent(0.85).cgColor
        guideView.layer.borderWidth = 2
        guideView.layer.cornerRadius = 16
        guideView.isUserInteractionEnabled = false
        view.addSubview(guideView)

        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        messageLabel.textColor = .white
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0
        messageLabel.font = .preferredFont(forTextStyle: .body)
        messageLabel.text = "将电脑端显示的二维码放入框内"
        view.addSubview(messageLabel)

        NSLayoutConstraint.activate([
            previewView.topAnchor.constraint(equalTo: view.topAnchor),
            previewView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            previewView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            previewView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            guideView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            guideView.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            guideView.widthAnchor.constraint(equalToConstant: 240),
            guideView.heightAnchor.constraint(equalToConstant: 240),
            messageLabel.topAnchor.constraint(equalTo: guideView.bottomAnchor, constant: 20),
            messageLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            messageLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
        ])

        prepareCamera()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if configured {
            startSession()
        } else if AVCaptureDevice.authorizationStatus(for: .video) == .authorized {
            configureSession()
            startSession()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutPreview()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stopSession()
    }

    // MARK: - Permission & session

    private func prepareCamera() {
        guard AVCaptureDevice.default(for: .video) != nil else {
            messageLabel.text = "相机不可用（模拟器不支持扫码）。\n请关闭此页并使用\"粘贴配对码\"。"
            return
        }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(sessionRuntimeError(_:)),
            name: .AVCaptureSessionRuntimeError,
            object: session
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(sessionInterruptionEnded(_:)),
            name: .AVCaptureSessionInterruptionEnded,
            object: session
        )
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if granted {
                        self.configureSession()
                        self.startSession()
                    } else {
                        self.messageLabel.text = "未获得相机权限。请在系统设置中允许，或使用\"粘贴配对码\"。"
                    }
                }
            }
        default:
            messageLabel.text = "未获得相机权限。请在系统设置中允许，或使用\"粘贴配对码\"。"
        }
    }

    private func configureSession() {
        guard !configured else { return }
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input)
        else {
            messageLabel.text = "无法启动相机。请使用\"粘贴配对码\"。"
            return
        }

        session.beginConfiguration()
        session.addInput(input)

        let metadataOutput = AVCaptureMetadataOutput()
        guard session.canAddOutput(metadataOutput) else {
            session.commitConfiguration()
            messageLabel.text = "无法启动扫码。请使用\"粘贴配对码\"。"
            return
        }
        session.addOutput(metadataOutput)
        metadataOutput.setMetadataObjectsDelegate(self, queue: .main)
        if metadataOutput.availableMetadataObjectTypes.contains(.qr) {
            metadataOutput.metadataObjectTypes = [.qr]
        }

        let videoOutput = AVCaptureVideoDataOutput()
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)]
        guard session.canAddOutput(videoOutput) else {
            session.commitConfiguration()
            messageLabel.text = "无法启动相机预览。请使用\"粘贴配对码\"。"
            return
        }
        session.addOutput(videoOutput)
        videoOutput.setSampleBufferDelegate(self, queue: videoQueue)
        session.commitConfiguration()

        configured = true
        layoutPreview()
    }

    private func startSession() {
        guard configured else { return }
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.session.isRunning {
                self.session.startRunning()
            }
        }
    }

    private func stopSession() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    private func layoutPreview() {
        let bounds = previewView.bounds
        guard bounds.width > 0, bounds.height > 0 else { return }
        let orientation = view.window?.windowScene?.interfaceOrientation ?? .portrait
        let angle: CGFloat
        switch orientation {
        case .portrait: angle = .pi / 2
        case .portraitUpsideDown: angle = -.pi / 2
        case .landscapeLeft: angle = .pi
        case .landscapeRight: angle = 0
        default: angle = .pi / 2
        }
        let rotated = abs(angle) == .pi / 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        displayLayer.bounds = CGRect(
            x: 0,
            y: 0,
            width: rotated ? bounds.height : bounds.width,
            height: rotated ? bounds.width : bounds.height
        )
        displayLayer.position = CGPoint(x: bounds.midX, y: bounds.midY)
        displayLayer.setAffineTransform(CGAffineTransform(rotationAngle: angle))
        CATransaction.commit()
    }

    @objc private func sessionRuntimeError(_ note: Notification) {
        let error = note.userInfo?[AVCaptureSessionErrorKey] as? Error
        DispatchQueue.main.async { [weak self] in
            self?.messageLabel.text = "相机运行出错：\(error?.localizedDescription ?? "未知错误")"
        }
    }

    @objc private func sessionInterruptionEnded(_ note: Notification) {
        startSession()
    }

    // MARK: - Video / metadata delegates

    nonisolated func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        let box = SampleBufferBox(value: sampleBuffer)
        Task { @MainActor [weak self] in
            self?.render(box.value)
        }
    }

    @MainActor
    private func render(_ sampleBuffer: CMSampleBuffer) {
        if displayLayer.status == .failed {
            displayLayer.flush()
        }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(
                dict,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
            )
        }
        displayLayer.enqueue(sampleBuffer)
    }

    nonisolated func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              object.type == .qr,
              let value = object.stringValue
        else { return }
        Task { @MainActor [weak self] in
            guard let self, !self.handled else { return }
            self.handled = true
            self.onCode?(value)
        }
    }
}
