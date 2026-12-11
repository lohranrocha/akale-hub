import AppKit
import SwiftUI

/// O logo do Akale Hub: o mesmo ícone do Dock.
struct AppLogo: View {
    let size: CGFloat

    var body: some View {
        Image(nsImage: NSApp.applicationIconImage)
            .resizable()
            .frame(width: size, height: size)
            .accessibilityLabel("Akale Hub")
    }
}
