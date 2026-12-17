package com.example.kg_kyattha_calculator

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val receivables = getSharedPreferences("hol_receivables", MODE_PRIVATE)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hol/receivables")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "load" -> result.success(receivables.getString("ledger", "[]"))
                    "save" -> {
                        val value = call.arguments as? String
                        if (value == null) {
                            result.error("INVALID", "Missing ledger", null)
                        } else if (receivables.edit().putString("ledger", value).commit()) {
                            result.success(true)
                        } else {
                            result.error("SAVE_FAILED", "Unable to save receivables", null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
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
