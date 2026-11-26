import SwiftUI
import UIKit
import UniformTypeIdentifiers

@main struct NoesisApp: App {
    var body: some Scene {
        WindowGroup { NoesisHome().preferredColorScheme(.dark) }
    }
}

private struct NoesisHome: View {
    @State private var books = [LocalBook]()
    @State private var selected: LocalBook?
    @State private var importing = false
    @State private var naming = false
    @State private var title = ""
    @State private var issue: String?
    @State private var exported: URL?
    @State private var exporting = false
    @State private var connecting = false
    var body: some View {
        NavigationStack {
            List {
                Section("On this iPad") {
                    ForEach(books) { book in Button(book.title){selected=book} }
                    Button("New notebook",systemImage:"plus"){title="";naming=true}
                }
                Section {
                    Button("Import saved writing pad"){importing=true}
                    NavigationLink("Learning graph"){HistoryView(books:books)}
                    Button("Export notebooks to Files"){do{exported=try LocalLibrary.export();exporting=true}catch{issue=error.localizedDescription}}
                    Button("Tutor connection"){connecting=true}
                }
                if let issue {Text(issue)}
            }.navigationTitle("Noesis")
        }.onAppear{do{books=try LocalLibrary.books()}catch{issue=error.localizedDescription}}
        .fullScreenCover(item:$selected){book in LocalPaperHost(book:book){selected=nil}.ignoresSafeArea()}
        .alert("New notebook",isPresented:$naming){
            TextField("Notebook name",text:$title)
            Button("Create"){do{let book=try LocalLibrary.add(title.trimmingCharacters(in:.whitespacesAndNewlines));books=try LocalLibrary.books();selected=book}catch{issue=error.localizedDescription}}.disabled(title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            Button("Cancel",role:.cancel){}
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.json]) {result in
            do {let book=try LocalLibrary.importPad(from:result.get());books=try LocalLibrary.books();selected=book}
            catch {if (error as NSError).code != NSUserCancelledError{issue=error.localizedDescription}}
        }
        .sheet(isPresented:$connecting){TutorConnectionView()}
        .sheet(isPresented:$exporting,onDismiss:{if let exported{try? FileManager.default.removeItem(at:exported.deletingLastPathComponent())};exported=nil}){if let exported{LibraryExport(folder:exported)}}
    }
}

private struct LocalPaperHost: UIViewControllerRepresentable {
    let book: LocalBook
    let close: () -> Void

    func makeUIViewController(context: Context) -> UIViewController {
        let paper = BoardRect(x: 0, y: 0, width: 800, height: 1080)
        let packet = PagePacket(
            version: 1, session: UUID().uuidString, fingerprint: String(repeating: "0", count: 64),
            key: book.id, title: book.title, page: 1,
            content: PageContent(notes: "", strokes: [], bounds: paper),
            source: SourceSize(width: paper.width, height: paper.height), image: "data:image/png;base64,"
        )
        do {
            let board = try PencilBoardController(packet: packet, commit: nil, localPaper: true, close: close)
            return try StudyWorkspace(board:board,packet:packet,localTutor:try? TutorConnection.load())
        } catch {
            let fallback = UIHostingController(rootView: VStack(spacing: 16) {
                Text("The writing pad could not open").font(.headline)
                Text(error.localizedDescription).foregroundStyle(.secondary)
                Button("Back to Noesis", action: close)
            }.padding())
            return UINavigationController(rootViewController: fallback)
        }
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {}
}
