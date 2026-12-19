package co.edveo.edveo

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createPushChannels()
    }

    /** lib/core/screen_guard.dart: no screenshots or screen recording while a lesson is on screen. */
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "edveo/screen").setMethodCallHandler { call, result ->
            if (call.method != "secure") return@setMethodCallHandler result.notImplemented()
            if (call.arguments == true) {
                window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
            } else {
                window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
            }
            result.success(null)
        }
    }

    /**
     * The channels the server's pushes name (PushNotificationPresentation: edveo_important /
     * edveo_general / edveo_quiet), as in edufill-app. Creating an existing channel is a no-op.
     */
    private fun createPushChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        listOf(
            NotificationChannel("edveo_important", "Important", NotificationManager.IMPORTANCE_HIGH),
            NotificationChannel("edveo_general", "General", NotificationManager.IMPORTANCE_DEFAULT),
            NotificationChannel("edveo_quiet", "Quiet", NotificationManager.IMPORTANCE_LOW),
        ).forEach { manager.createNotificationChannel(it) }
    }
}
