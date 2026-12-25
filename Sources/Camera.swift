import AVFoundation
import CoreImage
import Photos
import UIKit

enum Look: String, CaseIterable, Identifiable {
    case huji = "Classic", kod = "Warm", bw = "B&W", cool = "Cool", faded = "Faded"
    var id: String { rawValue }

    func apply(_ input: CIImage, grain: CGFloat, light: CGFloat) -> CIImage {
        let box = input.extent
        var image = input.applyingFilter("CIExposureAdjust", parameters: ["inputEV": light])
        switch self {
        case .huji: image = image.applyingFilter("CIColorCubeWithColorSpace", parameters: [
            "inputCubeDimension": 32, "inputCubeData": Look.classicCube,
            "inputColorSpace": CGColorSpace(name: CGColorSpace.sRGB)!])
        case .kod: image = tint(colour(image, 1.02, 1), 1.05, 1.01, 0.95)
        case .bw: image = colour(image.applyingFilter("CIPhotoEffectNoir"), 0, 1)
        case .cool: image = tint(colour(image, 1.1, 1), 0.9, 1, 1.14)
        case .faded: image = image.applyingFilter("CIPhotoEffectFade")
        }
        // hard, crunchy detail like a cheap compact
        image = image.clampedToExtent()
            .applyingFilter("CIUnsharpMask", parameters: ["inputRadius": box.width / 600, "inputIntensity": 0.9])
            .cropped(to: box)
        image = smear(image)
        if self != .bw { image = fringe(image) }
        image = image.applyingFilter("CIVignette", parameters: ["inputIntensity": 0.4, "inputRadius": 1.7]).cropped(to: box)
        return grain > 0 ? addGrain(image, grain) : image
    }

