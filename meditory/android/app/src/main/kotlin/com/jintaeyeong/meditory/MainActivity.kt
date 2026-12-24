package com.jintaeyeong.meditory

import android.os.Build
import android.os.SystemClock
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// 폰의 잠금 확인 창(지문, 얼굴, 비밀번호)을 띄우려면 FragmentActivity여야 한다.
class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "meditory/privacy").setMethodCallHandler { call, result ->
            when (call.method) {
                // 폰을 켠 뒤 흐른 시간(잠든 시간 포함). 폰 시계를 바꿔도 달라지지 않는다.
                "uptime" -> result.success(SystemClock.elapsedRealtime())
                // 앱 잠금이 켜져 있으면 최근 앱 목록의 미리보기에서 내용을 가린다.
                "setPrivate" -> {
                    val on = call.arguments as? Boolean ?: false
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        setRecentsScreenshotEnabled(!on)
                    } else if (on) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}
