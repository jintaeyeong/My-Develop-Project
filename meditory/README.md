# 메디토리

약 복용 기록 앱 (Flutter, 안드로이드·iOS). 기록은 폰 안에만 저장한다.

## 처음 받아서 빌드하기

필요한 것: Flutter 3.50.4 stable(Dart 3.14.4), Android Studio(Android SDK 37, JDK 17 이상). iOS는 Xcode도 필요하다.

```sh
git clone https://github.com/jintaeyeong/My-Develop-Project.git
cd My-Develop-Project/meditory
flutter pub get
flutter analyze && flutter test
flutter build apk --debug          # build/app/outputs/flutter-apk/app-debug.apk
flutter build ios --simulator      # 서명 없이 시뮬레이터용
```

디버그 APK에는 만든 컴퓨터의 폴더 경로가 많이 들어 있으니 밖으로 내보내지 않는다.

## 내보낼 빌드

프로젝트 폴더에서 그냥 `flutter build apk --release` 하면 그 폴더의 전체 경로(컴퓨터 사용자 이름 포함)가 앱 안에 남는다. `--obfuscate`로도 안 지워진다. 아래 스크립트는 사용자 이름이 없는 임시 폴더에 복사해서 빌드하고, 다 된 APK에 경로가 남았는지 검사한다.

```sh
tool/build_release.sh   # 결과: build/release/meditory-release.apk
```

### 출시용 서명 키

키와 비밀번호는 저장소에 넣지 않는다. 저장소 밖(예: 홈 폴더 아래)에 키 파일과 아래 내용의 `key.properties`를 두고, 그 위치를 환경 변수로 알려 준다. 알려 주지 않으면 디버그 키로 서명되어 스토어에 올릴 수 없다.

```properties
storeFile=/키를/둔/폴더/upload-keystore.jks
storePassword=...
keyAlias=upload
keyPassword=...
```

```sh
MEDITORY_KEY_PROPERTIES=/키를/둔/폴더/key.properties tool/build_release.sh
```

키 만드는 법은 Flutter 문서의 "Build and release an Android app"을 따른다. 키를 잃어버리면 같은 앱으로 업데이트를 올릴 수 없으니 따로 보관한다.

| 파일 | 하는 일 |
| --- | --- |
| `lib/model.dart` | 규칙: 모두·일부·놓침, 복용률, 도토리, 먹는 때 |
| `lib/repo.dart` | SQLite 저장 (`meditory.db`) |
| `lib/alarms.dart` | 알림 계획과 예약, 알림 버튼 |
| `lib/store.dart` | 화면 상태. 바꿀 때마다 저장 → 다시 읽기 → 알림 맞추기 |
| `lib/theme.dart` | 색, 기본/크게 보기 크기 표 |
| `lib/*_page.dart`, `med_form.dart`, `rescue_sheet.dart`, `onboarding.dart` | 화면 |
| `lib/links.dart` | 앱 밖으로 나가는 주소(처리방침, 문의 메일) |

## 알아 둘 것

- 처음 켜면 온보딩 4장이 한 번 나온다. 약이나 기록이 이미 있으면 안 나오고, "처음 상태로 되돌리기" 뒤에는 다시 나온다. 알림 권한은 온보딩의 [알림 받기]를 눌렀을 때만 묻는다.
- 제시간에 울리려면 사용자가 폰 설정의 "알람 및 리마인더"(`SCHEDULE_EXACT_ALARM`)를 켜야 한다. 꺼져 있으면 같은 알림을 늦을 수 있는 방식으로 잡는다(안드로이드가 최대 1시간까지 늦출 수 있다). `USE_EXACT_ALARM`은 알람·캘린더 앱 전용이라 쓰지 않는다.
- 그 권한을 폰 설정에서 끄면 안드로이드가 앱을 멈추고 제시간 알림을 지운다. 앱에 알려 주지 않으므로, 앱을 다시 열 때 늦을 수 있는 방식으로 다시 잡는다.
- 알림은 요일과 시간대마다 "매주 반복" 하나씩이라 앱을 오래 안 열어도 이어진다. 오늘 미리 챙긴 시간대만 반복을 빼고 한 번짜리 알림 8주치로 바꿔 두며, 앱을 열거나 기록하거나 알림 버튼을 누르면 다시 반복으로 돌아온다.
- 양(한 번 먹는 양, 남은 양, 기록)은 10배 한 정수로 저장한다(0.5정 = 5, 7.5mL = 75). 소수로 계산하지 않아 반 알을 먹고 지워도 남은 양이 정확하다.
- 약마다 먹는 요일과 먹기 시작하는 날이 있다. 안 먹는 날은 먹을 약, 복용률, 도토리, 달력, 이어 모으기에 세지 않고 알림도 없다. "약 3주 남았어요 · 1월 14일까지"는 이 요일과 시작하는 날을 따라 하루씩 세어 계산한다.
- 먹기 시작하는 날은 1년 전부터 1년 뒤까지 고르고 나중에 고칠 수 있다. 지난 날이 되어 기록 없는 날이 새로 생기면 저장할 때 먹은 걸로 채울지 묻는다. 채운 기록은 남은 양을 줄이지 않는다(`used` 0). 미뤄도 이미 남긴 기록은 그대로 보이고 센다.
- 먹은 시간은 나중에 고칠 수 있다(남은 양과 복용률은 그대로). 오늘은 지금보다 늦은 시간을 적을 수 없다.
- DB 버전은 4다(2: 양을 10배 정수로, 3: 먹는 요일, 4: 비상약). `test/fixtures/`의 `meditory_v1.db`, `meditory_v3.db`는 그 버전 앱으로 만든 실제 파일이고, 열어서 옮겨지는지 테스트한다.
- 먹는 때를 바꾸거나 약을 지워도 지난 기록의 기준은 그대로다(`schedules`, `ended_on`).
- 비상약(`MedKind.asNeeded`)은 먹는 때와 알림이 없고 복용률, 발자국, 도토리, 달력의 일부·놓침에 세지 않는다. 먹은 기록(`rescue_logs`)에는 그때의 약 이름, 양, 단위를 같이 적어, 약을 고치거나 지워도 그대로 남는다. 다시 먹기까지 간격은 사용자가 고르고, 앱은 지난 시간을 알려 주기만 한다.
- `integration_test/seed_test.dart`는 에뮬레이터에 확인용 약을 담는다. 실제로 쓰는 폰에서 돌리지 않는다.
