import AVKit
import SwiftUI
import UIKit

/// Photos taken in the app, kept in its own folder, newest first
final class Roll: ObservableObject {
    static let shared = Roll()
    @Published private(set) var shots: [URL] = []
    @Published private(set) var cover: UIImage?
    private let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]

    private init() { reload() }

    func add(_ image: UIImage) {
        let name = "shot-\(Int(Date().timeIntervalSince1970 * 1000)).jpg"
        try? image.jpegData(compressionQuality: 0.92)?.write(to: folder.appendingPathComponent(name))
        reload()
    }

    func add(video: URL) -> URL {
        let name = "shot-\(Int(Date().timeIntervalSince1970 * 1000)).mov"
        let kept = folder.appendingPathComponent(name)
        try? FileManager.default.moveItem(at: video, to: kept)
        reload()
        return kept
    }

    func delete(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
        reload()
    }

    private func reload() {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        shots = files.filter { ["jpg", "mov"].contains($0.pathExtension) }.sorted { $0.lastPathComponent > $1.lastPathComponent }
        cover = shots.first.flatMap { small($0) }
    }

    func small(_ url: URL) -> UIImage? {
        if url.pathExtension == "mov" {
            let maker = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            maker.appliesPreferredTrackTransform = true
            maker.maximumSize = CGSize(width: 400, height: 400)
            return (try? maker.copyCGImage(at: .zero, actualTime: nil)).map { UIImage(cgImage: $0) }
        }
        return UIImage(contentsOfFile: url.path)?.preparingThumbnail(of: CGSize(width: 300, height: 400))
    }
}

struct Gallery: View {
    @ObservedObject private var roll = Roll.shared
    @Environment(\.dismiss) private var dismiss
    @State private var open: URL?
    @State private var confirming = false

    var body: some View {
        VStack {
            HStack {
                Button(open == nil ? "Close" : "Back") {
                    if open == nil { dismiss() } else { open = nil }
                }
                Spacer()
                if open != nil {
                    Button("Delete", role: .destructive) { confirming = true }
                }
            }
            .padding()
            if open != nil {
                TabView(selection: $open) {
                    ForEach(roll.shots, id: \.self) { url in
                        Group {
                            if url.pathExtension == "mov" {
                                Clip(url: url)
                            } else if let image = UIImage(contentsOfFile: url.path) {
                                Image(uiImage: image).resizable().scaledToFit()
                            }
                        }
                        .tag(Optional(url))
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            } else if roll.shots.isEmpty {
                Spacer()
                Text("No photos yet. Take one!")
                Spacer()
            } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 3), spacing: 3) {
                        ForEach(roll.shots, id: \.self) { url in
                            Button { open = url } label: { Thumb(url: url) }
                        }
                    }
                }
            }
        }
        .confirmationDialog("Delete this from RetroCam?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let url = open {
                    open = nil
                    roll.delete(url)
                }
            }
        }
    }
}

struct Thumb: View {
    let url: URL
    @State private var image: UIImage?

    var body: some View {
        Color(white: 0.15)
            .aspectRatio(3 / 4, contentMode: .fit)
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFill() }
            }
            .overlay {
                if url.pathExtension == "mov" { Image(systemName: "play.fill").foregroundColor(.white) }
            }
            .clipped()
            .contentShape(Rectangle())
            .onAppear { image = Roll.shared.small(url) }
    }
}

struct Clip: View {
    let url: URL
    @State private var player: AVPlayer?

    var body: some View {
        VideoPlayer(player: player)
            .onAppear { player = AVPlayer(url: url) }
            .onDisappear { player?.pause() }
    }
}
