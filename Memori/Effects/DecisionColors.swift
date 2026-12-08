import SwiftUI
import MemoriKit

extension Decision {
    func tint(_ theme: Theme) -> Color { self == .delete ? theme.deleteTint : theme.keepTint }
}

/// "1 group" / "3 groups".
func plural(_ n: Int, _ word: String) -> String {
    "\(n) \(word)\(n == 1 ? "" : "s")"
}
