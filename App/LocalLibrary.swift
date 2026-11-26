import SwiftUI
import PencilKit
import CryptoKit
import UniformTypeIdentifiers

struct LocalBook: Codable, Identifiable {
    let id: String
    let title: String
    static let pad = LocalBook(id: "local-writing-pad", title: "Writing pad")
    var digest: String { SHA256.hash(data: Data(id.utf8)).map { String(format:"%02x",$0) }.joined() }
}

enum LocalLibrary {
    static func root() throws -> URL {
        var url = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true).appendingPathComponent("Noesis", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try url.setResourceValues(flags)
        return url
    }
    static func books() throws -> [LocalBook] {
        let file = try root().appendingPathComponent("notebooks.json")
        guard FileManager.default.fileExists(atPath: file.path) else { return [.pad] }
        return try JSONDecoder().decode([LocalBook].self, from: Data(contentsOf:file))
    }
    static func add(_ title:String) throws -> LocalBook {
        let book = LocalBook(id:UUID().uuidString, title:title)
        let list = try books() + [book]
        try JSONEncoder().encode(list).write(to:root().appendingPathComponent("notebooks.json"), options:.atomic)
        return book
    }
    static func importPad(from url:URL)throws -> LocalBook {
        let scoped=url.startAccessingSecurityScopedResource()
        defer{if scoped{url.stopAccessingSecurityScopedResource()}}
        var draft=try JSONDecoder().decode(NativeDraft.self,from:Data(contentsOf:url))
        try draft.packet.validate()
        _ = try PKDrawing(data:draft.drawing)
        let book=LocalBook(id:UUID().uuidString,title:draft.packet.title+" (imported)")
        guard draft.packet.key==LocalBook.pad.id || UUID(uuidString:draft.packet.key) != nil,
              draft.packet.fingerprint==String(repeating:"0",count:64),draft.fingerprint==draft.packet.fingerprint else{throw NotebookError.invalidPage}
        draft.packet.key=book.id;draft.packet.title=book.title
        let store=try DraftStore()
        try store.save(draft)
        do {
            try JSONEncoder().encode(books()+[book]).write(to:root().appendingPathComponent("notebooks.json"),options:.atomic)
        }catch{try? FileManager.default.removeItem(at:store.url(book.id));throw error}
        return book
    }
    static func study(_ book:LocalBook) throws -> URL { try root().appendingPathComponent("Study/"+book.digest) }
    static func graph(_ book:LocalBook) throws -> HistoryGraph? {
        return try readGraph(in:study(book))
    }
    private static func readGraph(in folder:URL) throws -> HistoryGraph? {
        let file = folder.appendingPathComponent("session.json")
        guard FileManager.default.fileExists(atPath:file.path) else {return nil}
        struct Record:Decodable { let graph:HistoryGraph? }
        return try JSONDecoder().decode(Record.self,from:Data(contentsOf:file)).graph
    }
    static func export() throws -> URL {
        try export(books:books(),root:root())
    }
    static func export(books list:[LocalBook],root:URL) throws -> URL {
        let store=try DraftStore(directory:root.appendingPathComponent("Drafts"))
        var graphs:[HistoryGraph]=[]
        let files = FileManager.default
        let staging = files.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("Noesis export")
        try files.createDirectory(at:staging,withIntermediateDirectories:true)
        do {
            try JSONEncoder().encode(list).write(to:staging.appendingPathComponent("notebooks.json"))
            for book in list {
                guard book.id==LocalBook.pad.id || UUID(uuidString:book.id) != nil else{throw NotebookError.invalidPage}
                let target = staging.appendingPathComponent(book.id)
                try files.createDirectory(at:target,withIntermediateDirectories:true)
                let folder = root.appendingPathComponent("Study/"+book.digest)
                if files.fileExists(atPath:folder.path) {
                    try files.copyItem(at:folder,to:target.appendingPathComponent("study"))
                    if let graph = try readGraph(in:target.appendingPathComponent("study")) {
                        graphs.append(graph)
                        let encoder = JSONEncoder();encoder.outputFormatting = [.prettyPrinted,.sortedKeys]
                        try encoder.encode(graph).write(to:target.appendingPathComponent("learning-graph.json"))
                    }
                }
                let draft = store.url(book.id)
                if files.fileExists(atPath:draft.path) {
                    try files.copyItem(at:draft,to:target.appendingPathComponent("ink.json"))
                    let saved=try JSONDecoder().decode(NativeDraft.self,from:Data(contentsOf:target.appendingPathComponent("ink.json")))
                    do {
                        let drawing=try PKDrawing(data:saved.drawing)
                        if !drawing.strokes.isEmpty {
                            let bounds=drawing.bounds.insetBy(dx:-10,dy:-10)
                            let scale=min(2,2048/max(bounds.width,bounds.height))
                            if let image=drawing.image(from:bounds,scale:scale).pngData(){
                                try image.write(to:target.appendingPathComponent("handwriting.png"))
                            }
                        }
                    }
                }
            }
            let combined=HistoryGraph.combined(graphs)
            let encoder=JSONEncoder()
            encoder.outputFormatting=[.sortedKeys,.prettyPrinted]
            try encoder.encode(combined).write(to:staging.appendingPathComponent("learning-graph.json"))
            return staging
        } catch {try? files.removeItem(at:staging.deletingLastPathComponent());throw error}
    }
}

