import Foundation

public struct BoardRect: Codable, Equatable {
    public var x: Double, y: Double, width: Double, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) { self.x=x; self.y=y; self.width=width; self.height=height }
    public func contains(_ p: [Double]) -> Bool { p.count == 3 && p[0] >= x-0.001 && p[1] >= y-0.001 && p[0] <= x+width+0.001 && p[1] <= y+height+0.001 }
    public func including(_ points: [[Double]]) -> BoardRect {
        var l=x, t=y, r=x+width, b=y+height
        for p in points where p.count >= 2 { l=min(l,p[0]-80);t=min(t,p[1]-80);r=max(r,p[0]+80);b=max(b,p[1]+80) }
        l=max(-1_000_000,l);t=max(-1_000_000,t);r=min(1_000_000,r);b=min(1_000_000,b)
        return BoardRect(x:l,y:t,width:r-l,height:b-t)
    }
}
public struct PortableStroke: Codable, Equatable {
    public var id: String?, tool: String, color: String, width: Double, points: [[Double]]
    public init(id: String? = nil, tool: String, color: String, width: Double, points: [[Double]]) { self.id=id;self.tool=tool;self.color=color;self.width=width;self.points=points }
}
public struct PageContent: Codable, Equatable {
    public var notes: String, strokes: [PortableStroke], surface: String, bounds: BoardRect
    public init(notes: String, strokes: [PortableStroke], bounds: BoardRect) {self.notes=notes;self.strokes=strokes;self.surface="board";self.bounds=bounds}
    public func validated() throws -> PageContent {
        let b=bounds, values=[b.x,b.y,b.width,b.height]
        guard surface == "board", notes.utf16.count <= 100000, strokes.count <= 3000,
              values.allSatisfy({$0.isFinite}), b.width>0,b.height>0,b.x >= -1_000_000,b.y >= -1_000_000,b.x+b.width <= 1_000_000,b.y+b.height <= 1_000_000 else {throw NotebookError.invalidPage}
        var count=0
        for s in strokes {
            guard ["pen","highlight"].contains(s.tool),s.color.range(of:"^#[0-9a-fA-F]{6}$",options:.regularExpression) != nil,s.width.isFinite,s.width>0,s.width<=1_000_000,!s.points.isEmpty else {throw NotebookError.invalidInk}
            for p in s.points {
                count += 1
                guard count<=80000,p.count==3,p.allSatisfy({$0.isFinite}),p[2]>=0,p[2]<=1,b.contains(p),abs(p[0])<=1_000_000,abs(p[1])<=1_000_000 else {throw NotebookError.invalidInk}
            }
        }
        guard try JSONEncoder().encode(self).count<=2_500_000 else {throw NotebookError.pageFull}
        return self
    }
}
public struct SourceSize: Codable { public var width: Double, height: Double }
public struct PagePacket: Codable {
    public var version: Int, session: String, fingerprint: String, key: String, title: String, page: Int, content: PageContent, source: SourceSize, image: String
    public var remotePage: Int? = nil
    public func validate() throws {
        guard version==1,UUID(uuidString:session) != nil,!key.isEmpty,key.count<=500,fingerprint.count==64,page>0,source.width.isFinite,source.height.isFinite,source.width>0,source.height>0,source.width<=1_000_000,source.height<=1_000_000,image.hasPrefix("data:image/png;base64,"),image.count<=35_000_000 else {throw NotebookError.invalidPage}
        _ = try content.validated()
    }
}
public enum NotebookError: String, Error, LocalizedError {
    case invalidPage="This page is not a supported Noesis writing surface."
    case invalidInk="The drawing has unsupported coordinates. Export your native copy before leaving."
    case pageFull="This page has reached the shared drawing limit. Export the drawing, then continue on another page."
    public var errorDescription: String? {rawValue}
}
public struct NativeCommit: Codable {
    public var session: String, sequence: Int, strokes: [PortableStroke], bounds: BoardRect
}
// Coordinates never depend on the current zoom. Rebase shifts the native origin
// and scroll offset by the same amount, preserving the point under the Pencil.
public struct BoardGeometry: Equatable {
    public var originX: Double, originY: Double, width: Double, height: Double
    public init(bounds: BoardRect) {
        originX=2048-bounds.x;originY=2048-bounds.y;width=max(8192,bounds.width+4096);height=max(8192,bounds.height+4096)
    }
    public func world(x: Double,y: Double) -> [Double] {[x-originX,y-originY]}
    public mutating func grow(left: Double,top: Double,right: Double,bottom: Double) {
        originX += left;originY += top;width += left+right;height += top+bottom
    }
}
