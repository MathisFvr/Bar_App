package com.mathisfvr.bar_app

import android.app.Activity
import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import android.view.Surface
import io.flutter.plugin.common.EventChannel
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.sin

/**
 * Diffuse le cap magnétique du téléphone (en degrés [0, 360[, 0° = Nord)
 * via un [EventChannel]. Utilise [Sensor.TYPE_ROTATION_VECTOR] en priorité
 * avec repli sur accéléromètre + magnétomètre.
 */
class CompassStreamHandler(private val activity: Activity) :
    EventChannel.StreamHandler,
    SensorEventListener {

    private var sensorManager: SensorManager? = null
    private var eventSink: EventChannel.EventSink? = null
    private var usingRotationVector = false

    private val rotationMatrix = FloatArray(9)
    private val remappedMatrix = FloatArray(9)
    private val uprightMatrix = FloatArray(9)
    private val orientation = FloatArray(3)
    private val gravity = FloatArray(3)
    private val geomagnetic = FloatArray(3)
    private var hasGravity = false
    private var hasGeomagnetic = false

    private var hasSmoothed = false
    private var smoothedSin = 0.0
    private var smoothedCos = 0.0
    private var lastEmittedHeading: Double? = null

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        stopListening()
        eventSink = events
        val manager = activity.getSystemService(Context.SENSOR_SERVICE) as? SensorManager
        if (manager == null) {
            events?.success(null)
            return
        }
        sensorManager = manager

        val rotationVector = manager.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
        if (rotationVector != null) {
            usingRotationVector = true
            manager.registerListener(this, rotationVector, SensorManager.SENSOR_DELAY_UI)
            return
        }

        val accelerometer = manager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
        val magnetometer = manager.getDefaultSensor(Sensor.TYPE_MAGNETIC_FIELD)
        if (accelerometer != null && magnetometer != null) {
            usingRotationVector = false
            manager.registerListener(this, accelerometer, SensorManager.SENSOR_DELAY_UI)
            manager.registerListener(this, magnetometer, SensorManager.SENSOR_DELAY_UI)
            return
        }

        // Aucun capteur de boussole disponible sur cet appareil.
        events?.success(null)
    }

    override fun onCancel(arguments: Any?) {
        stopListening()
    }

    override fun onSensorChanged(event: SensorEvent?) {
        val sensorEvent = event ?: return
        val sink = eventSink ?: return

        val ready = when (sensorEvent.sensor.type) {
            Sensor.TYPE_ROTATION_VECTOR -> {
                val values = if (sensorEvent.values.size > 4) {
                    sensorEvent.values.copyOf(4)
                } else {
                    sensorEvent.values
                }
                SensorManager.getRotationMatrixFromVector(rotationMatrix, values)
                true
            }
            Sensor.TYPE_ACCELEROMETER -> {
                lowPass(sensorEvent.values, gravity, hasGravity)
                hasGravity = true
                hasGeomagnetic && SensorManager.getRotationMatrix(
                    rotationMatrix,
                    null,
                    gravity,
                    geomagnetic,
                )
            }
            Sensor.TYPE_MAGNETIC_FIELD -> {
                lowPass(sensorEvent.values, geomagnetic, hasGeomagnetic)
                hasGeomagnetic = true
                hasGravity && SensorManager.getRotationMatrix(
                    rotationMatrix,
                    null,
                    gravity,
                    geomagnetic,
                )
            }
            else -> false
        }
        if (!ready) return

        remapForDisplay(rotationMatrix, remappedMatrix)

        // Si le téléphone est tenu presque verticalement face à l'utilisateur,
        // on projette la direction « devant soi » (-Z écran) pour éviter le
        // retournement près de la verticale.
        if (remappedMatrix[7] > 0.85f) {
            SensorManager.remapCoordinateSystem(
                remappedMatrix,
                SensorManager.AXIS_X,
                SensorManager.AXIS_MINUS_Z,
                uprightMatrix,
            )
            SensorManager.getOrientation(uprightMatrix, orientation)
        } else {
            SensorManager.getOrientation(remappedMatrix, orientation)
        }

        val rawDegrees = (Math.toDegrees(orientation[0].toDouble()) + 360.0) % 360.0
        val alpha = if (usingRotationVector) 0.55 else 0.25
        val rad = Math.toRadians(rawDegrees)
        if (!hasSmoothed) {
            smoothedSin = sin(rad)
            smoothedCos = cos(rad)
            hasSmoothed = true
        } else {
            smoothedSin += alpha * (sin(rad) - smoothedSin)
            smoothedCos += alpha * (cos(rad) - smoothedCos)
        }

        val heading = (Math.toDegrees(atan2(smoothedSin, smoothedCos)) + 360.0) % 360.0
        val previous = lastEmittedHeading
        if (previous == null || shortestDiffDegrees(previous, heading) >= 0.4) {
            lastEmittedHeading = heading
            sink.success(heading)
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

    private fun stopListening() {
        sensorManager?.unregisterListener(this)
        sensorManager = null
        eventSink = null
        usingRotationVector = false
        hasGravity = false
        hasGeomagnetic = false
        hasSmoothed = false
        lastEmittedHeading = null
    }

    private fun displayRotation(): Int {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            activity.display?.rotation ?: Surface.ROTATION_0
        } else {
            @Suppress("DEPRECATION")
            activity.windowManager.defaultDisplay?.rotation ?: Surface.ROTATION_0
        }
    }

    private fun remapForDisplay(inMatrix: FloatArray, outMatrix: FloatArray) {
        val (axisX, axisY) = when (displayRotation()) {
            Surface.ROTATION_90 -> SensorManager.AXIS_Y to SensorManager.AXIS_MINUS_X
            Surface.ROTATION_180 -> SensorManager.AXIS_MINUS_X to SensorManager.AXIS_MINUS_Y
            Surface.ROTATION_270 -> SensorManager.AXIS_MINUS_Y to SensorManager.AXIS_X
            else -> SensorManager.AXIS_X to SensorManager.AXIS_Y
        }
        SensorManager.remapCoordinateSystem(inMatrix, axisX, axisY, outMatrix)
    }

    private fun lowPass(input: FloatArray, output: FloatArray, initialized: Boolean) {
        val alpha = 0.25f
        for (i in 0 until 3) {
            output[i] = if (initialized) {
                output[i] + alpha * (input[i] - output[i])
            } else {
                input[i]
            }
        }
    }

    private fun shortestDiffDegrees(a: Double, b: Double): Double {
        val diff = ((b - a + 540.0) % 360.0) - 180.0
        return abs(diff)
    }
}
