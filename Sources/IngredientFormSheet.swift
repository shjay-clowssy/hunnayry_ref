import SwiftUI

struct IngredientFormSheet: View {
    let title: String
    let initialName: String
    let initialDate: Date
    let initialCompartment: Compartment
    let onSave: (String, Date, Compartment) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var date: Date
    @State private var compartment: Compartment
    @FocusState private var nameFocused: Bool

    init(
        title: String,
        initialName: String = "",
        initialDate: Date = DateRules.defaultExpirationDate(),
        initialCompartment: Compartment,
        onSave: @escaping (String, Date, Compartment) -> Void
    ) {
        self.title = title
        self.initialName = initialName
        self.initialDate = initialDate
        self.initialCompartment = initialCompartment
        self.onSave = onSave
        _name = State(initialValue: initialName)
        _date = State(initialValue: initialDate)
        _compartment = State(initialValue: initialCompartment)
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("재료") {
                    TextField("재료명 (최대 100자)", text: $name)
                        .onChange(of: name) { _, newValue in
                            if newValue.count > 100 {
                                name = String(newValue.prefix(100))
                            }
                        }
                        .focused($nameFocused)
                        .submitLabel(.done)
                }
                Section("소비기한") {
                    DatePicker("날짜", selection: $date, displayedComponents: .date)
                        .environment(\.locale, Locale(identifier: "ko_KR"))
                        .environment(\.timeZone, TimeZone(identifier: "Asia/Seoul") ?? .current)
                }
                Section("칸") {
                    Picker("칸", selection: $compartment) {
                        ForEach(Compartment.allCases) { compartment in
                            Text(compartment.title).tag(compartment)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("확인") {
                        onSave(trimmedName, date, compartment)
                        dismiss()
                    }
                    .disabled(trimmedName.isEmpty)
                }
            }
            .onAppear {
                nameFocused = initialName.isEmpty
            }
        }
    }
}
