package com.example.kg_kyattha_calculator

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val storage = getSharedPreferences("hol_savings", MODE_PRIVATE)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hol/savings")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "load" -> result.success(storage.getString("ledger", "[]"))
                    "save" -> {
                        val value = call.arguments as? String
                        if (value == null) {
                            result.error("INVALID", "Missing ledger", null)
                        } else if (storage.edit().putString("ledger", value).commit()) {
                            result.success(true)
                        } else {
                            result.error("SAVE_FAILED", "Unable to save savings", null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
