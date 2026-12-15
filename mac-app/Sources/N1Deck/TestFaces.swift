// A plain face on every key and strip screen, to prove the app can draw on the pad.
// The real deck faces replace this in the following tickets.
import AppKit
import DeckKit
import SwiftUI

enum TestFaces {
    @MainActor
    static func draw(on conn: PadConnection, log: (String) -> Void) {
        let p = conn.profile
        for i in 0..<p.keyCount {
            send(Face(label: "\(i + 1)", caption: "N1 app"), px: p.keyPx, log: log) { conn.setKeyImage(i, jpeg: $0) }
        }
        for i in 0..<p.stripCount {
            send(Face(label: ["V", "S", "E"][i % 3], caption: nil), px: p.stripPx, log: log) { conn.setStripImage(i, jpeg: $0) }
        }
    }

    @MainActor
    private static func send(_ face: Face, px: Int, log: (String) -> Void, write: (Data) -> Void) {
        let renderer = ImageRenderer(content: face.frame(width: CGFloat(px), height: CGFloat(px)))
        renderer.scale = 1
        guard let image = renderer.cgImage, let jpeg = FaceEncoder.padJPEG(image) else {
            log("could not render a test face")
            return
        }
        write(jpeg)
    }

    struct Face: View {
        let label: String
        let caption: String?
        var body: some View {
            ZStack {
                Color(red: 0.05, green: 0.055, blue: 0.063)
                VStack(spacing: 2) {
                    Text(label).font(.system(size: 34, weight: .semibold)).foregroundStyle(.white)
                    if let caption { Text(caption).font(.system(size: 12)).foregroundStyle(.gray) }
                }
            }
        }
    }
}
