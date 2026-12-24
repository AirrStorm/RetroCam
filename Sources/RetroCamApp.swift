import SwiftUI

@main
struct RetroCamApp: App {
    var body: some Scene { WindowGroup { ContentView() } }
}

struct ContentView: View {
    @StateObject private var cam = Camera()
    private let cream = Color(red: 0.91, green: 0.87, blue: 0.77)

    var body: some View {
        ZStack {
            Color(white: 0.09).ignoresSafeArea()
            VStack(spacing: 16) {
                Color.black.aspectRatio(3/4, contentMode: .fit)
                    .overlay { if let f = cam.frame { Image(decorative: f, scale: 1).resizable().scaledToFill() } }
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(cream, lineWidth: 5))
                Text(cam.message).font(.system(.caption, design: .monospaced)).foregroundStyle(cream)
                Picker("Film", selection: $cam.film) {
                    ForEach(Film.allCases) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
                HStack {
                    ForEach([("0.5×", 1.0), ("1×", 2.0), ("3×", 6.0)], id: \.0) { item in
                        Button(item.0) { cam.zoom(item.1) }
                    }
                }.buttonStyle(.bordered).tint(cream)
                HStack {
                    Button { cam.flash.toggle() } label: { Image(systemName: cam.flash ? "bolt.fill" : "bolt.slash") }
                    Spacer()
                    Button { cam.shoot() } label: {
                        Circle().fill(.red).frame(width: 74, height: 74)
                            .overlay(Circle().stroke(cream, lineWidth: 6))
                    }
                    Spacer()
                    Button { cam.flip() } label: { Image(systemName: "arrow.triangle.2.circlepath.camera") }
                }.font(.title).foregroundStyle(cream).padding(.horizontal, 30)
            }.padding()
        }
        .preferredColorScheme(.dark)
        .onAppear { cam.start() }
    }
}
