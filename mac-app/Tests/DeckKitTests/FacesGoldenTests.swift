// The Swift faces must draw exactly the SVG the Node deck draws. Fixtures come from
// tools/make-face-fixtures.sh; regenerate them if src/render.js changes.
import XCTest
@testable import DeckKit

final class FacesGoldenTests: XCTestCase {
    func load(_ theme: String) -> (now: Date, cases: [[String: Any]]) {
        let url = Bundle.module.url(forResource: "faces-\(theme)", withExtension: "json", subdirectory: "Fixtures")!
        let obj = try! JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        let now = Date(timeIntervalSince1970: (obj["now"] as! Double) / 1000)
        return (now, obj["cases"] as! [[String: Any]])
    }

    func draw(_ c: [String: Any], faces: Faces, now: Date) -> String {
        let a = c["args"] as? [String: Any]
        let s = { (k: String) in a?[k] as? String ?? "" }
        let i = { (k: String) in a?[k] as? Int ?? 0 }
        let b = { (k: String) in a?[k] as? Bool ?? false }
        switch c["face"] as! String {
        case "command":
            return faces.command(s("name"), label: s("label"), accent: a?["accent"] as? String,
                                 badge: a?["badge"] as? String, dim: b("dim"), size: 96)
        case "slot":
            guard a != nil else { return faces.slot(nil, tick: 0, now: now, size: 96) }
            let info = SlotInfo(state: SessionState(rawValue: s("state"))!, title: s("title"), project: s("project"),
                                since: now.addingTimeInterval(-Double(i("ageMs")) / 1000), index: i("index"))
            return faces.slot(info, tick: i("tick"), now: now, size: 96)
        case "effort": return faces.effort(s("level"), pending: b("pending"), tick: i("tick"), size: 96)
        case "page": return faces.page(i("page"), pages: i("pages"), overflow: i("overflow"), size: 96)
        case "project":
            return faces.project(s("name"), index: i("index"), total: i("total"), needsHere: i("needsHere"),
                                 needsElsewhere: i("needsElsewhere"), size: 96)
        case "model": return faces.model(s("model"), pending: b("pending"), size: 96)
        case "strip":
            return faces.strip(s("action"), level: s("level"), pending: b("pending"), listening: b("listening"), tick: i("tick"), size: 96)
        case "blank": return faces.blank(size: 96)
        default: XCTFail("unknown face \(c["face"]!)"); return ""
        }
    }

    func check(_ theme: String, dark: Bool) {
        let (now, cases) = load(theme)
        XCTAssertGreaterThan(cases.count, 90)
        for c in cases {
            let got = draw(c, faces: Faces(dark: dark), now: now)
            XCTAssertEqual(got, c["svg"] as! String, "\(theme) \(c["face"]!) \(c["args"] ?? "nil")")
        }
    }

    func testLightFacesMatchNode() { check("light", dark: false) }
    func testDarkFacesMatchNode() { check("dark", dark: true) }

    func testFacesRasterizeAtPadSize() throws {
        let svg = Faces(dark: true).command("approve", label: "Approve", size: 96)
        let image = try XCTUnwrap(FaceRasterizer.image(svg, px: 96))
        XCTAssertEqual(image.width, 96)
        XCTAssertEqual(image.height, 96)
        XCTAssertLessThanOrEqual(try XCTUnwrap(FaceRasterizer.jpeg(svg, px: 96, quarterTurns: 1)).count, PadProtocol.maxJPEG)
    }
}
