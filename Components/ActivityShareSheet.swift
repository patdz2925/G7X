import SwiftUI
import UIKit

struct ShareableURLGroup: Identifiable {
    let id = UUID()
    let urls: [URL]
}

/// Wraps UIKit's `UIActivityViewController` for sharing single or batch exported full-resolution image files.
struct ActivityShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
