import Foundation

// The CoreGraphics geometry Cra's layout code builds shapes with, for platforms without CoreGraphics
// (Windows, Linux). It keeps the path as elements and does the arithmetic; nothing here draws.
// On Apple platforms this file adds nothing.

#if !canImport(CoreGraphics)

public struct CGVector: Equatable, Hashable, Sendable {
    public var dx: CGFloat
    public var dy: CGFloat
    public init() { dx = 0; dy = 0 }
    public init(dx: CGFloat, dy: CGFloat) { self.dx = dx; self.dy = dy }
    public static let zero = CGVector()
}

public struct CGAffineTransform: Equatable, Hashable, Sendable {
    public var a: CGFloat, b: CGFloat, c: CGFloat, d: CGFloat, tx: CGFloat, ty: CGFloat

    public init() { self.init(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0) }
    public init(a: CGFloat, b: CGFloat, c: CGFloat, d: CGFloat, tx: CGFloat, ty: CGFloat) {
        self.a = a; self.b = b; self.c = c; self.d = d; self.tx = tx; self.ty = ty
    }
    public init(translationX x: CGFloat, y: CGFloat) { self.init(a: 1, b: 0, c: 0, d: 1, tx: x, ty: y) }
    public init(scaleX sx: CGFloat, y sy: CGFloat) { self.init(a: sx, b: 0, c: 0, d: sy, tx: 0, ty: 0) }
    public init(rotationAngle angle: CGFloat) {
        let s = CGFloat(sin(Double(angle))), c = CGFloat(cos(Double(angle)))
        self.init(a: c, b: s, c: -s, d: c, tx: 0, ty: 0)
    }

    public static let identity = CGAffineTransform()
    public var isIdentity: Bool { self == .identity }

    /// `self` first, then `t2`, as CoreGraphics does.
    public func concatenating(_ t2: CGAffineTransform) -> CGAffineTransform {
        CGAffineTransform(a: a * t2.a + b * t2.c, b: a * t2.b + b * t2.d,
                          c: c * t2.a + d * t2.c, d: c * t2.b + d * t2.d,
                          tx: tx * t2.a + ty * t2.c + t2.tx, ty: tx * t2.b + ty * t2.d + t2.ty)
    }
    public func translatedBy(x: CGFloat, y: CGFloat) -> CGAffineTransform {
        CGAffineTransform(translationX: x, y: y).concatenating(self)
    }
    public func scaledBy(x: CGFloat, y: CGFloat) -> CGAffineTransform {
        CGAffineTransform(scaleX: x, y: y).concatenating(self)
    }
    public func rotated(by angle: CGFloat) -> CGAffineTransform {
        CGAffineTransform(rotationAngle: angle).concatenating(self)
    }
    public func inverted() -> CGAffineTransform {
        let det = a * d - b * c
        guard det != 0 else { return self }
        return CGAffineTransform(a: d / det, b: -b / det, c: -c / det, d: a / det,
                                 tx: (c * ty - d * tx) / det, ty: (b * tx - a * ty) / det)
    }
}

extension CGRect {
    /// The box around the rect's four corners once transformed.
    public func applying(_ t: CGAffineTransform) -> CGRect {
        let corners = [CGPoint(x: minX, y: minY), CGPoint(x: maxX, y: minY), CGPoint(x: maxX, y: maxY), CGPoint(x: minX, y: maxY)].map { $0.applying(t) }
        let xs = corners.map(\.x), ys = corners.map(\.y)
        return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    }
}

extension CGPoint {
    public func applying(_ t: CGAffineTransform) -> CGPoint {
        CGPoint(x: t.a * x + t.c * y + t.tx, y: t.b * x + t.d * y + t.ty)
    }
}

public enum CGLineCap: Int, Sendable { case butt, round, square }
public enum CGLineJoin: Int, Sendable { case miter, round, bevel }
public enum CGPathFillRule: Int, Sendable { case winding, evenOdd }

extension CGPath {
    /// Not computed here: returns the path itself. Only drawing code reads the outline of a stroke.
    public func copy(strokingWithWidth width: CGFloat, lineCap: CGLineCap, lineJoin: CGLineJoin,
                     miterLimit: CGFloat, transform: CGAffineTransform = .identity) -> CGPath {
        let out = CGMutablePath()
        out.addPath(self, transform: transform)
        return out
    }

    /// Both paths in one: the outline of their union is not computed.
    public func union(_ other: CGPath, using rule: CGPathFillRule = .winding) -> CGPath {
        let out = CGMutablePath()
        out.addPath(self)
        out.addPath(other)
        return out
    }

