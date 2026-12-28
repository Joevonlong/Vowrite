import Foundation
#if os(iOS)
import UIKit
#endif

/// Resolve processed SwiftPM files in each target's embedded kit bundle.
public enum VowriteBrand {
    #if os(iOS)
    // The PNG is a standalone resource. SwiftUI's named lookup expects an asset catalog.
    public static let badge: UIImage? = VowriteResources.bundle
        .url(forResource: "VowriteBadge", withExtension: "png")
        .flatMap { UIImage(contentsOfFile: $0.path) }
    #elseif os(macOS)
    public static let menuTemplate = VowriteResources.bundle
        .url(forResource: "VowriteTemplate", withExtension: "png")
    #endif
}
