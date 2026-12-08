import SwiftUI
import UIKit

/// The shell stays royal blue around light documents. Menus and system sheets
/// keep their native appearance and system contrast settings.
enum StudyAppearance {
    static let royal = UIColor(hex: "#162E70")
    static let deep = UIColor(hex: "#102457")
    static let raised = UIColor(hex: "#243E7E")
    static let silver = UIColor(hex: "#C6CFDF")
    static let snow = UIColor(hex: "#F5F7FC")
    static let paper = UIColor(hex: "#FFFEFB")
    static let graphite = UIColor(hex: "#33415F")
    static let edge = UIColor(hex: "#8799BD")
    static let libraryBackground = Color(uiColor: royal)
    static let librarySurface = Color(uiColor: raised)
    static let accent = Color(uiColor: silver)
    static let foreground = Color(uiColor: snow)
}

extension View {
    func studyListAppearance() -> some View {
        scrollContentBackground(.hidden)
            .background(StudyAppearance.libraryBackground)
            .toolbarBackground(StudyAppearance.libraryBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
    }
}
