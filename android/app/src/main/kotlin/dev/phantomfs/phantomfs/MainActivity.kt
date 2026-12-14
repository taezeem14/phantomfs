package dev.phantomfs.phantomfs

import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Security-hardened FlutterFragmentActivity for PhantomFS.
 *
 * - Extends [FlutterFragmentActivity] so Android BiometricPrompt / `local_auth` works natively.
 * - Unconditionally enforces `FLAG_SECURE` to prevent screenshots, screen recordings, and
 *   app-switcher thumbnails from ever capturing decrypted plaintext.
 * - Bridges Android Keystore AES-256-GCM token sealing and accelerometer panic shake detection.
 */
class MainActivity : FlutterFragmentActivity() {

    companion object {
        private const val SECURITY_CHANNEL = "dev.phantomfs/security"
        private const val SHAKE_CHANNEL = "dev.phantomfs/shake"
    }

    private var shakeDetector: ShakeDetector? = null
    private var shakeEventSink: EventChannel.EventSink? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enforceFlagSecure()
    }

    override fun onResume() {
        super.onResume()
        enforceFlagSecure()
        if (shakeEventSink != null) {
            shakeDetector?.start()
        }
    }

    override fun onPause() {
        shakeDetector?.stop()
        super.onPause()
    }

    override fun onDestroy() {
        shakeDetector?.stop()
        shakeDetector = null
        shakeEventSink = null
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SECURITY_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isFlagSecureEnabled" -> {
                        enforceFlagSecure()
                        val enabled =
                            (window.attributes.flags and WindowManager.LayoutParams.FLAG_SECURE) != 0
                        result.success(enabled)
                    }

                    "setFlagSecure" -> {
                        enforceFlagSecure()
                        result.success(true)
                    }

                    "sealToken" -> {
                        val plaintextBase64 = call.argument<String>("plaintextBase64")
                        if (plaintextBase64.isNullOrEmpty()) {
                            result.error(
                                "INVALID_ARGUMENT",
                                "plaintextBase64 must be a non-empty Base64 string.",
                                null
                            )
                            return@setMethodCallHandler
                        }
                        try {
                            val sealed = KeystoreBridge.seal(plaintextBase64)
                            result.success(sealed)
                        } catch (e: Exception) {
                            result.error(
                                "KEYSTORE_SEAL_ERROR",
                                e.message ?: "Failed to seal token in Android Keystore.",
                                null
                            )
                        }
                    }

                    "unsealToken" -> {
                        val sealedBase64 = call.argument<String>("sealedBase64")
                        if (sealedBase64.isNullOrEmpty()) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        try {
                            val unsealed = KeystoreBridge.unseal(sealedBase64)
                            result.success(unsealed)
                        } catch (e: Exception) {
                            result.error(
                                "KEYSTORE_UNSEAL_ERROR",
                                e.message ?: "Failed to unseal token from Android Keystore.",
                                null
                            )
                        }
                    }

                    "wipeKeystore" -> {
                        KeystoreBridge.deleteKey()
                        result.success(true)
                    }

                    "isKeystoreHardwareBacked" -> {
                        result.success(KeystoreBridge.isHardwareBacked())
                    }

                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, SHAKE_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    shakeEventSink = events
                    if (shakeDetector == null) {
                        shakeDetector = ShakeDetector(applicationContext) { gForce ->
                            runOnUiThread {
                                shakeEventSink?.success(gForce.toDouble())
                            }
                        }
                    }
                    // Safely no-ops if accelerometer is unavailable (e.g., headless emulators).
                    shakeDetector?.start()
                }

                override fun onCancel(arguments: Any?) {
                    shakeDetector?.stop()
                    shakeEventSink = null
                }
            })
    }

    private fun enforceFlagSecure() {
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }
}
