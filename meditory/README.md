# 메디토리

약 복용 기록 앱 (Flutter, 안드로이드·iOS). 기록은 폰 안에만 저장한다.

```sh
flutter pub get
flutter analyze && flutter test
flutter build apk --debug
```

## 내보낼 빌드

프로젝트 폴더에서 그냥 `flutter build apk --release` 하면 그 폴더의 전체 경로(컴퓨터 사용자 이름 포함)가 앱 안에 남는다. `--obfuscate`로도 안 지워진다. 아래 스크립트는 사용자 이름이 없는 임시 폴더에 복사해서 빌드하고, 다 된 APK에 경로가 남았는지 검사한다. 서명 키는 저장소에 두지 않는다.

```sh
tool/build_release.sh   # 결과: build/release/meditory-release.apk
```

| 파일 | 하는 일 |
| --- | --- |
| `lib/model.dart` | 규칙: 모두·일부·놓침, 복용률, 도토리, 먹는 때 |
| `lib/repo.dart` | SQLite 저장 (`meditory.db`) |
| `lib/alarms.dart` | 알림 계획과 예약, 알림 버튼 |
| `lib/store.dart` | 화면 상태. 바꿀 때마다 저장 → 다시 읽기 → 알림 맞추기 |
| `lib/theme.dart` | 색, 기본/크게 보기 크기 표 |
| `lib/*_page.dart`, `med_form.dart`, `onboarding.dart` | 화면 |
| `lib/links.dart` | 앱 밖으로 나가는 주소(처리방침, 문의 메일) |

## 알아 둘 것

- 처음 켜면 온보딩 4장이 한 번 나온다. 약이나 기록이 이미 있으면 안 나오고, "처음 상태로 되돌리기" 뒤에는 다시 나온다. 알림 권한은 온보딩의 [알림 받기]를 눌렀을 때만 묻는다.
- 제시간에 울리려면 사용자가 폰 설정의 "알람 및 리마인더"(`SCHEDULE_EXACT_ALARM`)를 켜야 한다. 꺼져 있으면 같은 알림을 늦을 수 있는 방식으로 잡는다(안드로이드가 최대 1시간까지 늦출 수 있다). `USE_EXACT_ALARM`은 알람·캘린더 앱 전용이라 쓰지 않는다.
- 그 권한을 폰 설정에서 끄면 안드로이드가 앱을 멈추고 제시간 알림을 지운다. 앱에 알려 주지 않으므로, 앱을 다시 열 때 늦을 수 있는 방식으로 다시 잡는다.
- 알림은 요일과 시간대마다 "매주 반복" 하나씩이라 앱을 오래 안 열어도 이어진다. 오늘 미리 챙긴 시간대만 반복을 빼고 한 번짜리 알림 8주치로 바꿔 두며, 앱을 열거나 기록하거나 알림 버튼을 누르면 다시 반복으로 돌아온다.
- 먹는 때를 바꾸거나 약을 지워도 지난 기록의 기준은 그대로다(`schedules`, `ended_on`).
- 비상약은 `MedKind.asNeeded` 자리만 있다. 붙일 때는 DB 버전을 올려 간격·이유 칸과 표를 더한다.
- `integration_test/seed_test.dart`는 에뮬레이터에 확인용 약을 담는다. 실제로 쓰는 폰에서 돌리지 않는다.
