import CoreGraphics
import Foundation
import GSMSDomain
import ImageIO
import UniformTypeIdentifiers

extension FakeBackend {
    static func enrichDemoHistoryWithMedia(_ history: [Message]) -> [Message] {
        guard !history.isEmpty else { return history }
        var copy = history
        let targetIndex = max(0, copy.count - 2)
        let target = copy[targetIndex]
        let demoPhoto = Attachment(
            id: "demo-att-1",
            kind: .image,
            fileName: "coffee-spot.png",
            mimeType: "image/png",
            byteSize: Int64(demoPNGBytes.count),
            width: 640,
            height: 400,
            source: .remote(
                mediaID: "demo-att-1",
                decryptionKey: Data(repeating: 0x05, count: 32),
                needsFullSizeRequest: false
            )
        )
        copy[targetIndex] = Message(
            id: target.id,
            conversationID: target.conversationID,
            senderName: target.senderName,
            participantID: target.participantID,
            isOutgoing: target.isOutgoing,
            body: target.body,
            sentAt: target.sentAt,
            status: target.status,
            replyToMessageID: target.replyToMessageID,
            attachments: [demoPhoto],
            reactions: [MessageReaction(emoji: "❤️", participantIDs: ["me-1"])],
            transport: target.transport
        )
        return copy
    }

    static let demoPNGBytes: Data = makeDemoScenePNGData()

    static let demoMediaBlobs: [String: Data] = [
        "demo-att-1": demoPNGBytes
    ]

    static func makeDemoScenePNGData() -> Data {
        let width = 640
        let height = 400
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard
            let ctx = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else {
            return Data([0x89, 0x50, 0x4E, 0x47])
        }

        drawDemoCardScene(in: ctx, width: CGFloat(width), height: CGFloat(height))

        guard let cgImage = ctx.makeImage(),
            let outData = CFDataCreateMutable(nil, 0),
            let destination = CGImageDestinationCreateWithData(
                outData,
                UTType.png.identifier as CFString,
                1,
                nil
            )
        else {
            return Data([0x89, 0x50, 0x4E, 0x47])
        }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else {
            return Data([0x89, 0x50, 0x4E, 0x47])
        }
        return outData as Data
    }

    private static func drawDemoCardScene(in ctx: CGContext, width: CGFloat, height: CGFloat) {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let skyColors =
            [
                CGColor(colorSpace: colorSpace, components: [0.99, 0.78, 0.56, 1.0])!,
                CGColor(colorSpace: colorSpace, components: [0.35, 0.56, 0.88, 1.0])!,
            ] as CFArray
        if let gradient = CGGradient(colorsSpace: colorSpace, colors: skyColors, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: height), options: [])
        }

        ctx.setFillColor(red: 1.0, green: 0.94, blue: 0.76, alpha: 0.9)
        ctx.fillEllipse(in: CGRect(x: width * 0.68, y: height * 0.56, width: 88, height: 88))

        ctx.setFillColor(red: 0.22, green: 0.34, blue: 0.56, alpha: 0.85)
        ctx.move(to: CGPoint(x: 0, y: height * 0.36))
        ctx.addCurve(
            to: CGPoint(x: width, y: height * 0.32),
            control1: CGPoint(x: width * 0.3, y: height * 0.52),
            control2: CGPoint(x: width * 0.7, y: height * 0.22)
        )
        ctx.addLine(to: CGPoint(x: width, y: 0))
        ctx.addLine(to: .zero)
        ctx.closePath()
        ctx.fillPath()

        ctx.setFillColor(red: 0.16, green: 0.14, blue: 0.18, alpha: 0.95)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height * 0.22))

        ctx.setFillColor(red: 0.96, green: 0.93, blue: 0.88, alpha: 1.0)
        let cupRect = CGRect(x: width * 0.43, y: height * 0.16, width: 76, height: 64)
        ctx.addPath(CGPath(roundedRect: cupRect, cornerWidth: 14, cornerHeight: 14, transform: nil))
        ctx.fillPath()

        ctx.setStrokeColor(red: 0.96, green: 0.93, blue: 0.88, alpha: 1.0)
        ctx.setLineWidth(7)
        ctx.addArc(
            center: CGPoint(x: cupRect.maxX + 4, y: cupRect.midY),
            radius: 14,
            startAngle: -.pi / 2,
            endAngle: .pi / 2,
            clockwise: false
        )
        ctx.strokePath()
    }
}
