import UIKit
import PencilKit
import CryptoKit

final class InkCodec {
    // Only pen, marker and whole-stroke eraser are offered. Existing portable
    // strokes can therefore survive a native round trip byte-for-byte.
    var originals: [String:PortableStroke] = [:]
    private func key(_ stroke: PKStroke) -> String {
        var bytes=Data()
        func add(_ value: Double) {var bits=value.bitPattern.littleEndian;withUnsafeBytes(of:&bits){bytes.append(contentsOf:$0)}}
        add(stroke.path.creationDate.timeIntervalSince1970)
        for p in stroke.path {for v in [Double(p.location.x),Double(p.location.y),p.timeOffset,Double(p.size.width),Double(p.size.height),Double(p.opacity),Double(p.force)] {add(v)}}
        return SHA256.hash(data:bytes).map{String(format:"%02x",$0)}.joined()
    }
    func drawing(_ strokes: [PortableStroke], geometry: BoardGeometry) -> PKDrawing {
        let start=Date().timeIntervalSince1970
        let result=strokes.enumerated().map { index,s -> PKStroke in
            let points=s.points.enumerated().map { i,p in PKStrokePoint(location:CGPoint(x:p[0]+geometry.originX,y:p[1]+geometry.originY),timeOffset:Double(i)*0.008,size:CGSize(width:s.width*(s.tool=="highlight" ? 1:max(0.35,p[2])),height:s.width*(s.tool=="highlight" ? 1:max(0.35,p[2]))),opacity:1,force:1,azimuth:0,altitude:.pi/2) }
            let path=PKStrokePath(controlPoints:points,creationDate:Date(timeIntervalSince1970:start+Double(index)*0.001))
            let stroke=PKStroke(ink:PKInk(s.tool=="highlight" ? .marker:.pen,color:UIColor(hex:s.color)),path:path)
            originals[key(stroke)]=s;return stroke
        }
        return PKDrawing(strokes:result)
    }
    func portable(_ drawing: PKDrawing, geometry: BoardGeometry) throws -> [PortableStroke] {
        var count=0
        return try drawing.strokes.map { stroke in
            if let original=originals[key(stroke)] {count += original.points.count;guard count<=80000 else {throw NotebookError.pageFull};return original}
            var samples: [(CGPoint,CGFloat)] = []
            // Sampling the spline (not its control polygon) preserves its curve
            // in web viewers, exports and the tutor's page image.
            for p in stroke.path.interpolatedPoints(by:.distance(0.8)) {
                count += 1;guard count<=80000 else {throw NotebookError.pageFull}
                samples.append((p.location.applying(stroke.transform),max(p.size.width,p.size.height)))
            }
            if samples.isEmpty, let point=stroke.path.first {
                count += 1;guard count<=80000 else {throw NotebookError.pageFull}
                samples.append((point.location.applying(stroke.transform),max(point.size.width,point.size.height)))
            }
            guard !samples.isEmpty else {throw NotebookError.invalidInk}
            let scale=hypot(stroke.transform.a,stroke.transform.b),width=Double(samples.map{$0.1}.max()! * scale)
            let marker=stroke.ink.inkType == .marker
            let points=samples.map { p,w in [Double(p.x)-geometry.originX,Double(p.y)-geometry.originY,marker ? 1:min(1,max(0.01,Double(w*scale)/max(0.01,width)))] }
            let s=PortableStroke(id:UUID().uuidString,tool:marker ? "highlight":"pen",color:stroke.ink.color.hex,width:max(0.01,width),points:points)
            originals[key(stroke)]=s;return s
        }
    }
}
extension UIColor {
    convenience init(hex: String) {let n=UInt64(hex.dropFirst(),radix:16) ?? 0x263348;self.init(red:CGFloat((n>>16)&255)/255,green:CGFloat((n>>8)&255)/255,blue:CGFloat(n&255)/255,alpha:1)}
    var hex: String {var r:CGFloat=0,g:CGFloat=0,b:CGFloat=0,a:CGFloat=0;getRed(&r,green:&g,blue:&b,alpha:&a);return String(format:"#%02x%02x%02x",Int((r*255).rounded()),Int((g*255).rounded()),Int((b*255).rounded()))}
}
