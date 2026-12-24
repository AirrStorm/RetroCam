import SwiftUI

@main
struct RetroCamApp: App {
    var body: some Scene {
        WindowGroup { CameraScreen().preferredColorScheme(.dark) }
    }
}

struct CameraScreen: View {
    @StateObject private var camera = Camera()
    @ObservedObject private var roll = Roll.shared
    @State private var showGallery = false
    @State private var showGrain = false
    private let yellow = Color(red: 1, green: 0.78, blue: 0.16)

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 20) {
                HStack {
                    icon(camera.flash ? "bolt.fill" : "bolt.slash.fill", "Flash") { camera.flash.toggle() }
                    Spacer()
                    Text("RetroCam")
                        .font(.system(size: 24, weight: .black, design: .rounded).italic())
                        .foregroundColor(yellow)
                    Spacer()
                    icon("slider.horizontal.3", "Grain setting") { showGrain.toggle() }
                    icon("arrow.triangle.2.circlepath", "Flip camera") { camera.flip() }
                }
                viewfinder
                    .overlay(alignment: .top) {
                        if showGrain {
                            HStack {
                                Text("Grain")
                                Slider(value: $camera.grain, in: 0...1).tint(yellow)
                            }
                            .padding(12)
                            .background(.black.opacity(0.6))
                            .cornerRadius(12)
                            .padding(10)
                        }
                    }
                HStack(spacing: 6) {
                    ForEach(Look.allCases) { look in
                        Button(look.rawValue) { camera.look = look }
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .foregroundColor(camera.look == look ? .black : .white)
                            .background(Capsule().fill(camera.look == look ? yellow : Color.clear))
                    }
                }
                HStack {
                    lastShot
                    Spacer()
                    Button { camera.shoot() } label: {
                        Circle().fill(yellow).frame(width: 74, height: 74)
                            .overlay(Circle().stroke(Color.white, lineWidth: 4).padding(-7))
                    }
                    .accessibilityLabel("Take photo")
                    .disabled(camera.developing)
                    Spacer()
                    Color.clear.frame(width: 54, height: 54)
                }
                .padding(.horizontal, 20)
            }
            .padding(.horizontal, 16)
        }
        .onAppear { camera.start() }
        .sheet(isPresented: $showGallery) { Gallery() }
    }

    private var viewfinder: some View {
        Color(white: 0.1)
            .aspectRatio(3 / 4, contentMode: .fit)
            .overlay {
                if let frame = camera.frame {
                    Image(uiImage: frame).resizable().scaledToFill()
                }
            }
            .overlay {
                if camera.developing {
                    ZStack {
                        Color.black.opacity(0.75)
                        Text("Developing…").foregroundColor(yellow)
                    }
                }
            }
            .overlay(alignment: .bottom) {
                if let message = camera.message {
                    Text(message).font(.footnote).padding(8).background(.black.opacity(0.7))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private var lastShot: some View {
        Button { showGallery = true } label: {
            Color(white: 0.15)
                .frame(width: 54, height: 54)
                .overlay {
                    if let last = roll.cover {
                        Image(uiImage: last).resizable().scaledToFill()
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .accessibilityLabel("View photos")
    }

    private func icon(_ name: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.title3).foregroundColor(.white).frame(width: 44, height: 44)
        }
        .accessibilityLabel(label)
    }
}
