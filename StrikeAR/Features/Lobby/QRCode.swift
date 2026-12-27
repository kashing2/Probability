import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

enum QRCode {
    /// One pixel per module, without a quiet zone; scale it up without interpolation.
    static func modules(_ payload: String, correction: String = "Q") -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(payload.utf8)
        filter.correctionLevel = correction
        guard let image = filter.outputImage else { return nil }
        // Core Image adds a one-module border; callers draw their own.
        let inner = image.extent.insetBy(dx: 1, dy: 1)
        return CIContext().createCGImage(image, from: inner)
    }
}

struct QRCodeView: View {
    let payload: String

    var body: some View {
        if let image = QRCode.modules(payload, correction: "M") {
            Image(decorative: image, scale: 1).interpolation(.none).resizable().aspectRatio(1, contentMode: .fit)
                .padding(ui(10)).background(Color.white)
        }
    }
}