    /// Not computed here: returns the path itself.
    public func subtracting(_ other: CGPath, using rule: CGPathFillRule = .winding) -> CGPath {
        let out = CGMutablePath()
        out.addPath(self)
        return out
    }
}

public class CGPath: @unchecked Sendable {
    enum Element {
        case move(CGPoint)
        case line(CGPoint)
        case quad(CGPoint, control: CGPoint)
        case curve(CGPoint, control1: CGPoint, control2: CGPoint)
        case close
    }

    var elements: [Element] = []
    var current: CGPoint?
    var subpathStart: CGPoint?

    public init() {}

    public convenience init(rect: CGRect, transform: UnsafePointer<CGAffineTransform>? = nil) {
        let p = CGMutablePath()
        p.addRect(rect, transform: transform?.pointee ?? .identity)
        self.init()
        copyElements(from: p)
    }

    public convenience init(roundedRect rect: CGRect, cornerWidth: CGFloat, cornerHeight: CGFloat,
                            transform: UnsafePointer<CGAffineTransform>? = nil) {
        let p = CGMutablePath()
        p.addRoundedRect(in: rect, cornerWidth: cornerWidth, cornerHeight: cornerHeight,
                         transform: transform?.pointee ?? .identity)
        self.init()
        copyElements(from: p)
    }

    public convenience init(ellipseIn rect: CGRect, transform: UnsafePointer<CGAffineTransform>? = nil) {
        let p = CGMutablePath()
        p.addEllipse(in: rect, transform: transform?.pointee ?? .identity)
        self.init()
        copyElements(from: p)
    }

    fileprivate func copyElements(from other: CGPath) {
        elements = other.elements
        current = other.current
        subpathStart = other.subpathStart
    }

    public var isEmpty: Bool { elements.isEmpty }
    public var currentPoint: CGPoint { current ?? .zero }

    public func copy(using transform: UnsafePointer<CGAffineTransform>? = nil) -> CGPath? {
        let t = transform?.pointee ?? .identity
        let out = CGMutablePath()
        out.addPath(self, transform: t)
        return out
    }

    public func mutableCopy() -> CGMutablePath? {
        let out = CGMutablePath()
        out.addPath(self)
        return out
    }

