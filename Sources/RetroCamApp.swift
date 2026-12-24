import SwiftUI

@main
struct RetroCamApp: App {
    var body: some Scene { WindowGroup { ContentView() } }
}

struct ContentView: View {
    @StateObject private var cam = Camera()
    private let ink = Color(white: 0.2)

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(white: 0.88), Color(white: 0.62)], startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea()
            VStack(spacing: 16) {
                Color.black.aspectRatio(3/4, contentMode: .fit)
                    .overlay { if let f = cam.frame { Image(decorative: f, scale: 1).resizable().scaledToFill() } }
                    .overlay(alignment: .topLeading) { osd("\(cam.film.rawValue)  3M") }
                    .overlay(alignment: .topTrailing) { osd(cam.flash ? "⚡︎ ON" : "⚡︎ OFF") }
                    .overlay(alignment: .bottomTrailing) { osd(Date().formatted(date: .numeric, time: .omitted)) }
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .padding(10).background(.black, in: RoundedRectangle(cornerRadius: 12))
                Text(cam.message).font(.system(.caption, design: .monospaced)).foregroundStyle(ink)
                Picker("Film", selection: $cam.film) {
                    ForEach(Film.allCases) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
                HStack {
                    ForEach([("W 0.5×", 1.0), ("1×", 2.0), ("T 3×", 6.0)], id: \.0) { item in
                        Button(item.0) { cam.zoom(item.1) }
                    }
                }.buttonStyle(.bordered).tint(ink)
                HStack {
                    Button { cam.flash.toggle() } label: { Image(systemName: cam.flash ? "bolt.fill" : "bolt.slash") }
                    Spacer()
                    Button { cam.shoot() } label: {
                        Circle().fill(LinearGradient(colors: [.white, .gray], startPoint: .top, endPoint: .bottom)).frame(width: 74, height: 74)
                            .overlay(Circle().stroke(ink, lineWidth: 6))
                    }
                    Spacer()
                    Button { cam.flip() } label: { Image(systemName: "arrow.triangle.2.circlepath.camera") }
                }.font(.title).foregroundStyle(ink).padding(.horizontal, 30)
            }.padding()
        }
        .preferredColorScheme(.light)
        .onAppear { cam.start() }
    }

    private func osd(_ text: String) -> some View {
        Text(text).font(.system(.caption, design: .monospaced).bold())
            .foregroundStyle(.white).shadow(color: .black, radius: 1).padding(8)
    }
}
