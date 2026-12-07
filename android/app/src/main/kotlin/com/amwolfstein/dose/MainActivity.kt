package com.amwolfstein.dose

import android.content.Intent
import com.amwolfstein.dose.bridge.NativeBridge
import com.amwolfstein.dose.updater.UpdaterBridge
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private lateinit var bridge: NativeBridge

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        bridge = NativeBridge(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, NativeBridge.CHANNEL)
            .setMethodCallHandler(bridge)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UpdaterBridge.CHANNEL)
            .setMethodCallHandler(UpdaterBridge(this))
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (::bridge.isInitialized && bridge.onActivityResult(requestCode, resultCode, data)) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    @Suppress("DEPRECATION")
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        if (::bridge.isInitialized && bridge.onPermissionResult(requestCode, grantResults)) return
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }
}
