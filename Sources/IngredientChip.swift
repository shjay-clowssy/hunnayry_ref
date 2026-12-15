import SwiftUI
import UIKit

struct IngredientChip: View {
    let ingredient: Ingredient
    let isDimmed: Bool
    let onTap: () -> Void
    let onLifted: () -> Void
    let onMoveTo: (Compartment) -> Void
    let onDragChanged: (CGPoint) -> Void
    let onDragEnded: (CGPoint) -> Void

    @State private var isLifted = false

    private var urgency: Urgency {
        DateRules.urgency(expirationDate: ingredient.expirationDate)
    }

    private var background: Color {
        switch urgency {
        case .red: return .red
        case .orange: return .orange
        case .clear: return .clear
        }
    }

    private var foreground: Color {
        urgency == .clear ? .primary : .white
    }

    var body: some View {
        Text(ingredient.name)
            .font(.subheadline.weight(.semibold))
            .foregroundColor(foreground)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .frame(maxWidth: .infinity, minHeight: 40)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(background)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(urgency == .clear ? Color.gray.opacity(0.7) : background, lineWidth: 1.5)
            )
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .scaleEffect(isLifted ? 1.08 : 1.0)
            .shadow(color: .black.opacity(isLifted ? 0.3 : 0), radius: isLifted ? 8 : 0, y: isLifted ? 4 : 0)
            .opacity(isDimmed ? 0.35 : 1.0)
            .contentShape(RoundedRectangle(cornerRadius: 12))
            .onTapGesture {
                onTap()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(ingredient.name), \(ingredient.compartment.title), \(DateRules.remainingText(expirationDate: ingredient.expirationDate))")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onTap() }
            .accessibilityAction(named: "냉장실로 이동") { onMoveTo(.fridge) }
            .accessibilityAction(named: "냉동실 1로 이동") { onMoveTo(.freezer1) }
            .accessibilityAction(named: "냉동실 2로 이동") { onMoveTo(.freezer2) }
            .highPriorityGesture(
                LongPressGesture(minimumDuration: 2.0, maximumDistance: 20)
                    .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
                    .onChanged { value in
                        switch value {
                        case .first(true):
                            if !isLifted {
                                isLifted = true
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                onLifted()
                            }
                        case .second(true, let drag):
                            if let drag {
                                onDragChanged(drag.location)
                            }
                        default:
                            break
                        }
                    }
                    .onEnded { value in
                        if case .second(true, let drag) = value, let drag {
                            onDragEnded(drag.location)
                        } else if isLifted {
                            onDragEnded(.zero)
                        }
                        isLifted = false
                    }
            )
    }
}
