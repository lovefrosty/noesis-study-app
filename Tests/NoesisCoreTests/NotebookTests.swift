import XCTest
@testable import NoesisCore
final class NotebookTests: XCTestCase {
    func sample() -> PageContent {PageContent(notes:"A derivation",strokes:[PortableStroke(id:"s",tool:"pen",color:"#263348",width:2.5,points:[[-20,0,0.5],[20,80,0.5]])],bounds:BoardRect(x:-100,y:-100,width:800,height:1000))}
    func testPortableInkRoundTripAndNegativeMargins() throws {
        let page=try sample().validated(),data=try JSONEncoder().encode(page)
        XCTAssertEqual(try JSONDecoder().decode(PageContent.self,from:data).validated(),page)
    }
    func testInvalidCoordinatesAndExcessInkAreRejected() throws {
        for p in [[0.0,0,2],[Double.nan,0,0.5],[0,Double.infinity,0.5],[900,0,0.5]] {
            var page=sample();page.strokes[0].points=[p];XCTAssertThrowsError(try page.validated())
        }
        var page=sample();page.strokes[0].points=Array(repeating:[0,0,0.5],count:80001)
        XCTAssertThrowsError(try page.validated())
    }
    func testExpandAroundSourceNeverMovesInk() {
        let page=sample(),next=page.bounds.including([[-3000,-2000,0.5],[9000,10000,0.5]])
        XCTAssertTrue(next.contains([-3000,-2000,0.5]));XCTAssertTrue(next.contains([9000,10000,0.5]));XCTAssertTrue(next.contains(page.strokes[0].points[0]))
    }
    func testNativeRebasePreservesWorldAndScreenCoordinatesAtAnyZoom() {
        for scale in [0.03,0.5,1.0,6.0] {
            var g=BoardGeometry(bounds:sample().bounds)
            let p=[g.originX+120,g.originY+80],offset=[250.0,400.0],screen=[p[0]*scale-offset[0],p[1]*scale-offset[1]]
            g.grow(left:2048,top:2048,right:0,bottom:0)
            XCTAssertEqual(g.world(x:p[0]+2048,y:p[1]+2048),[120,80])
            XCTAssertEqual((p[0]+2048)*scale-(offset[0]+2048*scale),screen[0],accuracy:1e-8)
            XCTAssertEqual((p[1]+2048)*scale-(offset[1]+2048*scale),screen[1],accuracy:1e-8)
        }
    }
    func testBoundsStayWithinSharedWebLimit() throws {
        let b=sample().bounds.including([[-999999,-999999,0.5],[999999,999999,0.5]])
        XCTAssertEqual(b.x,-1_000_000);XCTAssertEqual(b.y,-1_000_000);XCTAssertEqual(b.width,2_000_000)
    }
}
