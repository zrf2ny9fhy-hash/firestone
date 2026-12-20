import SwiftUI

/// A page-level ScrollView whose scroll indicator sits on the window border:
/// the scroll container bleeds 24pt into the page's trailing padding, while
/// the content keeps the same 24pt trailing inset as before.
struct FSPageScroll<Content: View>: View {
    let axes: Axis.Set
    let content: Content

    init(_ axes: Axis.Set = .vertical, @ViewBuilder content: () -> Content) {
        self.axes = axes
        self.content = content()
    }

    var body: some View {
        ScrollView(axes) {
            content.padding(.trailing, 24)
        }
        .padding(.trailing, -24)
    }
}
