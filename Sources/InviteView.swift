import SwiftUI
import UIKit

struct InviteView: View {
    @EnvironmentObject private var store: FridgeStore
    @Environment(\.dismiss) private var dismiss

    @State private var codeInput = ""
    @State private var issuedCode: String?
    @State private var errorMessage: String?
    @State private var isWorking = false
    @State private var showResetConfirm = false
    @State private var showLeaveConfirm = false

    var body: some View {
        NavigationStack {
            Form {
                if let code = store.justCreatedCode {
                    Section("냉장고가 만들어졌어요") {
                        Text("아래 초대 코드를 상대방에게 알려주세요. 상대방이 참여하면 같은 냉장고를 봅니다.")
                            .foregroundColor(.secondary)
                    }
                    codeSection(code)
                    Section {
                        Button("확인") { store.confirmCreatedCode() }
                    }
                } else if store.fridgeId == nil {
                    onboardingSection
                } else {
                    sharingSection
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundColor(.red)
                    }
                }
            }
            .navigationTitle(store.fridgeId == nil ? "훈냐리의 냉장고" : "공유 설정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if store.fridgeId != nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("닫기") { dismiss() }
                    }
                }
            }
            .confirmationDialog(
                "공유를 초기화할까요? 다른 멤버는 제외되고 새 초대 코드가 발급됩니다.",
                isPresented: $showResetConfirm,
                titleVisibility: .visible
            ) {
                Button("초기화", role: .destructive) {
                    run { issuedCode = try await store.resetSharing() }
                }
                Button("취소", role: .cancel) {}
            }
            .confirmationDialog(
                "이 기기에서 냉장고에서 나갈까요?",
                isPresented: $showLeaveConfirm,
                titleVisibility: .visible
            ) {
                Button("나가기", role: .destructive) {
                    run {
                        try await store.leaveFridge()
                        dismiss()
                    }
                }
                Button("취소", role: .cancel) {}
            }
        }
    }

    private var onboardingSection: some View {
        Group {
            Section {
                Text("두 사람이 같은 냉장고를 보려면, 한 사람이 냉장고를 만들고 초대 코드를 알려주세요. 다른 사람은 그 코드로 참여합니다.")
                    .foregroundColor(.secondary)
            }
            Section("새로 시작") {
                Button {
                    run { issuedCode = try await store.createFridge() }
                } label: {
                    Label("새 냉장고 만들기", systemImage: "refrigerator")
                }
                .disabled(isWorking)
            }
            Section("초대 코드로 참여") {
                TextField("초대 코드 8자리", text: $codeInput)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                Button {
                    run { try await store.joinFridge(code: codeInput) }
                } label: {
                    Label("참여하기", systemImage: "person.badge.key")
                }
                .disabled(isWorking || codeInput.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let issuedCode {
                codeSection(issuedCode)
            }
        }
    }

    private var sharingSection: some View {
        Group {
            Section("동기화") {
                HStack {
                    Text("상태")
                    Spacer()
                    Text(store.syncStatus)
                        .foregroundColor(.secondary)
                }
                Button {
                    store.refresh()
                } label: {
                    Label("지금 새로고침", systemImage: "arrow.clockwise")
                }
            }
            Section("초대") {
                Button {
                    run { issuedCode = try await store.createInvite() }
                } label: {
                    Label("새 초대 코드 발급", systemImage: "ticket")
                }
                .disabled(isWorking)
                if let issuedCode {
                    codeSection(issuedCode)
                }
            }
            Section("관리") {
                Button(role: .destructive) {
                    showResetConfirm = true
                } label: {
                    Label("공유 초기화", systemImage: "person.crop.circle.badge.xmark")
                }
                Button(role: .destructive) {
                    showLeaveConfirm = true
                } label: {
                    Label("이 기기에서 나가기", systemImage: "rectangle.portrait.and.arrow.right")
                }
            }
        }
    }

    private func codeSection(_ code: String) -> some View {
        Section("초대 코드 (24시간, 1회 사용)") {
            HStack {
                Text(formatted(code))
                    .font(.title3.monospaced().weight(.bold))
                Spacer()
                Button {
                    UIPasteboard.general.string = code
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .accessibilityLabel("초대 코드 복사")
            }
            Text("상대방 앱에서 이 코드를 입력하면 같은 냉장고를 봅니다.")
                .font(.footnote)
                .foregroundColor(.secondary)
        }
    }

    private func formatted(_ code: String) -> String {
        guard code.count == 8 else { return code }
        let middle = code.index(code.startIndex, offsetBy: 4)
        return "\(code[..<middle])-\(code[middle...])"
    }

    private func run(_ work: @escaping () async throws -> Void) {
        isWorking = true
        errorMessage = nil
        Task {
            do {
                try await work()
            } catch {
                errorMessage = error.localizedDescription
            }
            isWorking = false
        }
    }
}
