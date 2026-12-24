import 'package:url_launcher/url_launcher.dart';

/// 앱 밖으로 나가는 주소는 여기 한 곳에만 둔다.

/// 개인정보 처리방침 주소. 비워 두면 설정에서 그 줄이 숨겨진다.
const privacyUrl = 'https://jintaeyeong.notion.site/440d2c60647a804cbd58d4fb3a4d0b2e';
const contactEmail = 'jtytkfkd19@gmail.com';

/// 제목만 채운다. 복용 기록이나 기기 정보는 넣지 않는다.
final contactUri = Uri(scheme: 'mailto', path: contactEmail, query: 'subject=${Uri.encodeComponent('메디토리 문의')}');

/// pubspec의 버전. Flutter가 빌드할 때 넣어 준다(테스트에서는 비어 있다).
const appVersion = String.fromEnvironment('FLUTTER_BUILD_NAME');

/// 브라우저나 메일 앱으로 연다. 열 앱이 없으면 false. 테스트에서는 바꿔 끼운다.
Future<bool> Function(Uri uri) openOutside = (uri) async {
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
};
