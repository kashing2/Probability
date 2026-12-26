import StrikeCore
import UIKit

/// Printable identification cards: one A4 page per player and side.
@MainActor
enum MarkerCardPDF {
    private static let page = CGRect(x: 0, y: 0, width: 595, height: 842)
    private static let codeSize: CGFloat = 440

    /// Writes the PDF to a temporary file for printing or sharing.
    static func write(set: MarkerSetID, players: ClosedRange<UInt8>) throws -> URL {
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: "STRIKE AR player cards \(set.rawValue)"]
        let data = UIGraphicsPDFRenderer(bounds: page, format: format).pdfData { context in
            for number in players {
                for side in MarkerSide.allCases {
                    context.beginPage()
                    draw(MarkerPayload(set: set, player: PlayerID(number), side: side), in: context.cgContext)
                }
            }
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("STRIKE-AR-cards-\(set.rawValue).pdf")
        try data.write(to: url, options: .atomic)
        return url
    }

    private static func draw(_ payload: MarkerPayload, in context: CGContext) {
        text("PLAYER \(payload.player.rawValue)", size: 74, weight: .black, y: 48)
        text(payload.side.displayName, size: 26, weight: .bold, y: 134)
        if let code = QRCode.modules(payload.string) {
            // Flat black on white with a four-module quiet zone, from the PDF's own white page.
            let rect = CGRect(x: page.midX - codeSize / 2, y: 196, width: codeSize, height: codeSize)
            context.saveGState()
            context.interpolationQuality = .none
            context.translateBy(x: 0, y: rect.maxY)
            context.scaleBy(x: 1, y: -1)
            context.draw(code, in: CGRect(x: rect.minX, y: 0, width: rect.width, height: rect.height))
            context.restoreGState()
        }
        text("SET \(payload.set.rawValue)", size: 22, weight: .semibold, y: 672)
        text("Print at 100% on matte paper. Wear flat at chest height, one card on the front\nand one on the back. Do not fold, laminate or cover the code.", size: 14, weight: .regular, y: 716)
        text("STRIKE AR", size: 14, weight: .heavy, y: 782)
    }

    private static func text(_ string: String, size: CGFloat, weight: UIFont.Weight, y: CGFloat) {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        (string as NSString).draw(in: CGRect(x: 30, y: y, width: page.width - 60, height: size * 3), withAttributes: [
            .font: UIFont.systemFont(ofSize: size, weight: weight), .foregroundColor: UIColor.black, .paragraphStyle: style
        ])
    }
}
