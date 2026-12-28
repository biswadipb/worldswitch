import AppKit
// Draws an original pixel-art grass block as an isometric cube.
let out = CommandLine.arguments[1]
let N = 8
func noise(_ x: Int, _ y: Int, _ k: Int) -> Int {
    var h = UInt32(truncatingIfNeeded: x &* 374761393 &+ y &* 668265263 &+ k &* 982451653)
    h = (h ^ (h >> 13)) &* 1274126177; return Int((h ^ (h >> 16)) % 4)
}
typealias RGB = (CGFloat, CGFloat, CGFloat)
let grass: [RGB] = [(0.42,0.72,0.29),(0.36,0.65,0.25),(0.48,0.78,0.34),(0.40,0.69,0.27)]
let dirt: [RGB] = [(0.55,0.38,0.25),(0.48,0.33,0.21),(0.62,0.44,0.30),(0.52,0.36,0.24)]
let drip = [2,3,2,1,3,2,1,2]
for (n, s) in [("16x16",16),("16x16@2x",32),("32x32",32),("32x32@2x",64),("128x128",128),("128x128@2x",256),("256x256",256),("256x256@2x",512),("512x512",512),("512x512@2x",1024)] {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: s, pixelsHigh: s, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    let c = NSGraphicsContext.current!.cgContext
    c.scaleBy(x: CGFloat(s) / 1024, y: CGFloat(s) / 1024)
    // Each face: origin corner plus two edge vectors.
    let w: CGFloat = 420, h: CGFloat = 210, d: CGFloat = 482
    let mid = CGPoint(x: 512, y: 543)
    func face(_ o: CGPoint, _ u: CGVector, _ v: CGVector, _ shade: CGFloat, _ color: (Int, Int) -> RGB) {
        let k = CGFloat(N), e: CGFloat = 0.03
        for y in 0..<N { for x in 0..<N {
            let (a, b, a2, b2) = (CGFloat(x)/k, CGFloat(y)/k, (CGFloat(x)+1+e)/k, (CGFloat(y)+1+e)/k)
            func p(_ i: CGFloat, _ j: CGFloat) -> CGPoint { CGPoint(x: o.x + u.dx*i + v.dx*j, y: o.y + u.dy*i + v.dy*j) }
            let q = color(x, y)
            c.setFillColor(red: q.0*shade, green: q.1*shade, blue: q.2*shade, alpha: 1)
            c.addLines(between: [p(a,b), p(a2,b), p(a2,b2), p(a,b2)]); c.fillPath()
        } }
    }
    func side(_ k: Int) -> (Int, Int) -> RGB { { x, y in y < drip[(x + k) % N] ? grass[noise(x,y,k)] : dirt[noise(x,y,k)] } }
    let down = CGVector(dx: 0, dy: -d)
    face(CGPoint(x: mid.x - w, y: mid.y + h), CGVector(dx: w, dy: -h), down, 0.86, side(1))
    face(mid, CGVector(dx: w, dy: h), down, 0.68, side(4))
    face(CGPoint(x: mid.x - w, y: mid.y + h), CGVector(dx: w, dy: h), CGVector(dx: w, dy: -h), 1.08, { x, y in grass[noise(x,y,9)] })
    try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/icon_\(n).png"))
}