    /// Classic colour table, fitted in sRGB to side-by-side Huji shots
    private static let classicCube: Data = {
        let input: [Float] = [0, 40, 64, 90, 110, 150, 200, 255]
        let curves: [[Float]] = [[2, 28, 36, 56, 96, 150, 196, 248],
                                 [2, 25, 35, 59, 92, 135, 181, 245],
                                 [0, 19, 38, 71, 116, 171, 210, 249]]
        func curve(_ v: Float, _ channel: Int) -> Float {
            let i = max(1, input.firstIndex(where: { $0 >= v }) ?? 7)
            let t = (v - input[i - 1]) / (input[i] - input[i - 1])
            return curves[channel][i - 1] + t * (curves[channel][i] - curves[channel][i - 1])
        }
        var cube: [Float] = []
        cube.reserveCapacity(32 * 32 * 32 * 4)
        for blue in 0..<32 {
            for green in 0..<32 {
                for red in 0..<32 {
                    let rgb: [Float] = [Float(red), Float(green), Float(blue)].map { $0 * 255 / 31 }
                    let grey: Float = 0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2]
                    var out: [Float] = [0, 0, 0]
                    for c in 0..<3 {
                        let boosted: Float = grey + (rgb[c] - grey) * 1.1
                        out[c] = curve(min(255, max(0, boosted)), c)
                    }
                    // deepen strong blues
                    let excess: Float = max(0, min(1, (out[2] - max(out[0], out[1])) / max(out[2], 1)))
                    out[0] *= 1 - 0.8 * excess
                    out[1] *= 1 - 0.5 * excess
                    // cross-colour mix, faded out near black
                    let lift: Float = min(1, grey / 60)
                    let r: Float = 0.943 * out[0] - 0.054 * out[1] + 0.093 * out[2] + 5.4 * lift
                    let g: Float = -0.05 * out[0] + 0.874 * out[1] + 0.084 * out[2] + 10.5 * lift
                    let b: Float = -0.077 * out[0] - 0.032 * out[1] + 1.088 * out[2] + 3.8 * lift
                    cube += [min(1, max(0, r / 255)), min(1, max(0, g / 255)), min(1, max(0, b / 255)), 1]
                }
            }
        }
        return cube.withUnsafeBufferPointer { Data(buffer: $0) }
    }()

    private func colour(_ image: CIImage, _ saturation: Double, _ contrast: Double) -> CIImage {
        image.applyingFilter("CIColorControls", parameters: ["inputSaturation": saturation, "inputContrast": contrast])
    }

    private func tint(_ image: CIImage, _ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CIImage {
        image.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: r, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: g, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: b, w: 0)])
    }

    /// Sharp in the middle, streaked towards the edges
    private func smear(_ image: CIImage) -> CIImage {
        let box = image.extent
        let centre = CIVector(x: box.midX, y: box.midY)
        let streaked = image.clampedToExtent()
            .applyingFilter("CIZoomBlur", parameters: ["inputCenter": centre, "inputAmount": box.width / 180])
            .cropped(to: box)
        guard let mask = CIFilter(name: "CIRadialGradient", parameters: [
            "inputCenter": centre, "inputRadius0": box.width * 0.42, "inputRadius1": box.width * 0.85,
            "inputColor0": CIColor.black, "inputColor1": CIColor.white])?.outputImage else { return image }
        return streaked.applyingFilter("CIBlendWithMask", parameters: [
            "inputBackgroundImage": image, "inputMaskImage": mask.cropped(to: box)]).cropped(to: box)
    }

    /// The red and blue edges a cheap lens leaves
    private func fringe(_ image: CIImage) -> CIImage {
        let box = image.extent
        func channel(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ scale: CGFloat) -> CIImage {
            let grow = CGAffineTransform(translationX: box.midX, y: box.midY)
                .scaledBy(x: scale, y: scale).translatedBy(x: -box.midX, y: -box.midY)
            // a slight sideways slip as well, so edges split even near the middle
            let slip = (scale - 1) * box.width / 8
            return tint(image.clampedToExtent().transformed(by: grow.concatenating(CGAffineTransform(translationX: slip, y: 0))), r, g, b)
                .cropped(to: box)
        }
        return channel(1, 0, 0, 1.011)
            .applyingFilter("CIMaximumCompositing", parameters: ["inputBackgroundImage": channel(0, 1, 0, 1.0055)])
            .applyingFilter("CIMaximumCompositing", parameters: ["inputBackgroundImage": channel(0, 0, 1, 1)])
    }

    private func addGrain(_ image: CIImage, _ amount: CGFloat) -> CIImage {
        guard let random = CIFilter(name: "CIRandomGenerator")?.outputImage else { return image }
        let box = image.extent
        let size = max(1, box.width / 1200)
        let strength = amount * 0.16
        let channel = CIVector(x: strength, y: 0, z: 0, w: 0)
        let base = 0.5 - strength / 2
        let noise = random
            .transformed(by: CGAffineTransform(translationX: .random(in: -500...0), y: .random(in: -500...0)))
            .transformed(by: CGAffineTransform(scaleX: size, y: size))
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": channel, "inputGVector": channel, "inputBVector": channel,
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBiasVector": CIVector(x: base, y: base, z: base, w: 1)])
            .cropped(to: box)
        return noise.applyingFilter("CISoftLightBlendMode", parameters: ["inputBackgroundImage": image]).cropped(to: box)
    }
}

/// A random burn like an old roll: a wide glow or a thin streak, from any edge
func makeLeak(_ box: CGRect) -> CIImage? {
    var x = CGFloat.random(in: box.minX...box.maxX)
    var y = CGFloat.random(in: box.minY...box.maxY)
    let side = Bool.random()
    if side { x = Bool.random() ? box.minX : box.maxX } else { y = Bool.random() ? box.minY : box.maxY }
    let pink = Int.random(in: 0..<3) == 0
    let thin: CGFloat = Bool.random() ? 0.25 : 1
    let radius: CGFloat = box.width * CGFloat.random(in: 0.2...0.85)
    let green: CGFloat = pink ? 0.65 : CGFloat.random(in: 0.2...0.45)
    let blue: CGFloat = pink ? 0.8 : 0.03
    let alpha: CGFloat = CGFloat.random(in: 0.55...0.95)
    let glow = CIFilter(name: "CIRadialGradient", parameters: [
        "inputCenter": CIVector(x: 0, y: 0), "inputRadius0": 0,
        "inputRadius1": radius,
        "inputColor0": CIColor(red: 1, green: green, blue: blue, alpha: alpha),
        "inputColor1": CIColor(red: 0, green: 0, blue: 0, alpha: 0)])?.outputImage
    return glow?.transformed(by: CGAffineTransform(scaleX: side ? thin : 1.4, y: side ? 1.4 : thin))
        .transformed(by: CGAffineTransform(translationX: x, y: y)).cropped(to: box)
}

