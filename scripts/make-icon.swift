// Draws the app icon: a raindrop falling to the Earth at night, and the river it becomes.
// usage: swift scripts/make-icon.swift <output.png> [tinted]
// The artwork is code so that it can be changed and redrawn; the PNG it writes is checked in.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let context = CGContext(
    data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
)!

func colour(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor {
    CGColor(colorSpace: space, components: [r, g, b, a])!
}

func gradient(_ colours: [CGColor], _ stops: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colours as CFArray, locations: stops)!
}

let full = CGRect(x: 0, y: 0, width: size, height: size)

// The night sky, a little lighter towards the horizon.
context.drawLinearGradient(
    gradient([colour(0.015, 0.045, 0.11), colour(0.04, 0.12, 0.25)], [0, 1]),
    start: CGPoint(x: 0, y: 1024), end: CGPoint(x: 0, y: 300), options: [.drawsAfterEndLocation]
)

// A few stars, placed by hand so the drawing is the same every time.
let stars: [(Double, Double, Double, Double)] = [
    (120, 900, 5, 0.8), (250, 760, 3, 0.55), (860, 930, 4, 0.7), (930, 700, 3, 0.5), (700, 840, 3, 0.45),
    (160, 600, 3, 0.4), (820, 560, 4, 0.5), (340, 950, 3, 0.5), (610, 960, 2.5, 0.4), (90, 760, 2.5, 0.35),
]
for (x, y, radius, alpha) in stars {
    context.setFillColor(colour(1, 1, 1, alpha))
    context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
}

// The Earth: the top of a large circle rising from the bottom edge.
let earthCentre = CGPoint(x: 512, y: -560)
let earthRadius: CGFloat = 930
let earth = CGRect(
    x: earthCentre.x - earthRadius, y: earthCentre.y - earthRadius, width: earthRadius * 2, height: earthRadius * 2
)

// The glow of the air along the horizon.
context.saveGState()
context.addRect(full)
context.clip()
context.drawRadialGradient(
    gradient([colour(0.35, 0.72, 1, 0.55), colour(0.35, 0.72, 1, 0)], [0, 1]),
    startCenter: earthCentre, startRadius: earthRadius, endCenter: earthCentre, endRadius: earthRadius + 70, options: []
)
context.restoreGState()

context.saveGState()
context.addEllipse(in: earth)
context.clip()
context.drawRadialGradient(
    gradient([colour(0.03, 0.13, 0.27), colour(0.06, 0.27, 0.47), colour(0.16, 0.5, 0.74)], [0, 0.86, 1]),
    startCenter: earthCentre, startRadius: earthRadius * 0.55, endCenter: earthCentre, endRadius: earthRadius, options: []
)

// The river: from where the drop lands, winding down and out of the picture.
let river = CGMutablePath()
river.move(to: CGPoint(x: 512, y: 318))
river.addCurve(to: CGPoint(x: 430, y: 190), control1: CGPoint(x: 560, y: 270), control2: CGPoint(x: 400, y: 250))
river.addCurve(to: CGPoint(x: 610, y: 60), control1: CGPoint(x: 465, y: 120), control2: CGPoint(x: 640, y: 140))
river.addCurve(to: CGPoint(x: 520, y: -40), control1: CGPoint(x: 590, y: 10), control2: CGPoint(x: 520, y: 0))
context.setLineCap(.round)
context.setLineJoin(.round)
context.addPath(river)
context.setStrokeColor(colour(0.02, 0.08, 0.18, 0.55))
context.setLineWidth(58)
context.strokePath()
context.addPath(river)
context.setStrokeColor(colour(0.36, 0.76, 1))
context.setLineWidth(34)
context.strokePath()

// Ripples where the drop is about to land, flattened by the curve of the ground.
for (width, alpha) in [(150.0, 0.85), (250.0, 0.45), (350.0, 0.2)] {
    context.setStrokeColor(colour(0.75, 0.92, 1, alpha))
    context.setLineWidth(9)
    context.strokeEllipse(in: CGRect(x: 512 - width / 2, y: 322 - width * 0.14, width: width, height: width * 0.28))
}
context.restoreGState()

// The drop: a point at the top, a round body below.
let body = CGPoint(x: 512, y: 590)
let radius: CGFloat = 158
let drop = CGMutablePath()
drop.move(to: CGPoint(x: 512, y: 900))
drop.addCurve(
    to: CGPoint(x: body.x + radius, y: body.y),
    control1: CGPoint(x: 540, y: 800), control2: CGPoint(x: body.x + radius, y: body.y + 120)
)
drop.addArc(center: body, radius: radius, startAngle: 0, endAngle: .pi, clockwise: true)
drop.addCurve(
    to: CGPoint(x: 512, y: 900),
    control1: CGPoint(x: body.x - radius, y: body.y + 120), control2: CGPoint(x: 484, y: 800)
)
drop.closeSubpath()

// A soft glow behind it, so it stands off the sky.
context.drawRadialGradient(
    gradient([colour(0.3, 0.7, 1, 0.35), colour(0.3, 0.7, 1, 0)], [0, 1]),
    startCenter: CGPoint(x: 512, y: 620), startRadius: 80, endCenter: CGPoint(x: 512, y: 620), endRadius: 330, options: []
)

context.saveGState()
context.addPath(drop)
context.clip()
context.drawLinearGradient(
    gradient([colour(0.72, 0.92, 1), colour(0.3, 0.72, 1), colour(0.13, 0.5, 0.9)], [0, 0.55, 1]),
    start: CGPoint(x: 420, y: 900), end: CGPoint(x: 600, y: 430), options: []
)
// A highlight on the upper left of the body.
context.setFillColor(colour(1, 1, 1, 0.42))
context.translateBy(x: 448, y: 640)
context.rotate(by: 0.5)
context.fillEllipse(in: CGRect(x: -26, y: -58, width: 52, height: 116))
context.restoreGState()

// usage: make-icon.swift <output.png> [tinted]
// "tinted" writes the greyscale version iOS colours itself when the person picks tinted icons.
var image = context.makeImage()!
if CommandLine.arguments.count > 2, CommandLine.arguments[2] == "tinted" {
    let grey = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
    )!
    grey.draw(image, in: full)
    image = grey.makeImage()!
}

let output = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png")
let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(destination, image, nil)
guard CGImageDestinationFinalize(destination) else { fatalError("could not write \(output.path)") }
print("wrote \(output.path)")
