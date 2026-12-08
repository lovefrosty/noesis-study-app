import Foundation
import PDFKit
import UIKit

@main struct LibraryCheck {
    @MainActor static func main() throws {
        let fm = FileManager.default
        let scratch = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: scratch) }
        let root = scratch.appendingPathComponent("Library")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let empty = LocalLibrary.overview(books: try LocalLibrary.books(in: root), root: root, preferredID: "")
        precondition(empty.lastBook == nil && empty.nextReview == nil)

        let file = scratch.appendingPathComponent("Practice.pdf")
        let original = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 300, height: 420)).pdfData { pdf in
            for page in 1...2 {
                pdf.beginPage()
                ("Exercise \(page)" as NSString).draw(at: CGPoint(x: 24, y: 24), withAttributes: [.font: UIFont.systemFont(ofSize: 20)])
            }
        }
        try original.write(to: file)
        let book = try LocalLibrary.importHandout(from: file, into: root)
        let folder = root.appendingPathComponent("Study/" + book.digest)
        let saved = try Data(contentsOf: folder.appendingPathComponent("References/Practice.pdf"))
        precondition(saved == original)
        let pdf = PDFDocument(url: folder.appendingPathComponent("reference.pdf"))
        precondition(pdf?.pageCount == 2)

        let problems: [[String: Any]] = [
            ["id": "earlier", "prompt": "Estimate the slope.", "review": ["due": 10, "completed": false]],
            ["id": "current", "prompt": "Explain the intercept.", "review": ["due": 1, "completed": true]],
            ["id": "future", "prompt": "Read the axes.", "review": ["due": 9_999, "completed": false]]
        ]
        let evidence: [String: Any] = [
            "action": "hint", "origin": "private tutor", "assistance": "assisted", "session": "study",
            "problem": "current", "page": book.id, "documentPage": 2, "revision": 4,
            "policy": ["version": "test", "skill": "hint"],
            "crop": ["hash": "sample", "revision": 4, "rect": ["x": 2.0, "y": 4.0, "width": 8.0, "height": 6.0]]
        ]
        let graph: [String: Any] = [
            "version": 1, "nodes": [["id": "turn", "kind": "hint", "label": "Read the slope", "evidence": evidence]],
            "edges": [["from": "current", "to": "earlier", "kind": "reviewOf", "cue": "changed example"]]
        ]
        let session: [String: Any] = ["version": 1, "session": "study", "key": book.id, "index": 1, "problems": problems, "graph": graph]
        let state = try JSONSerialization.data(withJSONObject: session)
        try state.write(to: folder.appendingPathComponent("session.json"))
        try Data(#"{"page":1}"#.utf8).write(to: folder.appendingPathComponent("reference-position.json"))
        let list = try LocalLibrary.books(in: root)
        let overview = LocalLibrary.overview(books: list, root: root, preferredID: "", now: Date(timeIntervalSince1970: 1))
        precondition(overview.lastBook?.id == book.id && overview.lastProblem == "Explain the intercept.")
        precondition(overview.nextReview?.problemID == "earlier" && overview.thumbnail != nil)
        let preferred = LocalLibrary.overview(books: list, root: root, preferredID: LocalBook.pad.id)
        precondition(preferred.lastBook?.id == LocalBook.pad.id)

        let backup = try LocalLibrary.export(books: list, root: root)
        defer { try? fm.removeItem(at: backup.deletingLastPathComponent()) }
        for graphFile in [backup.appendingPathComponent("learning-graph.json"), backup.appendingPathComponent(book.id + "/learning-graph.json")] {
            let recovered = try JSONDecoder().decode(HistoryGraph.self, from: Data(contentsOf: graphFile))
            let receipt = recovered.nodes.first?.evidence
            precondition(receipt?.policy.skill == "hint" && receipt?.crop?.revision == 4 && receipt?.documentPage == 2)
            precondition(recovered.edges.first?.cue == "changed example")
        }
        let target = scratch.appendingPathComponent("Restored")
        _ = try LocalLibrary.restore(from: backup, into: target)
        let restored = try LocalLibrary.restore(from: backup, into: target)
        let restoredFolder = target.appendingPathComponent("Study/" + book.digest)
        let restoredState = try Data(contentsOf: restoredFolder.appendingPathComponent("session.json"))
        let restoredOriginal = try Data(contentsOf: restoredFolder.appendingPathComponent("References/Practice.pdf"))
        precondition(restored.count == 2 && restoredState == state && restoredOriginal == original)
        let newLocal = Data("A later annotation".utf8)
        let changed = restoredFolder.appendingPathComponent("annotated.txt")
        try newLocal.write(to: changed)
        do {
            _ = try LocalLibrary.restore(from: backup, into: target)
            preconditionFailure("Restore replaced divergent work")
        } catch {}
        let retained = try Data(contentsOf: changed)
        precondition(retained == newLocal)

        let bad = scratch.appendingPathComponent("Broken.pdf")
        try Data("This is not a PDF".utf8).write(to: bad)
        do {
            _ = try LocalLibrary.importHandout(from: bad, into: root)
            preconditionFailure("An invalid handout became a notebook")
        } catch {}
        let finalList = try LocalLibrary.books(in: root)
        let folders = try fm.contentsOfDirectory(at: root.appendingPathComponent("Study"), includingPropertiesForKeys: nil)
        precondition(finalList.count == 2 && folders.count == 1)
        print("Native library passed: first run, real PDF, original bytes, resume problem and thumbnail, earliest due review, backup restore twice, divergent local work and malformed import rollback.")
    }
}
