import Foundation

enum AppConfig {
    // Supabase 프로젝트를 만든 뒤 아래 두 값을 채우세요.
    // 비어 있으면 앱은 이 기기에서만 동작하는 로컬 모드로 실행됩니다.
    // publishable(anon) 키는 공개 키입니다. service_role/secret 키는 절대 넣지 마세요.
    static let supabaseURLString = ""
    static let supabasePublishableKey = ""

    static var isSupabaseConfigured: Bool {
        !supabaseURLString.trimmingCharacters(in: .whitespaces).isEmpty
            && !supabasePublishableKey.trimmingCharacters(in: .whitespaces).isEmpty
    }
}
