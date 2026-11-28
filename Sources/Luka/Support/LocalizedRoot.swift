import LukaKit
import SwiftUI

/// Rebuilds its content when the interface language changes.
struct LocalizedRoot<Content: View>: View {
    @State private var localizer = Localizer.shared
    @ViewBuilder let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        content().id(localizer.language)
    }
}
