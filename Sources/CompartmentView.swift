import SwiftUI

struct CompartmentFrameKey: PreferenceKey {
    static var defaultValue: [Compartment: CGRect] = [:]

    static func reduce(value: inout [Compartment: CGRect], nextValue: () -> [Compartment: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

struct CompartmentView: View {
    let compartment: Compartment
    let ingredients: [Ingredient]
    let isDropTarget: Bool
    let isDragging: Bool
    let draggingIngredientId: UUID?
    let onAdd: () -> Void
    let onTapIngredient: (Ingredient) -> Void
    let onLifted: (Ingredient) -> Void
    let onMoveIngredient: (Ingredient, Compartment) -> Void
    let onDragChanged: (Ingredient, CGPoint) -> Void
    let onDragEnded: (Ingredient, CGPoint) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(compartment.title)
                    .font(.headline)
                Text("\(ingredients.count)")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                Spacer()
                Button(action: onAdd) {
                    Image(systemName: "plus.circle.fill")
                        .font(.title2)
                }
                .accessibilityLabel("\(compartment.title)에 재료 추가")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            ScrollView {
                if ingredients.isEmpty {
                    Text("비어 있어요")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 24)
                } else {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 70, maximum: 130), spacing: 8)],
                        spacing: 8
                    ) {
                        ForEach(ingredients) { ingredient in
                            IngredientChip(
                                ingredient: ingredient,
                                isDimmed: draggingIngredientId == ingredient.id,
                                onTap: { onTapIngredient(ingredient) },
                                onLifted: { onLifted(ingredient) },
                                onMoveTo: { target in onMoveIngredient(ingredient, target) },
                                onDragChanged: { location in onDragChanged(ingredient, location) },
                                onDragEnded: { location in onDragEnded(ingredient, location) }
                            )
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
                }
            }
            .scrollDisabled(isDragging)
        }
        .background(
            LinearGradient(
                colors: [Color.white, Color(red: 0.93, green: 0.95, blue: 0.97)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(isDropTarget ? Color.blue : Color.gray.opacity(0.45), lineWidth: isDropTarget ? 3 : 1.5)
        )
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: CompartmentFrameKey.self,
                    value: [compartment: proxy.frame(in: .global)]
                )
            }
        )
    }
}
