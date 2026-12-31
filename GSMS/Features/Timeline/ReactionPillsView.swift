import GSMSDomain
import SwiftUI

struct ReactionPillsView: View {
    let reactions: [MessageReaction]
    let myParticipantID: String
    let fontScale: Double
    let onToggle: (String) -> Void

    var body: some View {
        ReactionWrapLayout(spacing: 4) {
            ForEach(reactions) { reaction in
                let isSelected = reaction.includes(participantID: myParticipantID)
                Button {
                    onToggle(reaction.emoji)
                } label: {
                    HStack(spacing: 3) {
                        Text(reaction.emoji)
                            .font(.scaled(.caption1, by: fontScale))
                        if reaction.count > 1 {
                            Text("\(reaction.count)")
                                .font(.scaled(.caption2, by: fontScale, weight: .semibold))
                                .monospacedDigit()
                        }
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        Capsule().fill(
                            isSelected ? Color.accentColor.opacity(0.22) : Color(nsColor: .controlBackgroundColor)
                        )
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(isSelected ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(MessagePresentation.reactionLabel(for: reaction, myParticipantID: myParticipantID))
                .accessibilityHint(isSelected ? "Removes your reaction" : "Adds your reaction")
                .help(isSelected ? "Remove \(reaction.emoji)" : "Add \(reaction.emoji)")
            }
        }
    }
}

private struct ReactionWrapLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        return arrange(maxWidth: maxWidth, subviews: subviews).size
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let result = arrange(maxWidth: bounds.width, subviews: subviews)
        for (index, subview) in subviews.enumerated() where index < result.origins.count {
            let origin = result.origins[index]
            subview.place(
                at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y),
                proposal: .unspecified
            )
        }
    }

    private func arrange(
        maxWidth: CGFloat,
        subviews: Subviews
    ) -> (size: CGSize, origins: [CGPoint]) {
        var origins: [CGPoint] = []
        var cursorX: CGFloat = 0
        var cursorY: CGFloat = 0
        var lineHeight: CGFloat = 0
        var totalWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if cursorX > 0 && cursorX + size.width > maxWidth {
                cursorX = 0
                cursorY += lineHeight + spacing
                lineHeight = 0
            }
            origins.append(CGPoint(x: cursorX, y: cursorY))
            cursorX += size.width + spacing
            totalWidth = max(totalWidth, cursorX - spacing)
            lineHeight = max(lineHeight, size.height)
        }
        return (CGSize(width: totalWidth, height: cursorY + lineHeight), origins)
    }
}
