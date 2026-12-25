import SwiftUI

@main
struct RetroCamApp: App {
    var body: some Scene {
        WindowGroup { CameraScreen() }
    }
}

func hex(_ h: Int) -> Color { Color(red: Double(h >> 16) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255) }

/// Colours taken from the iPod app's themes, plus the original yellow
struct Theme {
    let name: String
    let bg: Color
    let fg: Color
    let accent: Color
    var light = false
}

let themes = [
    Theme(name: "Original", bg: .black, fg: .white, accent: hex(0xFFC729)),
    Theme(name: "Classic", bg: .white, fg: .black, accent: hex(0x1E6FE0), light: true),
    Theme(name: "Retro Green", bg: hex(0xBFD1A0), fg: hex(0x172410), accent: hex(0x344A22), light: true),
    Theme(name: "Midnight", bg: hex(0x0B1030), fg: hex(0xDCE4FF), accent: hex(0x7A5CFF)),
    Theme(name: "Rose", bg: hex(0xFFF0F4), fg: hex(0x4A1526), accent: hex(0xD6336C), light: true),
    Theme(name: "Amber", bg: .black, fg: hex(0xFFB000), accent: hex(0x8A5A00)),
    Theme(name: "Neon", bg: hex(0x0A0014), fg: hex(0x7DF9FF), accent: hex(0xC0178C)),
    Theme(name: "Espresso", bg: hex(0x261C17), fg: hex(0xF2E6DA), accent: hex(0x9A6A48))
]

struct CameraScreen: View {
    @StateObject private var camera = Camera()
    @ObservedObject private var roll = Roll.shared
    @AppStorage("theme") private var chosen = 0
    @State private var showGallery = false
    @State private var showSettings = false
    @State private var pinchStart: CGFloat?
    private var theme: Theme { themes[min(chosen, themes.count - 1)] }

    var body: some View {
        ZStack {
            theme.bg.ignoresSafeArea()
            VStack(spacing: 14) {
                HStack {
                    icon(camera.flash ? "bolt.fill" : "bolt.slash.fill", "Flash") { camera.flash.toggle() }
                    icon("gearshape.fill", "Settings") { showSettings.toggle() }
                    Spacer()
                    Text("RetroCam").font(.system(size: 22, weight: .heavy, design: .rounded))
                    Spacer()
                    Color.clear.frame(width: 44, height: 44)
                    icon("arrow.triangle.2.circlepath", "Flip camera") { camera.flip() }
                }
                viewfinder
                chips(Look.allCases.map { $0.rawValue }, selected: camera.look.rawValue) { name in
                    if let look = Look(rawValue: name), !camera.recording { camera.look = look }
                }
                chips(["Photo", "Video"], selected: camera.videoMode ? "Video" : "Photo") { camera.setVideo($0 == "Video") }
                HStack {
                    lastShot
                    Spacer()
                    Button { camera.shutter() } label: {
                        RoundedRectangle(cornerRadius: camera.recording ? 10 : 37)
                            .fill(camera.videoMode ? Color.red : theme.accent)
                            .frame(width: camera.recording ? 44 : 70, height: camera.recording ? 44 : 70)
                            .frame(width: 76, height: 76)
                            .overlay(Circle().stroke(theme.fg, lineWidth: 4).padding(-4))
                    }
                    .accessibilityLabel(camera.videoMode ? "Record" : "Take photo")
                    Spacer()
                    Color.clear.frame(width: 54, height: 54)
                }
                .padding(.horizontal, 20)
            }
            .padding(.horizontal, 16)
            .foregroundColor(theme.fg)
        }
        .preferredColorScheme(theme.light ? .light : .dark)
        .onAppear { camera.start() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            camera.stopRecording()
        }
        .sheet(isPresented: $showGallery) { Gallery() }
    }

    private var viewfinder: some View {
        Color(white: 0.1)
            .aspectRatio(3 / 4, contentMode: .fit)
            .overlay {
                if let frame = camera.frame { Image(uiImage: frame).resizable().scaledToFill() }
            }
            .overlay(alignment: .bottom) {
                VStack(spacing: 8) {
                    if let message = camera.message { Text(message).font(.footnote) }
                    HStack(spacing: 6) {
                        ForEach(camera.zooms, id: \.self) { step in
                            Button(step == 0.5 ? ".5×" : "\(Int(step))×") { camera.setZoom(step) }
                                .font(.footnote.bold())
                                .frame(width: 38, height: 34)
                                .background(Circle().fill(.black.opacity(abs(camera.zoom - step) < 0.05 ? 0.8 : 0.35)))
                        }
                    }
                }
                .foregroundColor(.white)
                .padding(8)
            }
            .overlay {
                if camera.developing {
                    ZStack {
                        Color.black.opacity(0.75)
                        Text("Developing…").foregroundColor(.white)
                    }
                }
            }
            .overlay(alignment: .top) {
                if showSettings { settings }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .gesture(MagnificationGesture()
                .onChanged { scale in
                    let start = pinchStart ?? camera.zoom
                    pinchStart = start
                    camera.setZoom(start * scale)
                }
                .onEnded { _ in pinchStart = nil })
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Grain").frame(width: 80, alignment: .leading)
                Slider(value: $camera.grain, in: 0...1)
            }
            HStack {
                Text("Brightness").frame(width: 80, alignment: .leading)
                Slider(value: $camera.light, in: 0...1.2)
            }
            Button {
                camera.light = Camera.defaultLight
                camera.grain = Camera.defaultGrain
            } label: {
                Label("Reset to default", systemImage: "arrow.counterclockwise")
                    .font(.footnote.bold())
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(.white))
            }
            Picker("Date", selection: $camera.date) {
                Text("Today").tag("today")
                Text("’98").tag("98")
                Text("No date").tag("off")
            }
            .pickerStyle(.segmented)
            Text("Theme: \(theme.name)")
            HStack {
                ForEach(themes.indices, id: \.self) { i in
                    Button { chosen = i } label: {
                        Circle().fill(themes[i].bg)
                            .overlay(Circle().fill(themes[i].accent).padding(7))
                            .overlay(Circle().stroke(.white, lineWidth: chosen == i ? 3 : 1))
                            .frame(width: 30, height: 30)
                    }
                    .accessibilityLabel(themes[i].name)
                }
            }
        }
        .font(.footnote)
        .tint(theme.accent)
        .foregroundColor(.white)
        .environment(\.colorScheme, .dark)
        .padding(12)
        .background(.black.opacity(0.7))
        .cornerRadius(12)
        .padding(10)
    }

    private var lastShot: some View {
        Button { showGallery = true } label: {
            Color.gray.opacity(0.3)
                .frame(width: 54, height: 54)
                .overlay {
                    if let last = roll.cover { Image(uiImage: last).resizable().scaledToFill() }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .disabled(camera.recording)
        .accessibilityLabel("View photos")
    }

    private func chips(_ names: [String], selected: String, pick: @escaping (String) -> Void) -> some View {
        HStack(spacing: 6) {
            ForEach(names, id: \.self) { name in
                Button(name) { pick(name) }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .foregroundColor(selected == name ? theme.bg : theme.fg)
                    .background(Capsule().fill(selected == name ? theme.fg : Color.clear))
            }
        }
    }

    private func icon(_ name: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.title3).frame(width: 44, height: 44)
        }
        .accessibilityLabel(label)
    }
}
