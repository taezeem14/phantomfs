package dev.phantomfs.phantomfs

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.SystemClock
import kotlin.math.sqrt

/**
 * Accelerometer-based sharp shake detector used to trigger immediate panic dismount.
 *
 * Gracefully no-ops on emulators or hardware lacking an accelerometer sensor.
 */
class ShakeDetector(
    context: Context,
    private val shakeThresholdG: Float = DEFAULT_SHAKE_THRESHOLD_G,
    private val debounceMs: Long = DEFAULT_DEBOUNCE_MS,
    private val onShakeDetected: (Float) -> Unit
) : SensorEventListener {

    companion object {
        const val DEFAULT_SHAKE_THRESHOLD_G: Float = 2.6f
        const val DEFAULT_DEBOUNCE_MS: Long = 800L
    }

    private val sensorManager: SensorManager? =
        context.applicationContext.getSystemService(Context.SENSOR_SERVICE) as? SensorManager
    private val accelerometer: Sensor? =
        sensorManager?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)

    private var isListening: Boolean = false
    private var lastShakeElapsedMs: Long = 0L

    /**
     * Begins listening to accelerometer events. Returns `false` if no accelerometer exists.
     */
    fun start(): Boolean {
        if (isListening) return true
        val manager = sensorManager ?: return false
        val sensor = accelerometer ?: return false
        val registered = manager.registerListener(this, sensor, SensorManager.SENSOR_DELAY_GAME)
        isListening = registered
        return registered
    }

    /**
     * Stops listening to accelerometer events.
     */
    fun stop() {
        if (!isListening) return
        sensorManager?.unregisterListener(this)
        isListening = false
    }

    override fun onSensorChanged(event: SensorEvent?) {
        if (event == null || event.sensor.type != Sensor.TYPE_ACCELEROMETER) return
        if (event.values.size < 3) return

        val gX = event.values[0] / SensorManager.GRAVITY_EARTH
        val gY = event.values[1] / SensorManager.GRAVITY_EARTH
        val gZ = event.values[2] / SensorManager.GRAVITY_EARTH

        val gForce = sqrt(gX * gX + gY * gY + gZ * gZ)
        if (gForce < shakeThresholdG) return

        val now = SystemClock.elapsedRealtime()
        if (now - lastShakeElapsedMs < debounceMs) return

        lastShakeElapsedMs = now
        onShakeDetected(gForce)
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {
        // No action required.
    }
}
