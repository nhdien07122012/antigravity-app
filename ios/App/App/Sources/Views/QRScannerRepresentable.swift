import SwiftUI
import AVFoundation

// MARK: - Native AVFoundation QR Camera Bridge
private struct QRCameraPreviewRepresentable: UIViewControllerRepresentable {
    let isScanning: Bool
    let onScanned: (String) -> Void
    let onCameraUnavailable: () -> Void

    func makeUIViewController(context: Context) -> QRCameraViewController {
        let vc = QRCameraViewController()
        vc.onScanned = onScanned
        vc.onCameraUnavailable = onCameraUnavailable
        return vc
    }

    func updateUIViewController(_ uiViewController: QRCameraViewController, context: Context) {
        uiViewController.setRunning(isScanning)
    }
}

private final class QRCameraViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onScanned: ((String) -> Void)?
    var onCameraUnavailable: (() -> Void)?

    private var captureSession: AVCaptureSession?
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var didEmitScan = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        setupCamera()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        setRunning(false)
    }

    private func setupCamera() {
        let session = AVCaptureSession()

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                self.onCameraUnavailable?()
            }
            return
        }

        session.addInput(input)

        let metadataOutput = AVCaptureMetadataOutput()
        if session.canAddOutput(metadataOutput) {
            session.addOutput(metadataOutput)
            metadataOutput.setMetadataObjectsDelegate(self, queue: DispatchQueue.main)
            metadataOutput.metadataObjectTypes = [.qr]
        }

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.layer.bounds
        view.layer.addSublayer(layer)
        self.previewLayer = layer
        self.captureSession = session

        setRunning(true)
    }

    func setRunning(_ running: Bool) {
        guard let session = captureSession else { return }
        if running && !session.isRunning {
            DispatchQueue.global(qos: .userInitiated).async {
                session.startRunning()
            }
        } else if !running && session.isRunning {
            DispatchQueue.global(qos: .userInitiated).async {
                session.stopRunning()
            }
        }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard !didEmitScan,
              let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              obj.type == .qr,
              let value = obj.stringValue else { return }

        didEmitScan = true
        setRunning(false)
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        onScanned?(value)
    }
}

// MARK: - SwiftUI Liquid Glass QR Scanner Screen
struct QRScannerView: View {
    @Environment(\.dismiss) private var dismiss
    let onScannedWorkspace: (String) -> Void

    @State private var isScanning = true
    @State private var showPasteAlert = false
    @State private var showCameraUnavailableAlert = false
    @State private var pastedUrl = ""

    var body: some View {
        ZStack {
            QRCameraPreviewRepresentable(
                isScanning: isScanning,
                onScanned: { scannedValue in
                    dismiss()
                    onScannedWorkspace(scannedValue)
                },
                onCameraUnavailable: {
                    showCameraUnavailableAlert = true
                }
            )
            .ignoresSafeArea()

            VStack {
                HStack {
                    Spacer()
                    Text("Quét Mã QR Antigravity")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .liquidGlassCapsule()

                    Spacer()

                    Button {
                        isScanning = false
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                    }
                    .liquidGlassCircle(interactive: true)
                    .accessibilityLabel("Đóng trình quét QR")
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)

                Spacer()

                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(Color.blue.opacity(0.9), lineWidth: 3)
                    .frame(width: 240, height: 240)
                    .shadow(color: Color.blue.opacity(0.45), radius: 14)

                Text("Đưa khung hình vào mã QR kết nối từ máy tính")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.top, 14)

                Spacer()

                Button {
                    prepareClipboardUrl()
                    showPasteAlert = true
                } label: {
                    Label("Dán Link Từ Bộ Nhớ Tạm", systemImage: "doc.on.clipboard")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                }
                .liquidGlassButton(prominent: true, tint: .blue)
                .padding(.bottom, 28)
            }
        }
        .alert("Nhập Hoặc Dán Liên Kết", isPresented: $showPasteAlert) {
            TextField("https://antigravity.google.com/...", text: $pastedUrl)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            Button("Mở Dự Án") {
                let clean = pastedUrl.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty {
                    isScanning = false
                    dismiss()
                    onScannedWorkspace(clean)
                }
            }
            Button("Hủy", role: .cancel) {}
        } message: {
            Text("Dán link Google Antigravity Remote hoặc nhập URL kết nối:")
        }
        .alert("Không Thể Dùng Camera", isPresented: $showCameraUnavailableAlert) {
            Button("Dán Link") {
                prepareClipboardUrl()
                showPasteAlert = true
            }
            Button("Đóng", role: .cancel) {
                dismiss()
            }
        } message: {
            Text("Thiết bị không hỗ trợ camera hoặc chưa cấp quyền. Bạn có thể dán link trực tiếp từ bộ nhớ tạm.")
        }
    }

    private func prepareClipboardUrl() {
        let clipboard = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        pastedUrl = clipboard.hasPrefix("http") ? clipboard : ""
    }
}
