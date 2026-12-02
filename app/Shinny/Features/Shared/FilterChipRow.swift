import Horizon
import SwiftUI

/// One choice in a `FilterChipRow`: its words, and a dot in the colour it stands for, if it stands
/// for one.
struct FilterChip<ID: Hashable & Sendable>: Identifiable, Sendable {
    var id: ID
    var label: String
    var dot: Color?

    init(id: ID, label: String, dot: Color? = nil) {
        self.id = id
        self.label = label
        self.dot = dot
    }
}

/// A row of filters that scrolls sideways: a pick of one (`single`) or of several (`multi`).
/// Each chip is a capsule of words, `FilterChipStyle.font`, after an 8pt dot when it stands for a
/// colour. At rest it's on `SystemFill.field`. Picked, it's held, as an active chip is: the page's
/// ink at 18% under a 1pt ring of it at 60% (`ChipStyle.activeFill`, `activeRing`), never the
/// accent. The words are the same either way, so VoiceOver hears the pick as selected and colour is
/// never alone. Each chip is 34pt tall in a 44pt touch target; the row starts `inset` in from its
/// edge, so its first chip lines up with the page's text and the rest scroll under the edge.
struct FilterChipRow<ID: Hashable & Sendable>: View {
    enum Selection: Sendable {
        case single, multi
    }

    var chips: [FilterChip<ID>]
    @Binding var picked: Set<ID>
    var selection: Selection
    var label: Text
    var inset: CGFloat

    init(_ chips: [FilterChip<ID>], picked: Binding<Set<ID>>, selection: Selection = .single,
                label: Text, inset: CGFloat = 0) {
        self.chips = chips
        self._picked = picked
        self.selection = selection
        self.label = label
        self.inset = inset
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: FilterChipStyle.spacing) {
                ForEach(chips) { chip in
                    let on = picked.contains(chip.id)
                    Button {
                        picked = FilterChipStyle.toggled(picked, chip.id, selection)
                    } label: {
                        HStack(spacing: FilterChipStyle.dotGap) {
                            if let dot = chip.dot {
                                Circle().fill(dot).frame(width: FilterChipStyle.dot, height: FilterChipStyle.dot)
                            }
                            Text(chip.label)
                                .font(FilterChipStyle.font)
                                .foregroundStyle(PageInk.primary)
                                .lineLimit(1)
                                .fixedSize()
                        }
                        .padding(.horizontal, FilterChipStyle.padding)
                        .frame(minHeight: FilterChipStyle.height)
                        .background(Capsule().fill(FilterChipStyle.fill(on)))
                        .overlay(Capsule().strokeBorder(FilterChipStyle.ring(on), lineWidth: ChipStyle.activeRing))
                        .frame(minHeight: PillButtonStyle.touchTarget)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressDimStyle())
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .animation(Motion.hover, value: on)
                }
            }
            .padding(.horizontal, inset)
        }
        .scrollClipDisabled()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

