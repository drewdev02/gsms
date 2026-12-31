import CoreImage.CIFilterBuiltins
import SwiftUI

struct QRCodeImage: View {
    let text: String

    private let context = CIContext()
    private let filter = CIFilter.qrCodeGenerator()

    var body: some View {
        if let image = makeCGImage() {
            Image(image, scale: 1.0, label: Text("Pairing QR code"))
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .padding(12)
                .background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else {
            Image(systemName: "qrcode")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Pairing QR code unavailable")
        }
    }

    private func makeCGImage() -> CGImage? {
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        return context.createCGImage(output, from: output.extent)
    }
}
