import CoreText
import Flutter
import UIKit

public final class CantusPdfPlugin: NSObject, FlutterPlugin {
    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "cantus_pdf/outlines", binaryMessenger: registrar.messenger())
        registrar.addMethodCallDelegate(CantusPdfPlugin(), channel: channel)
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard call.method == "paths", let chars = call.arguments as? [String] else {
            result(FlutterMethodNotImplemented)
            return
        }
        let font = UIFont.systemFont(ofSize: 1000)
        DispatchQueue.global(qos: .userInitiated).async {
            let paths = chars.map { Self.outline($0, font) }
            DispatchQueue.main.async { result(paths) }
        }
    }

    // Core Text chooses the fallback font for each character, including
    // supplementary-plane characters. Coordinates use the PDF baseline.
    private static func outline(_ text: String, _ base: UIFont) -> String {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: base]))
        var path = ""
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let attributes = CTRunGetAttributes(run) as NSDictionary
            let font = attributes[kCTFontAttributeName] as! CTFont
            for i in 0..<CTRunGetGlyphCount(run) {
                var glyph: CGGlyph = 0
                var position = CGPoint.zero
                CTRunGetGlyphs(run, CFRangeMake(i, 1), &glyph)
                CTRunGetPositions(run, CFRangeMake(i, 1), &position)
                guard glyph != 0, let shape = CTFontCreatePathForGlyph(font, glyph, nil) else { continue }
                shape.applyWithBlock { element in
                    let e = element.pointee
                    func point(_ index: Int) -> String {
                        let p = e.points[index]
                        return " \(Int((p.x + position.x).rounded())) \(Int((p.y + position.y).rounded()))"
                    }
                    switch e.type {
                    case .moveToPoint: path += "M" + point(0)
                    case .addLineToPoint: path += "L" + point(0)
                    case .addQuadCurveToPoint: path += "Q" + point(0) + point(1)
                    case .addCurveToPoint: path += "C" + point(0) + point(1) + point(2)
                    case .closeSubpath: path += "Z"
                    @unknown default: break
                    }
                }
            }
        }
        return path
    }
}
