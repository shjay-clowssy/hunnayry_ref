import SwiftUI

struct IngredientDetailSheet: View {
    let ingredient: Ingredient
    let onEdit: () -> Void
    let onDelete: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var showDeleteConfirm = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Text(ingredient.name)
                    .font(.title2.weight(.bold))
                    .multilineTextAlignment(.center)

                VStack(spacing: 8) {
                    row(label: "칸", value: ingredient.compartment.title)
                    row(label: "소비기한", value: DateRules.expiryText(ingredient.expirationDate))
                    row(label: "남은 기간", value: DateRules.remainingText(expirationDate: ingredient.expirationDate))
                }

                HStack(spacing: 12) {
                    Button {
                        dismiss()
                        onEdit()
                    } label: {
                        Label("수정", systemImage: "pencil")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Label("삭제", systemImage: "trash")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }

                Spacer()
            }
            .padding(20)
            .navigationTitle("재료 정보")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("닫기") { dismiss() }
                }
            }
            .confirmationDialog(
                "'\(ingredient.name)'을(를) 삭제할까요?",
                isPresented: $showDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("삭제", role: .destructive) {
                    dismiss()
                    onDelete()
                }
                Button("취소", role: .cancel) {}
            }
        }
    }

    private func row(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .fontWeight(.semibold)
        }
        .padding(.vertical, 4)
    }
}
