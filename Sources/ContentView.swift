import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: FridgeStore
    @Environment(\.scenePhase) private var scenePhase

    @State private var addingCompartment: Compartment?
    @State private var selectedIngredient: Ingredient?
    @State private var editingIngredient: Ingredient?
    @State private var showSettings = false
    @State private var compartmentFrames: [Compartment: CGRect] = [:]
    @State private var draggingIngredient: Ingredient?
    @State private var dragLocation: CGPoint = .zero
    @State private var dropTarget: Compartment?
    @State private var suppressTapUntil: [UUID: Date] = [:]
    @State private var liftedIngredientId: UUID?
    @State private var todayKey = DateRules.string(from: Date())

    var body: some View {
        Group {
            if store.needsOnboarding {
                InviteView()
            } else {
                fridgeView
            }
        }
        .task {
            store.start()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                store.refresh()
            }
        }
        .alert(
            "알림",
            isPresented: Binding(
                get: { store.alertMessage != nil },
                set: { if !$0 { store.alertMessage = nil } }
            )
        ) {
            Button("확인", role: .cancel) { store.alertMessage = nil }
        } message: {
            Text(store.alertMessage ?? "")
        }
    }

    private var fridgeView: some View {
        GeometryReader { root in
            ZStack {
                VStack(spacing: 8) {
                    header
                    compartment(.fridge)
                        .frame(height: max(180, (root.size.height - 110) * 0.55))
                    HStack(spacing: 8) {
                        compartment(.freezer1)
                        compartment(.freezer2)
                    }
                    .frame(maxHeight: .infinity)
                }
                .padding(10)

                if let draggingIngredient {
                    IngredientChip(
                        ingredient: draggingIngredient,
                        isDimmed: false,
                        onTap: {},
                        onLifted: {},
                        onMoveTo: { _ in },
                        onDragChanged: { _ in },
                        onDragEnded: { _ in }
                    )
                    .frame(width: 110)
                    .position(
                        x: dragLocation.x - root.frame(in: .global).minX,
                        y: dragLocation.y - root.frame(in: .global).minY
                    )
                    .allowsHitTesting(false)
                }
            }
            .background(Color(red: 0.88, green: 0.91, blue: 0.94).ignoresSafeArea())
        }
        .onPreferenceChange(CompartmentFrameKey.self) { frames in
            compartmentFrames = frames
        }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { _ in
            // 자정을 넘기면 색상과 남은 일수를 다시 계산한다.
            todayKey = DateRules.string(from: Date())
        }
        .onChange(of: store.ingredients) { _, newValue in
            if let draggingIngredient,
               !newValue.contains(where: { $0.id == draggingIngredient.id && $0.deletedAt == nil }) {
                self.draggingIngredient = nil
                dropTarget = nil
                liftedIngredientId = nil
            }
        }
        .sheet(item: $addingCompartment) { compartment in
            IngredientFormSheet(
                title: "\(compartment.title)에 추가",
                initialCompartment: compartment
            ) { name, date, target in
                store.add(name: name, expirationDate: date, compartment: target)
            }
        }
        .sheet(item: $selectedIngredient) { ingredient in
            IngredientDetailSheet(
                ingredient: ingredient,
                onEdit: {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        editingIngredient = ingredient
                    }
                },
                onDelete: {
                    store.delete(ingredient)
                }
            )
        }
        .sheet(item: $editingIngredient) { ingredient in
            IngredientFormSheet(
                title: "재료 수정",
                initialName: ingredient.name,
                initialDate: DateRules.date(from: ingredient.expirationDate) ?? Date(),
                initialCompartment: ingredient.compartment
            ) { name, date, target in
                if let current = store.ingredients.first(where: { $0.id == ingredient.id }),
                   current.version != ingredient.version
                    || current.name != ingredient.name
                    || current.expirationDate != ingredient.expirationDate
                    || current.compartment != ingredient.compartment {
                    store.alertMessage = "다른 사람이 먼저 수정해서, 방금 편집은 적용되지 않았습니다."
                } else {
                    store.update(ingredient, name: name, expirationDate: date, compartment: target)
                }
            }
        }
        .sheet(isPresented: $showSettings) {
            if store.isConfigured {
                InviteView()
            } else {
                localModeSettings
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("훈냐리의 냉장고")
                .font(.title3.weight(.bold))
            Spacer()
            Text(store.syncStatus)
                .font(.caption)
                .foregroundColor(.secondary)
            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.title3)
            }
            .accessibilityLabel("설정")
        }
        .frame(height: 36)
    }

    private var localModeSettings: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Image(systemName: "refrigerator")
                    .font(.largeTitle)
                Text("로컬 모드")
                    .font(.title3.weight(.bold))
                Text("Supabase 설정이 비어 있어 이 기기에서만 저장됩니다.\nSources/Config.swift에 Project URL과 publishable 키를 채우고 다시 빌드하면 두 사람이 공유할 수 있습니다.")
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary)
                Spacer()
            }
            .padding(24)
            .navigationTitle("설정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("닫기") { showSettings = false }
                }
            }
        }
    }

    private func compartment(_ compartment: Compartment) -> some View {
        CompartmentView(
            compartment: compartment,
            ingredients: store.visibleIngredients(in: compartment),
            isDropTarget: dropTarget == compartment && draggingIngredient != nil,
            isDragging: draggingIngredient != nil || liftedIngredientId != nil,
            draggingIngredientId: draggingIngredient?.id,
            onAdd: { addingCompartment = compartment },
            onTapIngredient: { ingredient in
                guard Date() >= (suppressTapUntil[ingredient.id] ?? .distantPast) else { return }
                selectedIngredient = ingredient
            },
            onLifted: { ingredient in
                suppressTapUntil[ingredient.id] = Date().addingTimeInterval(3)
                liftedIngredientId = ingredient.id
            },
            onMoveIngredient: { ingredient, target in
                store.move(ingredient, to: target)
            },
            onDragChanged: { ingredient, location in
                draggingIngredient = ingredient
                dragLocation = location
                dropTarget = self.compartment(at: location)
            },
            onDragEnded: { ingredient, location in
                suppressTapUntil[ingredient.id] = Date().addingTimeInterval(0.6)
                liftedIngredientId = nil
                if location != .zero, let target = self.compartment(at: location) {
                    store.move(ingredient, to: target)
                }
                draggingIngredient = nil
                dropTarget = nil
            }
        )
    }

    private func compartment(at location: CGPoint) -> Compartment? {
        compartmentFrames.first { $0.value.contains(location) }?.key
    }
}
