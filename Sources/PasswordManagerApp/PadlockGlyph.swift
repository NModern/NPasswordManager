import SwiftUI

/// The same custom padlock mark used for the app icon (shackle arch + rounded body + a keyhole
/// punched through it), as a reusable glyph that can be layered on top of other shapes — e.g.
/// the welcome screen's shield background — at any size.
struct PadlockGlyph: View {
    var color: Color = .white

    var body: some View {
        Canvas { context, size in
            // Fit the lock's fixed aspect ratio (matches the app icon's padlock) inside `size`.
            let aspect: CGFloat = 0.7379
            let h = min(size.height, size.width / aspect)
            let w = h * aspect
            let originX = (size.width - w) / 2
            let originY = (size.height - h) / 2

            let cx = originX + w / 2
            let bottomY = originY + h

            let bodyWidth = h * 0.7282
            let bodyHeight = h * 0.5744
            let bodyCornerRadius = h * 0.1246
            let archRadius = h * 0.2961
            let shackleThickness = h * 0.1456

            let bodyCenterY = bottomY - h * 0.2873
            let bodyTopY = bodyCenterY - bodyHeight / 2
            let archCenterY = bottomY - h * 0.6312
            let legBottomY = bodyCenterY

            // shackle, stroked as a rounded arch
            var shackle = Path()
            let leftX = cx - archRadius
            let rightX = cx + archRadius
            shackle.move(to: CGPoint(x: leftX, y: legBottomY))
            shackle.addLine(to: CGPoint(x: leftX, y: archCenterY))
            let segments = 48
            for i in 0...segments {
                let t = CGFloat(i) / CGFloat(segments)
                let angle = CGFloat.pi - t * CGFloat.pi
                let p = CGPoint(x: cx + archRadius * cos(angle), y: archCenterY - archRadius * sin(angle))
                shackle.addLine(to: p)
            }
            shackle.addLine(to: CGPoint(x: rightX, y: legBottomY))
            context.stroke(shackle, with: .color(color), style: StrokeStyle(lineWidth: shackleThickness, lineCap: .round, lineJoin: .round))

            // body with a keyhole punched through it, composited in its own layer so the clear
            // blend reveals whatever sits behind this glyph instead of punching to nothing
            context.drawLayer { layer in
                let bodyRect = CGRect(x: cx - bodyWidth / 2, y: bodyTopY, width: bodyWidth, height: bodyHeight)
                layer.fill(Path(roundedRect: bodyRect, cornerRadius: bodyCornerRadius), with: .color(color))

                let keyholeCenterX = cx
                let keyholeCenterY = bodyCenterY - bodyHeight * 0.08
                let circleRadius = bodyWidth * 0.11

                layer.blendMode = .clear
                let circleRect = CGRect(x: keyholeCenterX - circleRadius, y: keyholeCenterY - circleRadius, width: circleRadius * 2, height: circleRadius * 2)
                layer.fill(Path(ellipseIn: circleRect), with: .color(.black))

                let stemTopWidth = circleRadius * 0.85
                let stemBottomWidth = circleRadius * 1.5
                let stemHeight = bodyHeight * 0.30
                let stemTopY = keyholeCenterY + circleRadius * 0.4
                let stemBottomY = stemTopY + stemHeight

                var stem = Path()
                stem.move(to: CGPoint(x: keyholeCenterX - stemTopWidth / 2, y: stemTopY))
                stem.addLine(to: CGPoint(x: keyholeCenterX + stemTopWidth / 2, y: stemTopY))
                stem.addLine(to: CGPoint(x: keyholeCenterX + stemBottomWidth / 2, y: stemBottomY))
                stem.addLine(to: CGPoint(x: keyholeCenterX - stemBottomWidth / 2, y: stemBottomY))
                stem.closeSubpath()
                layer.fill(stem, with: .color(.black))
            }
        }
    }
}
