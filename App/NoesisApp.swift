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

    private var featuredBook: LocalBook { overview.lastBook ?? .pad }

    private var cover: some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: "book.pages").font(.title2)
            Spacer(minLength: 0)
            if let image = overview.thumbnail {
                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 76)
            } else if overview.lastBook == nil {
                Canvas { context, size in
                    let origin=CGPoint(x:9,y:size.height-8)
                    var axes=Path()
                    axes.move(to:CGPoint(x:origin.x,y:1));axes.addLine(to:origin)
                    axes.addLine(to:CGPoint(x:size.width-2,y:origin.y))
                    context.stroke(axes,with:.color(Color(uiColor:StudyAppearance.graphite)),lineWidth:1.5)
                    let p=CGPoint(x:size.width*0.62,y:size.height*0.24)
                    context.fill(Path(ellipseIn:CGRect(x:p.x-3,y:p.y-3,width:6,height:6)),with:.color(Color(uiColor:StudyAppearance.royal)))
                    context.draw(Text("P").font(.caption),at:CGPoint(x:p.x+11,y:p.y-3))
                }.frame(height:60)
            } else {
                Text(featuredBook.title).font(.system(.title3,design:.serif,weight:.semibold)).lineLimit(3)
            }
            Rectangle().frame(height: 1).opacity(0.35)
        }
        .foregroundStyle(Color(uiColor: StudyAppearance.deep))
        .padding(16).padding(.leading, 7)
        .frame(width: 132, height: 162, alignment: .leading)
        .background(Color(uiColor: StudyAppearance.snow))
        .overlay(alignment: .leading) {
            Rectangle().fill(StudyAppearance.accent).frame(width: 6).padding(.leading, 6)
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .shadow(color: .black.opacity(0.15), radius: 8, y: 5)
        .accessibilityHidden(true)
    }

    private var featuredText: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(overview.lastBook == nil ? "Sample notebook" : "Continue studying")
                .font(.subheadline.weight(.medium)).foregroundStyle(StudyAppearance.accent)
            Text(overview.lastBook == nil ? "Find the closest point" : featuredBook.title)
                .font(.system(.largeTitle, design: .serif, weight: .medium)).fixedSize(horizontal: false, vertical: true)
            if let prompt = overview.lastProblem, !prompt.isEmpty {
                Text(prompt).font(.body).foregroundStyle(StudyAppearance.accent).lineLimit(3)
            }
            Label(overview.lastBook == nil ? "Try a sample" : "Open notebook", systemImage: "arrow.right")
                .labelStyle(.titleAndIcon).font(.headline).padding(.top, 8)
        }
    }

    private var featuredNotebook: some View {
        Button { open(featuredBook) } label: {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 30) {
                    cover
                    featuredText.frame(minWidth: 216, maxWidth: .infinity, alignment: .leading)
                }
                featuredText.frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(24).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(LinearGradient(colors: [StudyAppearance.librarySurface, Color(uiColor: StudyAppearance.deep)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(StudyAppearance.accent.opacity(0.32)) }
        .accessibilityHint("Opens the notebook for writing")
    }

    private func libraryRow(_ title: String, symbol: String, detail: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol).foregroundStyle(StudyAppearance.accent).frame(width: 26)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline)
                    if let detail {Text(detail).font(.subheadline).foregroundStyle(StudyAppearance.accent)}
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
            }
            .frame(minHeight: 48).padding(.horizontal, 14).padding(.vertical, 6).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Study library").font(.system(.largeTitle, design: .serif, weight: .semibold))
                            .accessibilityAddTraits(.isHeader)
                        Label("Stored on this iPad", systemImage: "internaldrive")
                            .font(.subheadline).foregroundStyle(StudyAppearance.accent)
                    }
                    Button { choose(.handout) } label: {
                        Label("Open a handout", systemImage: "doc.badge.plus")
                            .font(.headline).padding(.horizontal, 18).frame(minHeight: 46)
                    }.buttonStyle(.plain)
                        .foregroundStyle(Color(uiColor: StudyAppearance.deep))
                        .background(StudyAppearance.accent, in: Capsule())
                        .accessibilityHint("Choose a PDF, image or text file")
                    featuredNotebook
                    if let review = overview.nextReview {
                        libraryRow("Retry a problem", symbol: "arrow.counterclockwise", detail: review.prompt) {
                            open(review.book, reviewing: review.problemID)
                        }.background(StudyAppearance.librarySurface, in: RoundedRectangle(cornerRadius: 12))
                    }
                    if !otherBooks.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Your notebooks").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                            ForEach(otherBooks) { book in
                                libraryRow(book.title, symbol: "book.closed") { open(book) }
                                Divider().overlay(StudyAppearance.accent.opacity(0.35))
                            }
                        }
                    }
                    libraryRow("Learning graph", symbol: "point.3.connected.trianglepath.dotted",
                               detail: "Topics, attempts and reviews") { showingHistory = true }
                        .background(StudyAppearance.librarySurface, in: RoundedRectangle(cornerRadius: 12))
                }
                .padding(.horizontal, 22).padding(.vertical, 24)
                .frame(maxWidth: 740).frame(maxWidth: .infinity)
            }
            .foregroundStyle(StudyAppearance.foreground)
            .background(StudyAppearance.libraryBackground)
            .navigationTitle("Noesis")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color(uiColor: StudyAppearance.deep), for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .navigationDestination(isPresented: $showingHistory) { HistoryView(books: books) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("New blank notebook", systemImage: "square.and.pencil") { title = ""; naming = true }
                        if overview.lastBook != nil && overview.lastBook?.id != LocalBook.pad.id {
                            Button("Open writing pad", systemImage: "pencil.and.outline") { open(.pad) }
                        }
                        Button("Tutor connection", systemImage: "link") { connecting = true }
                        Divider()
                        ShareLink(item: Self.inviteURL) { Label("Invite someone to Noesis", systemImage: "person.badge.plus") }
                        Button("Back up notebooks", systemImage: "square.and.arrow.up") { backUp() }
                        Button("Restore a backup", systemImage: "square.and.arrow.down") { choose(.backup) }
                        Button("Import saved writing pad", systemImage: "doc") { choose(.pad) }
                    } label: {
                        Label("Library actions", systemImage: "ellipsis.circle").foregroundStyle(StudyAppearance.accent)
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
