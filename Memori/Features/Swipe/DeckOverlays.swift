import SwiftUI
import MemoriKit

/// Strip above the photo: the small trash size pill (when Settings puts it here) and running video edits.
struct SessionBar: View {
    var trash: SwipeHeader.TrashPill? = nil

    var body: some View {
        HStack {
            if let trash {
                TrashPillButton(pill: trash).font(.caption.weight(.semibold).monospacedDigit())
            }
            Spacer()
            EditJobsPill()
            if trash == nil { Spacer() }
        }
    }
}
