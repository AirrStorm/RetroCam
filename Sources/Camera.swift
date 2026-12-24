import AVFoundation
import CoreImage
import Photos
import UIKit

enum Look: String, CaseIterable, Identifiable {
    case huji = "Classic", kod = "Warm", bw = "B&W", cool = "Cool", faded = "Faded"
    var id: String { rawValue }

    func apply(_ input: CIImage, grain amount: CGFloat) -> CIImage {
        let box = input.extent
        var image = input
        switch self {
        case .huji: image = tint(colour(image, saturation: 1.3, contrast: 1.12), 1.04, 1.0, 0.95)
        case .kod: image = tint(colour(image, saturation: 1.1, contrast: 1.05), 1.12, 1.02, 0.86)
        case .bw: image = colour(image.applyingFilter("CIPhotoEffectNoir"), saturation: 0, contrast: 1.08)
        case .cool: image = tint(colour(image, saturation: 1.1, contrast: 1.1), 0.9, 1.0, 1.14)
        case .faded: image = image.applyingFilter("CIPhotoEffectFade")
        }
        // soft cheap-lens focus, glowing highlights, dark corners
        image = image.clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: ["inputRadius": box.width / 1400])
            .applyingFilter("CIBloom", parameters: ["inputRadius": box.width / 120, "inputIntensity": 0.35])
            .cropped(to: box)
        image = image.applyingFilter("CIVignette", parameters: ["inputIntensity": 0.9, "inputRadius": 1.6])
            .cropped(to: box)
        return amount > 0 ? grain(image, amount) : image
    }

    private func grain(_ image: CIImage, _ amount: CGFloat) -> CIImage {
        guard let random = CIFilter(name: "CIRandomGenerator")?.outputImage else { return image }
        let box = image.extent
        let size = max(1, box.width / 1200)
        let strength = amount * 0.16   // slider at full is under half the old strength
        let channel = CIVector(x: strength, y: 0, z: 0, w: 0)
        let noise = random
            .transformed(by: CGAffineTransform(translationX: CGFloat.random(in: -500...0), y: CGFloat.random(in: -500...0)))
            .transformed(by: CGAffineTransform(scaleX: size, y: size))
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": channel, "inputGVector": channel, "inputBVector": channel,
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBiasVector": CIVector(x: 0.5 - strength / 2, y: 0.5 - strength / 2, z: 0.5 - strength / 2, w: 1)])
            .cropped(to: box)
        return noise.applyingFilter("CISoftLightBlendMode", parameters: ["inputBackgroundImage": image])
            .cropped(to: box)
    }

    private func colour(_ image: CIImage, saturation: Double, contrast: Double) -> CIImage {
        image.applyingFilter("CIColorControls", parameters: ["inputSaturation": saturation, "inputContrast": contrast])
    }

    private func tint(_ image: CIImage, _ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CIImage {
        image.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: r, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: g, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: b, w: 0)])
    }
}

/// A random orange glow from any edge, in varying sizes
func lightLeak(on image: CIImage) -> CIImage {
    let box = image.extent
    var x = CGFloat.random(in: box.minX...box.maxX)
    var y = CGFloat.random(in: box.minY...box.maxY)
    if Bool.random() {
        x = Bool.random() ? box.minX : box.maxX
    } else {
        y = Bool.random() ? box.minY : box.maxY
    }
    guard let gradient = CIFilter(name: "CIRadialGradient", parameters: [
        "inputCenter": CIVector(x: x, y: y),
        "inputRadius0": 0,
        "inputRadius1": box.width * CGFloat.random(in: 0.15...0.8),
        "inputColor0": CIColor(red: 1, green: CGFloat.random(in: 0.2...0.5), blue: 0.05, alpha: CGFloat.random(in: 0.4...0.85)),
        "inputColor1": CIColor(red: 0, green: 0, blue: 0, alpha: 0)
    ])?.outputImage else { return image }
    return gradient.cropped(to: box)
        .applyingFilter("CIScreenBlendMode", parameters: ["inputBackgroundImage": image])
        .cropped(to: box)
}