    /// The box around the path, from its end points and sampled curves.
    public var boundingBoxOfPath: CGRect {
        var points: [CGPoint] = []
        var last = CGPoint.zero
        for element in elements {
            switch element {
            case .move(let p), .line(let p):
                points.append(p); last = p
            case .quad(let p, let c):
                for i in 1...16 {
                    let t = CGFloat(i) / 16, u = 1 - t
                    points.append(CGPoint(x: u * u * last.x + 2 * u * t * c.x + t * t * p.x,
                                          y: u * u * last.y + 2 * u * t * c.y + t * t * p.y))
                }
                last = p
            case .curve(let p, let c1, let c2):
                for i in 1...16 {
                    let t = CGFloat(i) / 16, u = 1 - t
                    points.append(CGPoint(
                        x: u * u * u * last.x + 3 * u * u * t * c1.x + 3 * u * t * t * c2.x + t * t * t * p.x,
                        y: u * u * u * last.y + 3 * u * u * t * c1.y + 3 * u * t * t * c2.y + t * t * t * p.y))
                }
                last = p
            case .close:
                break
            }
        }
        guard let first = points.first else { return .null }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for p in points {
            minX = Swift.min(minX, p.x); maxX = Swift.max(maxX, p.x)
            minY = Swift.min(minY, p.y); maxY = Swift.max(maxY, p.y)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

public final class CGMutablePath: CGPath, @unchecked Sendable {
    public override init() { super.init() }

    public func move(to p: CGPoint, transform t: CGAffineTransform = .identity) {
        let q = p.applying(t)
        elements.append(.move(q)); current = q; subpathStart = q
    }

    public func addLine(to p: CGPoint, transform t: CGAffineTransform = .identity) {
        let q = p.applying(t)
        if current == nil { move(to: p, transform: t); return }
        elements.append(.line(q)); current = q
    }

    public func addQuadCurve(to p: CGPoint, control c: CGPoint, transform t: CGAffineTransform = .identity) {
        if current == nil { move(to: c, transform: t) }
        elements.append(.quad(p.applying(t), control: c.applying(t))); current = p.applying(t)
    }

    public func addCurve(to p: CGPoint, control1 c1: CGPoint, control2 c2: CGPoint,
                         transform t: CGAffineTransform = .identity) {
        if current == nil { move(to: c1, transform: t) }
        elements.append(.curve(p.applying(t), control1: c1.applying(t), control2: c2.applying(t)))
        current = p.applying(t)
    }

    public func closeSubpath() {
        guard current != nil else { return }
        elements.append(.close)
        current = subpathStart
    }

    public func addLines(between points: [CGPoint], transform t: CGAffineTransform = .identity) {
        guard let first = points.first else { return }
        move(to: first, transform: t)
        for p in points.dropFirst() { addLine(to: p, transform: t) }
    }

    public func addRect(_ rect: CGRect, transform t: CGAffineTransform = .identity) {
        move(to: CGPoint(x: rect.minX, y: rect.minY), transform: t)
        addLine(to: CGPoint(x: rect.maxX, y: rect.minY), transform: t)
        addLine(to: CGPoint(x: rect.maxX, y: rect.maxY), transform: t)
        addLine(to: CGPoint(x: rect.minX, y: rect.maxY), transform: t)
        closeSubpath()
    }

    public func addRoundedRect(in rect: CGRect, cornerWidth: CGFloat, cornerHeight: CGFloat,
                               transform t: CGAffineTransform = .identity) {
        let cw = Swift.min(Swift.max(cornerWidth, 0), rect.width / 2)
        let ch = Swift.min(Swift.max(cornerHeight, 0), rect.height / 2)
        guard cw > 0, ch > 0 else { addRect(rect, transform: t); return }
        let k: CGFloat = 0.5522847498307936
        let minX = rect.minX, maxX = rect.maxX, minY = rect.minY, maxY = rect.maxY
        move(to: CGPoint(x: minX + cw, y: minY), transform: t)
        addLine(to: CGPoint(x: maxX - cw, y: minY), transform: t)
        addCurve(to: CGPoint(x: maxX, y: minY + ch), control1: CGPoint(x: maxX - cw + k * cw, y: minY),
                 control2: CGPoint(x: maxX, y: minY + ch - k * ch), transform: t)
        addLine(to: CGPoint(x: maxX, y: maxY - ch), transform: t)
        addCurve(to: CGPoint(x: maxX - cw, y: maxY), control1: CGPoint(x: maxX, y: maxY - ch + k * ch),
                 control2: CGPoint(x: maxX - cw + k * cw, y: maxY), transform: t)
        addLine(to: CGPoint(x: minX + cw, y: maxY), transform: t)
        addCurve(to: CGPoint(x: minX, y: maxY - ch), control1: CGPoint(x: minX + cw - k * cw, y: maxY),
                 control2: CGPoint(x: minX, y: maxY - ch + k * ch), transform: t)
        addLine(to: CGPoint(x: minX, y: minY + ch), transform: t)
        addCurve(to: CGPoint(x: minX + cw, y: minY), control1: CGPoint(x: minX, y: minY + ch - k * ch),
                 control2: CGPoint(x: minX + cw - k * cw, y: minY), transform: t)
        closeSubpath()
    }

    public func addEllipse(in rect: CGRect, transform t: CGAffineTransform = .identity) {
        let k: CGFloat = 0.5522847498307936
        let cx = rect.midX, cy = rect.midY, rx = rect.width / 2, ry = rect.height / 2
        move(to: CGPoint(x: cx + rx, y: cy), transform: t)
        addCurve(to: CGPoint(x: cx, y: cy + ry), control1: CGPoint(x: cx + rx, y: cy + k * ry),
                 control2: CGPoint(x: cx + k * rx, y: cy + ry), transform: t)
        addCurve(to: CGPoint(x: cx - rx, y: cy), control1: CGPoint(x: cx - k * rx, y: cy + ry),
                 control2: CGPoint(x: cx - rx, y: cy + k * ry), transform: t)
        addCurve(to: CGPoint(x: cx, y: cy - ry), control1: CGPoint(x: cx - rx, y: cy - k * ry),
                 control2: CGPoint(x: cx - k * rx, y: cy - ry), transform: t)
        addCurve(to: CGPoint(x: cx + rx, y: cy), control1: CGPoint(x: cx + k * rx, y: cy - ry),
                 control2: CGPoint(x: cx + rx, y: cy - k * ry), transform: t)
        closeSubpath()
    }

    public func addPath(_ path: CGPath, transform t: CGAffineTransform = .identity) {
        for element in path.elements {
            switch element {
            case .move(let p): move(to: p, transform: t)
            case .line(let p): addLine(to: p, transform: t)
            case .quad(let p, let c): addQuadCurve(to: p, control: c, transform: t)
            case .curve(let p, let c1, let c2): addCurve(to: p, control1: c1, control2: c2, transform: t)
            case .close: closeSubpath()
            }
        }
    }

    public func addArc(center: CGPoint, radius: CGFloat, startAngle: CGFloat, endAngle: CGFloat,
                       clockwise: Bool, transform t: CGAffineTransform = .identity) {
        let twoPi = 2 * Double.pi
        var delta = Double(endAngle - startAngle)
        if clockwise {
            while delta > 0 { delta -= twoPi }
            if delta == 0 && startAngle != endAngle { delta = -twoPi }
        } else {
            while delta < 0 { delta += twoPi }
        }
        let start = CGPoint(x: center.x + radius * CGFloat(cos(Double(startAngle))),
                            y: center.y + radius * CGFloat(sin(Double(startAngle))))
        if current == nil { move(to: start, transform: t) } else { addLine(to: start, transform: t) }
        appendArc(center: center, radius: radius, start: Double(startAngle), delta: delta, transform: t)
    }

    /// An arc of `radius` tangent to the lines from the current point to `p1` and from `p1` to `p2`.
    public func addArc(tangent1End p1: CGPoint, tangent2End p2: CGPoint, radius: CGFloat,
                       transform t: CGAffineTransform = .identity) {
        guard let p0Applied = current else { move(to: p1, transform: t); return }
        let p0 = p0Applied.applying(t.inverted())
        func unit(_ a: CGPoint, _ b: CGPoint) -> (CGFloat, CGFloat) {
            let dx = a.x - b.x, dy = a.y - b.y
            let length = (dx * dx + dy * dy).squareRoot()
            return length == 0 ? (0, 0) : (dx / length, dy / length)
        }
        let v0 = unit(p0, p1), v2 = unit(p2, p1)
        let cross = v0.0 * v2.1 - v0.1 * v2.0
        let dot = v0.0 * v2.0 + v0.1 * v2.1
        guard abs(cross) > 1e-9, radius > 0 else { addLine(to: p1, transform: t); return }
        let theta = CGFloat(acos(Double(Swift.max(-1, Swift.min(1, dot)))))
        let half = theta / 2
        let distance = radius / CGFloat(tan(Double(half)))
        let t0 = CGPoint(x: p1.x + v0.0 * distance, y: p1.y + v0.1 * distance)
        let t1 = CGPoint(x: p1.x + v2.0 * distance, y: p1.y + v2.1 * distance)
        var bx = v0.0 + v2.0, by = v0.1 + v2.1
        let bl = (bx * bx + by * by).squareRoot()
        bx /= bl; by /= bl
        let toCentre = radius / CGFloat(sin(Double(half)))
        let centre = CGPoint(x: p1.x + bx * toCentre, y: p1.y + by * toCentre)
        addLine(to: t0, transform: t)
        let a0 = atan2(Double(t0.y - centre.y), Double(t0.x - centre.x))
        let a1 = atan2(Double(t1.y - centre.y), Double(t1.x - centre.x))
        var delta = a1 - a0
        while delta > Double.pi { delta -= 2 * Double.pi }
        while delta <= -Double.pi { delta += 2 * Double.pi }
        appendArc(center: centre, radius: radius, start: a0, delta: delta, transform: t)
    }

    /// Cubic pieces of at most a quarter turn each, from `start` through `delta` radians.
    private func appendArc(center: CGPoint, radius: CGFloat, start: Double, delta: Double,
                           transform t: CGAffineTransform) {
        guard delta != 0 else { return }
        let pieces = Swift.max(1, Int((abs(delta) / (Double.pi / 2)).rounded(.up)))
        let step = delta / Double(pieces)
        let k = 4.0 / 3.0 * tan(step / 4)
        let r = Double(radius)
        for i in 0..<pieces {
            let a = start + Double(i) * step, b = a + step
            let p0 = (x: r * cos(a), y: r * sin(a)), p3 = (x: r * cos(b), y: r * sin(b))
            let c1 = CGPoint(x: center.x + CGFloat(p0.x - k * r * sin(a)), y: center.y + CGFloat(p0.y + k * r * cos(a)))
            let c2 = CGPoint(x: center.x + CGFloat(p3.x + k * r * sin(b)), y: center.y + CGFloat(p3.y - k * r * cos(b)))
            let end = CGPoint(x: center.x + CGFloat(p3.x), y: center.y + CGFloat(p3.y))
            addCurve(to: end, control1: c1, control2: c2, transform: t)
        }
    }
}

#endif
