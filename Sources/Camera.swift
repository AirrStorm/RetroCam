import AVFoundation
import CoreImage.CIFilterBuiltins
import Photos
import UIKit

enum Film: String, CaseIterable, Identifiable {
    case seventies = "70s", noir = "Noir", instant = "Instant", digicam = "Digicam"
    var id: String { rawValue }

    func apply(_ input: CIImage) -> CIImage {
        let box = input.extent
        var img = input
        switch self {
        case .seventies: img = img.applyingFilter("CIPhotoEffectTransfer").applyingFilter("CISepiaTone", parameters: ["inputIntensity": 0.25])
        case .noir: img = img.applyingFilter("CIPhotoEffectNoir")
        case .instant: img = img.applyingFilter("CIPhotoEffectInstant")
        case .digicam: img = img.applyingFilter("CIColorControls", parameters: ["inputSaturation": 1.35, "inputContrast": 1.15])
        }
        // Grain, scaled so preview and saved photo look alike
        let s = box.width / 1080 * 1.5
        let grain = CIFilter.randomGenerator().outputImage!
            .transformed(by: CGAffineTransform(scaleX: s, y: s))
            .applyingFilter("CIColorMonochrome", parameters: ["inputColor": CIColor.gray, "inputIntensity": 1])
            .applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                                                          "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 0.15)])
        return grain.composited(over: img).cropped(to: box)
            .applyingFilter("CIVignette", parameters: ["inputIntensity": 1.2, "inputRadius": 2])
            .cropped(to: box)
    }
}

final class Camera: NSObject, ObservableObject, @unchecked Sendable,
                    AVCaptureVideoDataOutputSampleBufferDelegate, AVCapturePhotoCaptureDelegate {
    @Published var frame: CGImage?
    @Published var message = "READY"
    @Published var flash = false
    @Published var film = Film.seventies { didSet { let f = film; queue.async { self.activeFilm = f } } }

    private let session = AVCaptureSession()
    private let video = AVCaptureVideoDataOutput()
    private let photo = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "camera")
    private let context = CIContext()
    private var device: AVCaptureDevice?
    private var activeFilm = Film.seventies
    private var shotFilm = Film.seventies
    private var front = false

    func start() {
        AVCaptureDevice.requestAccess(for: .video) { ok in
            guard ok else { return self.say("ALLOW CAMERA IN SETTINGS") }
            self.queue.async {
                self.configure()
                self.session.startRunning()
            }
        }
    }

    private func configure() {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        session.inputs.forEach { session.removeInput($0) }
        let position: AVCaptureDevice.Position = front ? .front : .back
        device = AVCaptureDevice.default(.builtInTripleCamera, for: .video, position: position)
            ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position)
        guard let device, let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return say("NO CAMERA") }
        session.addInput(input)
        if session.outputs.isEmpty {
            video.alwaysDiscardsLateVideoFrames = true
            video.setSampleBufferDelegate(self, queue: queue)
            session.addOutput(video)
            session.addOutput(photo)
        }
        for c in [video.connection(with: .video), photo.connection(with: .video)].compactMap({ $0 }) {
            c.videoRotationAngle = 90
            c.automaticallyAdjustsVideoMirroring = false
            c.isVideoMirrored = front
        }
        setZoom(front ? 1 : 2)   // triple camera: 2 = the normal 1x lens
    }

    private func setZoom(_ z: CGFloat) {
        guard let d = device, (try? d.lockForConfiguration()) != nil else { return }
        d.videoZoomFactor = min(max(z, d.minAvailableVideoZoomFactor), d.maxAvailableVideoZoomFactor)
        d.unlockForConfiguration()
    }

    func zoom(_ z: CGFloat) { queue.async { if !self.front { self.setZoom(z) } } }
    func flip() { queue.async { self.front.toggle(); self.configure() } }

    func shoot() {
        let wantsFlash = flash, chosen = film
        queue.async {
            guard self.session.isRunning else { return }
            self.shotFilm = chosen
            let settings = AVCapturePhotoSettings()
            if wantsFlash && self.photo.supportedFlashModes.contains(.on) { settings.flashMode = .on }
            self.photo.capturePhoto(with: settings, delegate: self)
        }
    }

    private func say(_ text: String) { DispatchQueue.main.async { self.message = text } }

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixels = CMSampleBufferGetImageBuffer(buffer) else { return }
        let img = activeFilm.apply(CIImage(cvPixelBuffer: pixels))
        guard let cg = context.createCGImage(img, from: img.extent) else { return }
        DispatchQueue.main.async { self.frame = cg }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto shot: AVCapturePhoto, error: Error?) {
        guard error == nil, let data = shot.fileDataRepresentation(),
              let source = CIImage(data: data, options: [.applyOrientationProperty: true]) else { return say("SHOT FAILED") }
        let out = shotFilm.apply(source)
        guard let cg = context.createCGImage(out, from: out.extent) else { return say("SHOT FAILED") }
        var image = UIImage(cgImage: cg)
        if shotFilm == .digicam { image = stamped(image) }
        PHPhotoLibrary.shared().performChanges({
            PHAssetChangeRequest.creationRequestForAsset(from: image)
        }) { ok, _ in self.say(ok ? "SAVED TO PHOTOS" : "COULD NOT SAVE") }
    }

    private func stamped(_ image: UIImage) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(at: .zero)
            let date = DateFormatter()
            date.dateFormat = "''yy MM dd"
            let w = image.size.width
            date.string(from: Date()).draw(at: CGPoint(x: w * 0.66, y: image.size.height - w * 0.1), withAttributes: [
                .font: UIFont.monospacedSystemFont(ofSize: w * 0.045, weight: .bold),
                .foregroundColor: UIColor.orange])
        }
    }
}