struct HistoryGraph:Codable {
    struct Node:Codable, Identifiable {let id,kind,label:String;let at,origin,assistance:String?;let revision:Int?;let due:Double?;let completed:Bool?}
    struct Edge:Codable,Hashable {let from,to,kind:String}
    static func combined(_ graphs:[HistoryGraph])->HistoryGraph {
        var seen=Set<String>()
        let nodes=graphs.flatMap{$0.nodes}.filter{seen.insert($0.id).inserted}
        return HistoryGraph(version:1,nodes:nodes,edges:graphs.flatMap{$0.edges})
    }
    let version:Int
    let nodes:[Node]
    let edges:[Edge]
}

struct HistoryView:View {
    let books:[LocalBook]
    @State private var graphs:[String:HistoryGraph] = [:]
    @State private var issue:String?
    var body:some View {
        List {
            if let issue {Text(issue)}
            let combined=HistoryGraph.combined(books.compactMap{graphs[$0.id]})
            let topics=combined.nodes.filter{$0.kind=="topic"}
            if !topics.isEmpty {
                Section("Topics") {
                    ForEach(topics){node in NavigationLink(node.label){GraphNodeView(graph:combined,node:node)}}
                }
            }
            ForEach(books) { book in
                Section(book.title) {
                    if let graph=graphs[book.id] {
                        ForEach(graph.nodes.filter{$0.kind=="problem"}) { node in
                            NavigationLink(node.label) { GraphNodeView(graph:combined,node:node) }
                        }
                    } else {Text("Open this notebook to start its history.").foregroundStyle(.secondary)}
                }
            }
        }.navigationTitle("Learning graph").onAppear {
            do {for book in books {graphs[book.id]=try LocalLibrary.graph(book)}} catch {issue=error.localizedDescription}
        }
    }
}
private struct GraphNodeView:View {
    let graph:HistoryGraph
    let node:HistoryGraph.Node
    var body:some View {
        List {
            Section {
                GeometryReader { bounds in
                    let center=CGPoint(x:bounds.size.width/2,y:104)
                    let edges=graph.edges.filter{$0.from==node.id || $0.to==node.id}
                    let neighbors=edges.prefix(6).compactMap{edge in graph.nodes.first{$0.id==(edge.from==node.id ? edge.to:edge.from)}}
                    ZStack {
                        ForEach(Array(neighbors.enumerated()),id:\.offset) { index,other in
                            let angle=Double(index)*2*Double.pi/Double(max(1,neighbors.count))-Double.pi/2
                            let point=CGPoint(x:center.x+cos(angle)*max(0,center.x-52),y:center.y+sin(angle)*80)
                            Path{line in line.move(to:center);line.addLine(to:point)}.stroke(Color.secondary.opacity(0.5),lineWidth:1)
                            NavigationLink {GraphNodeView(graph:graph,node:other)} label:{
                                Text(other.kind=="session" ? "Study session":other.label).font(.caption2).lineLimit(2).frame(width:90).padding(4).background(.thinMaterial,in:Capsule())
                            }.buttonStyle(.plain).position(point)
                        }
                        Text(node.kind).font(.caption.bold()).padding(6).background(.tint,in:Capsule()).position(center)
                    }
                }.frame(height:208)
            }
            Section(node.kind) {Text(node.label);if let at=node.at {Text(at)};if let origin=node.origin {Text(origin)};if let assistance=node.assistance {Text(assistance)}}
            Section("Connections") {
                ForEach(graph.edges.filter{$0.from==node.id || $0.to==node.id},id:\.self){ edge in
                    if let other=graph.nodes.first(where:{$0.id==(edge.from==node.id ? edge.to:edge.from)}) {
                        NavigationLink { GraphNodeView(graph:graph,node:other) } label:{
                            VStack(alignment:.leading){Text(other.label);Text((edge.from==node.id ? "→ " : "← ")+edge.kind+" · "+other.kind).font(.caption)}
                        }
                    }
                }
            }
        }.navigationTitle("Learning evidence")
    }
}

struct LibraryExport: UIViewControllerRepresentable {
    let folder:URL
    func makeUIViewController(context:Context)->UIDocumentPickerViewController {
        UIDocumentPickerViewController(forExporting:[folder],asCopy:true)
    }
    func updateUIViewController(_ controller:UIDocumentPickerViewController,context:Context){}
}
