package com.xie.hip_rehab

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hip_rehab/installer")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // 正在运行的这份 APK 自己，diff 升级拿它当基础包
                    "installedApkPath" -> result.success(applicationInfo.sourceDir)
                    else -> result.notImplemented()
                }
            }
    }
}
