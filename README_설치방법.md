# 훈냐리의 냉장고 설치 방법

## 1단계: 먼저 로컬 모드로 제스처 확인 (권장)

Supabase 설정을 비워 둔 상태로 먼저 빌드하면 앱이 로컬 모드로 실행됩니다.
이 상태에서 2초 길게 눌러 칸 옮기기, 짧게 터치해 팝업, 추가/수정/삭제가
실기기에서 잘 되는지 먼저 확인하세요.

1. GitHub에서 새 저장소를 만듭니다. 이름 예: `hunnyari-fridge`
2. 이 폴더의 내용 전체를 저장소 최상위에 올립니다.
   - 기준: 저장소를 열었을 때 `project.yml`과 `Sources` 폴더가 바로 보여야 합니다.
3. GitHub 저장소 → Actions 탭 → **Build native IPA** → **Run workflow**
4. 빌드가 끝나면 저장소 → Releases에서 `HunnyariFridge-unsigned.ipa`를 받습니다.
5. PC에서 AltServer 아이콘을 **Shift+클릭** → **Install .ipa** → 받은 파일 선택
6. 아이폰/아이패드에서 앱을 열어 제스처를 확인합니다.

## 2단계: Supabase 공유 설정

1. supabase.com에서 무료 프로젝트를 만듭니다.
2. 왼쪽 메뉴 **SQL Editor** → `supabase/schema.sql` 내용을 전체 붙여넣고 **Run**
3. 왼쪽 메뉴 **Authentication** → **Sign In / Providers** → **Anonymous sign-ins**를 켭니다.
4. **Project Settings** → **API**에서 아래 두 값을 복사합니다.
   - Project URL
   - publishable 키 (구 이름 anon public 키)
   - 주의: service_role / secret 키는 절대 복사해서 넣지 마세요.
5. `Sources/Config.swift`의 두 값을 채웁니다.

```swift
static let supabaseURLString = "https://xxxx.supabase.co"
static let supabasePublishableKey = "sb_publishable_..."
```

6. 저장소에 다시 Push하고 Actions에서 **Build native IPA**를 다시 실행합니다.
7. Releases에서 새 .ipa를 받아 두 사람 기기에 각각 설치합니다.

## 3단계: 두 사람이 같은 냉장고 보기

1. 한 사람이 앱을 열고 **새 냉장고 만들기**를 누릅니다.
2. 화면에 초대 코드 8자리가 나옵니다. 상대방에게 알려주세요. (24시간, 1회 사용)
3. 상대방은 앱을 열고 **초대 코드로 참여**에 코드를 입력합니다.
4. 이제 한쪽에서 재료를 추가/수정/삭제/이동하면 다른 쪽에 10초 안에 반영됩니다.

앱을 지웠다 다시 깔면 새 사용자로 취급되므로, 설정에서 새 초대 코드를 발급받아 다시 참여해야 합니다.

## 알아둘 점

- 두 사람 모두 7일마다 재서명이 필요합니다. 같은 Wi-Fi에서 PC의 AltServer가 켜져 있으면 자동 갱신될 수 있습니다.
- Supabase 무료 프로젝트는 일주일 동안 활동이 너무 적으면 멈춥니다. 그 경우 supabase.com 대시보드에서 프로젝트를 다시 켜면 데이터는 그대로 돌아옵니다.
- 인터넷이 끊긴 동안의 변경은 기기에 저장됐다가 연결되면 자동으로 전송됩니다.