final class Camera: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    @Published var frame: UIImage?
    @Published var look = Look.huji
    @Published var flash = true
    @Published var grain = UserDefaults.standard.object(forKey: "grain") as? Double ?? 0.25 {
        didSet { UserDefaults.standard.set(grain, forKey: "grain") }
    }
    @Published var developing = false
    @Published var message: String?

    private let session = AVCaptureSession()
    private let video = AVCaptureVideoDataOutput()
    private let photo = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "camera.session")
    private let frames = DispatchQueue(label: "camera.frames")
    private let context = CIContext()
    private var position = AVCaptureDevice.Position.back
    private var shotLook = Look.huji
    private var shotGrain: CGFloat = 0

    func start() {
        AVCaptureDevice.requestAccess(for: .video) { granted in
            guard granted else {
                DispatchQueue.main.async { self.message = "Allow camera access in Settings" }
                return
            }
            self.queue.async {
                self.configure()
                if !self.session.isRunning { self.session.startRunning() }
            }
        }
    }

    func flip() {
        queue.async {
            self.position = self.position == .back ? .front : .back
            self.configure()
        }
    }

    private func configure() {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        session.inputs.forEach { session.removeInput($0) }
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
              let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else { return }
        session.addInput(input)
        if !session.outputs.contains(video), session.canAddOutput(video) {
            video.setSampleBufferDelegate(self, queue: frames)
            session.addOutput(video)
        }
        if !session.outputs.contains(photo), session.canAddOutput(photo) { session.addOutput(photo) }
        for output in [video, photo] as [AVCaptureOutput] {
            guard let link = output.connection(with: .video) else { continue }
            if link.isVideoOrientationSupported { link.videoOrientation = .portrait }
            if link.isVideoMirroringSupported {
                link.automaticallyAdjustsVideoMirroring = false
                link.isVideoMirrored = position == .front
            }
        }
    }

    func shoot() {
        guard !developing, frame != nil else { return }
        developing = true
        message = nil
        shotLook = look
        shotGrain = CGFloat(grain)
        let wantsFlash = flash
        queue.async {
            let settings = AVCapturePhotoSettings()
            if wantsFlash && self.photo.supportedFlashModes.contains(.on) { settings.flashMode = .on }
            self.photo.capturePhoto(with: settings, delegate: self)
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixels = CMSampleBufferGetImageBuffer(buffer) else { return }
        let image = look.apply(CIImage(cvPixelBuffer: pixels), grain: CGFloat(grain))
        guard let cg = context.createCGImage(image, from: image.extent) else { return }
        DispatchQueue.main.async { self.frame = UIImage(cgImage: cg) }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto shot: AVCapturePhoto, error: Error?) {
        guard error == nil, let data = shot.fileDataRepresentation(),
              var image = CIImage(data: data, options: [.applyOrientationProperty: true]) else {
            return finish("Couldn't take the photo")
        }
        let scale = min(1, 2400 / max(image.extent.width, image.extent.height))
        image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        image = shotLook.apply(image, grain: shotGrain)
        if shotLook != .bw && Int.random(in: 0..<5) == 0 { image = lightLeak(on: image) }
        guard let cg = context.createCGImage(image, from: image.extent) else {
            return finish("Couldn't develop the photo")
        }
        let result = stamp(UIImage(cgImage: cg))
        DispatchQueue.main.async { Roll.shared.add(result) }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                return self.finish("Allow Photos access in Settings")
            }
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.creationRequestForAsset(from: result)
            }) { saved, _ in
                self.finish(saved ? nil : "Couldn't save the photo")
            }
        }
    }

    private func finish(_ text: String?) {
        DispatchQueue.main.async {
            self.message = text
            self.developing = false
        }
    }

    private func stamp(_ image: UIImage) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let dates = DateFormatter()
        dates.locale = Locale(identifier: "en_US_POSIX")
        dates.dateFormat = "’yy  M  d"
        let size = image.size
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(at: .zero)
            let glow = NSShadow()
            glow.shadowColor = UIColor.red
            glow.shadowBlurRadius = size.width / 150
            let text = NSAttributedString(string: dates.string(from: Date()), attributes: [
                .font: UIFont.monospacedDigitSystemFont(ofSize: size.width / 24, weight: .bold),
                .foregroundColor: UIColor(red: 1, green: 0.55, blue: 0.1, alpha: 1),
                .shadow: glow])
            let box = text.size()
            text.draw(at: CGPoint(x: size.width * 0.93 - box.width, y: size.height * 0.94 - box.height))
        }
    }
}
