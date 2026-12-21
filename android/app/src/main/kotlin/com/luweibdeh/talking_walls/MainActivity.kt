package com.luweibdeh.talking_walls

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var native: WallsNativePlugin? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        native?.dispose()
        native = WallsNativePlugin(this, flutterEngine)
    }

    override fun onResume() {
        super.onResume()
        native?.onHostResume()
    }

    override fun onPause() {
        native?.onHostPause()
        super.onPause()
    }

    override fun onDestroy() {
        native?.dispose()
        native = null
        super.onDestroy()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        native?.onPermissionResult(requestCode, grantResults)
    }
}
