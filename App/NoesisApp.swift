import SwiftUI
import UIKit
import UniformTypeIdentifiers

#if !NOESIS_UI_QA
@main struct NoesisApp: App {
    var body: some Scene {
        WindowGroup { NoesisHome() }
    }
}
#endif

struct NoesisHome: View {
    private enum ImportKind {
        case handout, backup, pad
        var types: [UTType] {
            switch self {
            case .handout: return [.pdf, .image, .plainText]
            case .backup: return [.folder]
            case .pad: return [.json]
            }
        }
    }

    @State private var books: [LocalBook]
    @State private var overview: LibraryOverview
    @State private var selected: LocalBook?
    @State private var reviewProblemID: String?
    @State private var importing = false
    @State private var importKind = ImportKind.handout
    @State private var naming = false
    @State private var title = ""
    @State private var notice: String?
    @State private var exported: URL?
    @State private var exporting = false
    @State private var connecting = false
    @State private var showingHistory = false
    private let preview: Bool
    private let lastBookKey = "study.lastNotebookID"

    init() {
        preview = false
        _books = State(initialValue: [])
        _overview = State(initialValue: LibraryOverview())
    }

    #if NOESIS_UI_QA
    init(previewBooks: [LocalBook], previewOverview: LibraryOverview) {
        preview = true
        _books = State(initialValue: previewBooks)
        _overview = State(initialValue: previewOverview)
    }
    #endif

    private var otherBooks: [LocalBook] {
        books.filter { $0.id != overview.lastBook?.id && $0.id != LocalBook.pad.id }
    }

    var body: some View {
        NavigationStack {
            List {
                if let book = overview.lastBook {
                    Section("Continue studying") {
                        Button { open(book) } label: {
                            HStack(spacing: 16) {
                                Group {
                                    if let image = overview.thumbnail {
                                        Image(uiImage: image).resizable().scaledToFit()
                                    } else {
                                        Image(systemName: "book.closed").font(.title).foregroundStyle(.secondary)
                                    }
                                }
                                .frame(width: 64, height: 76)
                                .background(Color(uiColor: .secondarySystemGroupedBackground))
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(book.title).font(.headline)
                                    if let problem = overview.lastProblem, !problem.isEmpty {
                                        Text(problem).font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
                                    }
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 6).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens your notebook at the current problem")
                    }
                }
                if let review = overview.nextReview {
                    Section("Ready for review") {
                        Button { open(review.book, reviewing: review.problemID) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Label("Retry a problem", systemImage: "arrow.counterclockwise").font(.headline)
                                Text(review.prompt).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                    }
                }
                Section {
                    Button("Open a handout", systemImage: "doc.badge.plus") { choose(.handout) }
                    if overview.lastBook == nil {
                        Button("Try a sample", systemImage: "pencil.and.outline") { open(.pad) }
                    }
                } footer: {
                    if overview.lastBook == nil {
                        Text("Choose a PDF, image, or text file. Your notebook stays on this iPad.")
                    }
                }
                if !otherBooks.isEmpty {
                    Section("Your notebooks") {
                        ForEach(otherBooks) { book in
                            Button(book.title) { open(book) }
                        }
                    }
                }
            }
            .navigationTitle("Noesis")
            .navigationDestination(isPresented: $showingHistory) { HistoryView(books: books) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("New blank notebook", systemImage: "square.and.pencil") { title = ""; naming = true }
                        if overview.lastBook != nil && overview.lastBook?.id != LocalBook.pad.id {
                            Button("Open writing pad", systemImage: "pencil.and.outline") { open(.pad) }
                        }
                        Button("Learning graph", systemImage: "point.3.connected.trianglepath.dotted") { showingHistory = true }
                        Button("Tutor connection", systemImage: "link") { connecting = true }
                        Divider()
                        ShareLink(item: Self.inviteURL) { Label("Invite someone to Noesis", systemImage: "person.badge.plus") }
                        Button("Back up notebooks", systemImage: "square.and.arrow.up") { backUp() }
                        Button("Restore a backup", systemImage: "square.and.arrow.down") { choose(.backup) }
                        Button("Import saved writing pad", systemImage: "doc") { choose(.pad) }
                    } label: {
                        Label("Library actions", systemImage: "ellipsis.circle")
                    }
                }
            }
        }
        .onAppear { refresh() }
        .fullScreenCover(item: $selected, onDismiss: refresh) { book in
            LocalPaperHost(book: book, initialReviewProblemID: reviewProblemID) { selected = nil }.ignoresSafeArea()
        }
        .alert("New notebook", isPresented: $naming) {
            TextField("Notebook name", text: $title)
            Button("Create") {
                do { open(try LocalLibrary.add(title.trimmingCharacters(in: .whitespacesAndNewlines))) }
                catch { notice = error.localizedDescription }
            }.disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel", role: .cancel) {}
        }
        .alert("Noesis", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK") { notice = nil }
        } message: { Text(notice ?? "") }
        .fileImporter(isPresented: $importing, allowedContentTypes: importKind.types) { result in
            do {
                let url = try result.get()
                switch importKind {
                case .handout: open(try LocalLibrary.importHandout(from: url, into: LocalLibrary.root()))
                case .pad: open(try LocalLibrary.importPad(from: url))
                case .backup:
                    _ = try LocalLibrary.restore(from: url, into: LocalLibrary.root())
                    refresh()
                    notice = "Your backup has been restored."
                }
            } catch {
                if (error as NSError).code != NSUserCancelledError { notice = error.localizedDescription }
            }
        }
        .sheet(isPresented: $connecting) { TutorConnectionView() }
        .sheet(isPresented: $exporting, onDismiss: {
            if let exported { try? FileManager.default.removeItem(at: exported.deletingLastPathComponent()) }
            exported = nil
        }) { if let exported { LibraryExport(folder: exported) } }
    }

    private func open(_ book: LocalBook, reviewing problemID: String? = nil) {
        reviewProblemID = problemID
        if !preview { UserDefaults.standard.set(book.id, forKey: lastBookKey) }
        selected = book
    }

    private func choose(_ kind: ImportKind) {
        importKind = kind
        importing = true
    }

    private func backUp() {
        do { exported = try LocalLibrary.export(); exporting = true }
        catch { notice = error.localizedDescription }
    }

    private func refresh() {
        guard !preview else { return }
        do {
            books = try LocalLibrary.books()
            overview = try LocalLibrary.overview(books: books, root: LocalLibrary.root(), preferredID: UserDefaults.standard.string(forKey: lastBookKey) ?? "")
        } catch { notice = error.localizedDescription }
    }

    private static var inviteURL: URL {
        if let configured = Bundle.main.object(forInfoDictionaryKey: "NoesisTestFlightInviteURL") as? String,
           configured.range(of: #"^https://testflight\.apple\.com/join/[A-Za-z0-9]+$"#, options: .regularExpression) != nil,
           let url = URL(string: configured) {
            return url
        }
        return URL(string: "https://github.com/lovefrosty/noesis-study-app/releases/latest")!
    }
}

private struct LocalPaperHost: UIViewControllerRepresentable {
    let book: LocalBook
    let initialReviewProblemID: String?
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
            return try StudyWorkspace(board:board,packet:packet,localTutor:try? TutorConnection.load(), initialReviewProblemID:initialReviewProblemID)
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