func burn(_ leak: CIImage?, onto image: CIImage) -> CIImage {
    guard let leak else { return image }
    return leak.applyingFilter("CIScreenBlendMode", parameters: ["inputBackgroundImage": image]).cropped(to: image.extent)
}

func dateStamp(_ size: CGSize, _ choice: String) -> CIImage? {
    guard choice != "off" else { return nil }
    let dates = DateFormatter()
    dates.locale = Locale(identifier: "en_US_POSIX")
    dates.dateFormat = choice == "98" ? "MM dd ''98" : "MM dd ''yy"
    let text = dates.string(from: Date())
    let w = size.width / 60, h = w * 1.8, gap = w * 0.55
    // which of the seven LCD bars each digit lights: top, top right, bottom right, bottom, bottom left, top left, middle
    let digits: [Character: String] = ["0": "abcdef", "1": "bc", "2": "abged", "3": "abgcd", "4": "fgbc",
                                       "5": "afgcd", "6": "afgedc", "7": "abc", "8": "abcdefg", "9": "abfgcd"]
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = false
    let drawn = UIGraphicsImageRenderer(size: size, format: format).image { renderer in
        let pen = renderer.cgContext
        pen.setStrokeColor(UIColor(red: 1, green: 0.5, blue: 0.12, alpha: 1).cgColor)
        pen.setLineWidth(w * 0.17)
        pen.setLineCap(.round)
        pen.setShadow(offset: .zero, blur: w * 0.45, color: UIColor.red.cgColor)
        var x = size.width * 0.91 - CGFloat(text.count) * (w + gap)
        let y = size.height * 0.92 - h
        func line(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) {
            pen.move(to: CGPoint(x: x + x1 * w, y: y + y1 * h))
            pen.addLine(to: CGPoint(x: x + x2 * w, y: y + y2 * h))
        }
        for character in text {
            if character == "'" { line(0.75, 0, 0.6, 0.22) }
            for bar in digits[character] ?? "" {
                switch bar {
                case "a": line(0.12, 0, 0.88, 0)
                case "b": line(1, 0.07, 1, 0.43)
                case "c": line(1, 0.57, 1, 0.93)
                case "d": line(0.12, 1, 0.88, 1)
                case "e": line(0, 0.57, 0, 0.93)
                case "f": line(0, 0.07, 0, 0.43)
                default: line(0.12, 0.5, 0.88, 0.5)
                }
            }
            x += w + gap
        }
        pen.strokePath()
    }
    return CIImage(image: drawn)
}

/// Writes filtered frames and microphone sound to a .mov
final class Recorder {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mov")
    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput
    private var audio: AVAssetWriterInput?
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor

    init?(size: CGSize, start: CMTime, sound: Bool) {
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mov) else { return nil }
        self.writer = writer
        let width = Int(size.width) / 2 * 2, height = Int(size.height) / 2 * 2
        video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height])
        video.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height])
        writer.add(video)
        if sound {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100,
                AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64000])
            input.expectsMediaDataInRealTime = true
            writer.add(input)
            audio = input
        }
        guard writer.startWriting() else { return nil }
        writer.startSession(atSourceTime: start)
    }

    func add(_ image: CIImage, at time: CMTime, using context: CIContext) {
        guard video.isReadyForMoreMediaData, let pool = adaptor.pixelBufferPool else { return }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        guard let buffer else { return }
        context.render(image, to: buffer)
        adaptor.append(buffer, withPresentationTime: time)
    }

    func add(sound: CMSampleBuffer) {
        if let audio, audio.isReadyForMoreMediaData { audio.append(sound) }
    }

    func finish(_ done: @escaping (Bool) -> Void) {
        video.markAsFinished()
        audio?.markAsFinished()
        writer.finishWriting { done(self.writer.status == .completed) }
    }
}

