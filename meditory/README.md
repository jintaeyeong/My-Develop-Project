# 메디토리

약 복용 기록 앱 (Flutter, 안드로이드·iOS). 기록은 폰 안에만 저장한다.

```sh
flutter pub get
flutter analyze && flutter test
flutter build apk --debug
```

| 파일 | 하는 일 |
| --- | --- |
| `lib/model.dart` | 규칙: 모두·일부·놓침, 복용률, 도토리, 먹는 때 |
| `lib/repo.dart` | SQLite 저장 (`meditory.db`) |
| `lib/alarms.dart` | 알림 계획과 예약, 알림 버튼 |
| `lib/store.dart` | 화면 상태. 바꿀 때마다 저장 → 다시 읽기 → 알림 맞추기 |
| `lib/theme.dart` | 색, 기본/크게 보기 크기 표 |
| `lib/*_page.dart`, `med_form.dart` | 화면 |

## 알아 둘 것

- 알림은 정확한 알람 권한 없이 예약한다(`inexactAllowWhileIdle`). 안드로이드가 최대 1시간까지 늦출 수 있다.
- 이미 챙긴 시간대는 건너뛰려고 알림을 하루 단위로 30일치(iOS 20일치) 잡는다. 앱을 열거나 기록하거나 알림 버튼을 누르면 다시 채운다.
- 먹는 때를 바꾸거나 약을 지워도 지난 기록의 기준은 그대로다(`schedules`, `ended_on`).
- 비상약은 `MedKind.asNeeded` 자리만 있다. 붙일 때는 DB 버전을 올려 간격·이유 칸과 표를 더한다.
- `integration_test/seed_test.dart`는 에뮬레이터에 확인용 약을 담는다. 실제로 쓰는 폰에서 돌리지 않는다.