final class Camera: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    static let defaultLight = 0.2
    static let defaultGrain = 0.25
    @Published var frame: UIImage?
    @Published var look = Look.huji
    @Published var flash = false
    @Published var developing = false
    @Published var recording = false
    @Published var videoMode = false
    @Published var message: String?
    @Published var zoom: CGFloat = 1
    @Published var zooms: [CGFloat] = [1, 2, 4]
    @Published var grain = UserDefaults.standard.object(forKey: "grain") as? Double ?? Camera.defaultGrain {
        didSet { UserDefaults.standard.set(grain, forKey: "grain") }
    }
    @Published var light = UserDefaults.standard.object(forKey: "light3") as? Double ?? Camera.defaultLight {
        didSet { UserDefaults.standard.set(light, forKey: "light3") }
    }
    @Published var date = UserDefaults.standard.string(forKey: "date") ?? "today" {
        didSet { UserDefaults.standard.set(date, forKey: "date") }
    }

    private let session = AVCaptureSession()
    private let video = AVCaptureVideoDataOutput()
    private let audio = AVCaptureAudioDataOutput()
    private let photo = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "camera.session")
    private let frames = DispatchQueue(label: "camera.frames")
    private let context = CIContext()
    private var position = AVCaptureDevice.Position.back
    private var device: AVCaptureDevice?
    private var base: CGFloat = 1
    private var mic: AVCaptureDeviceInput?
    private var shot = (look: Look.huji, grain: CGFloat(0), light: CGFloat(0), date: "today")
    private var wantsVideo = false
    private var recorder: Recorder?
    private var leak: CIImage?
    private var stamp: CIImage?

    func start() {
        AVCaptureDevice.requestAccess(for: .video) { granted in
            guard granted else { return self.show("Allow camera access in Settings") }
            self.queue.async {
                if self.device == nil { self.configure() }
                if !self.session.isRunning { self.session.startRunning() }
            }
        }
    }

    func flip() {
        guard !recording else { return }
        queue.async {
            self.position = self.position == .back ? .front : .back
            self.configure()
        }
    }

    private func configure() {
        session.beginConfiguration()
        defer {
            session.commitConfiguration()
            apply(zoom: 1)
        }
        session.sessionPreset = .photo
        for case let input as AVCaptureDeviceInput in session.inputs where input.device.hasMediaType(.video) {
            session.removeInput(input)
        }
        let wide = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position)
        let dual = position == .back ? AVCaptureDevice.default(.builtInDualWideCamera, for: .video, position: .back) : nil
        guard let found = dual ?? wide, let input = try? AVCaptureDeviceInput(device: found), session.canAddInput(input) else { return }
        session.addInput(input)
        device = found
        base = dual?.virtualDeviceSwitchOverVideoZoomFactors.first.map { CGFloat($0.doubleValue) } ?? 1
        let steps: [CGFloat] = dual == nil ? [1, 2, 4] : [0.5, 1, 2, 4]
        DispatchQueue.main.async { self.zooms = steps }
        if found.isLowLightBoostSupported, (try? found.lockForConfiguration()) != nil {
            found.automaticallyEnablesLowLightBoostWhenAvailable = true
            found.unlockForConfiguration()
        }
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

    func setZoom(_ value: CGFloat) {
        queue.async { self.apply(zoom: value) }
    }

    private func apply(zoom value: CGFloat) {
        guard let device, (try? device.lockForConfiguration()) != nil else { return }
        let factor = min(max(value * base, device.minAvailableVideoZoomFactor), min(device.maxAvailableVideoZoomFactor, 8 * base))
        device.videoZoomFactor = factor
        device.unlockForConfiguration()
        let shown = factor / base
        DispatchQueue.main.async { self.zoom = shown }
    }

    func setVideo(_ on: Bool) {
        guard !recording else { return }
        videoMode = on
        // Asking for the microphone without this entry would close the app
        guard Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil else {
            if on { message = "No sound: microphone line missing from the build" }
            return
        }
        if on {
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                if granted { self.queue.async { self.addMic() } }
            }
        } else {
            queue.async {
                if let mic = self.mic { self.session.removeInput(mic) }
                self.session.removeOutput(self.audio)
                self.mic = nil
            }
        }
    }

    private func addMic() {
        guard mic == nil, let device = AVCaptureDevice.default(for: .audio),
              let input = try? AVCaptureDeviceInput(device: device) else { return }
        session.beginConfiguration()
        if session.canAddInput(input), session.canAddOutput(audio) {
            session.addInput(input)
            audio.setSampleBufferDelegate(self, queue: frames)
            session.addOutput(audio)
            mic = input
        }
        session.commitConfiguration()
    }

    private func torch(_ on: Bool) {
        queue.async {
            guard let device = self.device, device.hasTorch, (try? device.lockForConfiguration()) != nil else { return }
            device.torchMode = on ? .on : .off
            device.unlockForConfiguration()
        }
    }

    func shutter() {
        message = nil
        if !videoMode { return shoot() }
        if recording { return stopRecording() }
        recording = true
        if flash { torch(true) }
        frames.async { self.wantsVideo = true }
    }

    func stopRecording() {
        guard recording else { return }
        recording = false
        torch(false)
        frames.async {
            self.wantsVideo = false
            guard let recorder = self.recorder else { return }
            self.recorder = nil
            recorder.finish { done in
                guard done else { return self.show("Couldn't save the video") }
                DispatchQueue.main.async {
                    let kept = Roll.shared.add(video: recorder.url)
                    self.save { PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: kept) }
                }
            }
        }
    }

    private func shoot() {
        guard !developing, frame != nil else { return }
        developing = true
        shot = (look, CGFloat(grain), CGFloat(light), date)
        let wantsFlash = flash
        queue.async {
            let settings = AVCapturePhotoSettings()
            if wantsFlash && self.photo.supportedFlashModes.contains(.on) { settings.flashMode = .on }
            self.photo.capturePhoto(with: settings, delegate: self)
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === audio {
            recorder?.add(sound: buffer)
            return
        }
        guard let pixels = CMSampleBufferGetImageBuffer(buffer) else { return }
        var image = look.apply(CIImage(cvPixelBuffer: pixels), grain: CGFloat(grain), light: CGFloat(light))
        if wantsVideo {
            let time = CMSampleBufferGetPresentationTimeStamp(buffer)
            if recorder == nil {
                recorder = Recorder(size: image.extent.size, start: time, sound: mic != nil)
                leak = look != .bw && Int.random(in: 0..<3) == 0 ? makeLeak(image.extent) : nil
                stamp = dateStamp(image.extent.size, date)
            }
            image = burn(leak, onto: image)
            if let stamp { image = stamp.composited(over: image).cropped(to: image.extent) }
            recorder?.add(image, at: time, using: context)
        }
        guard let cg = context.createCGImage(image, from: image.extent) else { return }
        DispatchQueue.main.async { self.frame = UIImage(cgImage: cg) }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto capture: AVCapturePhoto, error: Error?) {
        guard error == nil, let data = capture.fileDataRepresentation(),
              var image = CIImage(data: data, options: [.applyOrientationProperty: true]) else {
            return show("Couldn't take the photo")
        }
        let scale = min(1, 3000 / max(image.extent.width, image.extent.height))
        image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        image = shot.look.apply(image, grain: shot.grain, light: shot.light)
        if shot.look != .bw && Int.random(in: 0..<3) == 0 { image = burn(makeLeak(image.extent), onto: image) }
        if let stamp = dateStamp(image.extent.size, shot.date) { image = stamp.composited(over: image).cropped(to: image.extent) }
        guard let cg = context.createCGImage(image, from: image.extent) else { return show("Couldn't develop the photo") }
        let result = UIImage(cgImage: cg)
        DispatchQueue.main.async {
            Roll.shared.add(result)
            self.save { PHAssetChangeRequest.creationRequestForAsset(from: result) }
        }
    }

    private func save(_ change: @escaping () -> Void) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else { return self.show("Allow Photos access in Settings") }
            PHPhotoLibrary.shared().performChanges(change) { saved, _ in
                self.show(saved ? nil : "Couldn't save to Photos")
            }
        }
    }

    private func show(_ text: String?) {
        DispatchQueue.main.async {
            self.message = text
            self.developing = false
        }
    }
}
