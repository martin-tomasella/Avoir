package ar.avoir.campo

import android.app.Application
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.SharedPreferences
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.os.SystemClock
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.Build

const val PREFS = "FlutterSharedPreferences" // el mismo archivo que usa el plugin shared_preferences
const val ALERT = "flutter.lone_alert"

/**
 * Hombre solo (AV-01), la parte que Flutter no puede hacer con la pantalla apagada. Vive en el proceso del servicio
 * en primer plano y se comunica con él por SharedPreferences:
 *  - lee `lone_alert` ('' | prompt | pre) y hace sonar y vibrar el teléfono;
 *  - escribe `power_panic_at` cuando el botón de encendido se aprieta 3 veces seguidas.
 */
class AvoirApp : Application() {
    private lateinit var prefs: SharedPreferences
    private var player: MediaPlayer? = null
    private var volume: Int? = null
    private val presses = ArrayDeque<Long>()

    // SharedPreferences guarda los oyentes como referencia débil: hay que retenerlo.
    private val onPref = SharedPreferences.OnSharedPreferenceChangeListener { p, key ->
        if (key == ALERT) alert(p.getString(ALERT, "") ?: "")
    }

    private val onScreen = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            val now = SystemClock.elapsedRealtime()
            presses.addLast(now)
            while (now - presses.first() > 3000) presses.removeFirst()
            if (presses.size >= 3) { // cada pulsación prende o apaga la pantalla
                presses.clear()
                prefs.edit().putLong("flutter.power_panic_at", System.currentTimeMillis()).commit()
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        prefs = getSharedPreferences(PREFS, MODE_PRIVATE)
        prefs.registerOnSharedPreferenceChangeListener(onPref)
        registerReceiver(onScreen, IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_SCREEN_OFF)
        })
    }

    private fun alert(level: String) {
        stop()
        if (level.isEmpty()) return
        val strong = level == "pre"
        val usage = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()
        vibrator()?.let {
            val pattern = if (strong) longArrayOf(0, 800, 200) else longArrayOf(0, 400, 1600)
            if (Build.VERSION.SDK_INT >= 26) it.vibrate(VibrationEffect.createWaveform(pattern, 0), usage)
            else @Suppress("DEPRECATION") it.vibrate(pattern, 0)
        }
        // El sonido puede fallar (tono borrado, no molestar): la vibración y la pantalla siguen.
        try {
            if (strong) {
                val am = getSystemService(AUDIO_SERVICE) as AudioManager
                volume = am.getStreamVolume(AudioManager.STREAM_ALARM)
                am.setStreamVolume(AudioManager.STREAM_ALARM, am.getStreamMaxVolume(AudioManager.STREAM_ALARM), 0)
            }
            val tone = RingtoneManager.getActualDefaultRingtoneUri(this, RingtoneManager.TYPE_ALARM)
                ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION) ?: return
            player = MediaPlayer().apply {
                setAudioAttributes(usage)
                setDataSource(this@AvoirApp, tone)
                isLooping = true
                if (!strong) setVolume(0.3f, 0.3f)
                prepare()
                start()
            }
        } catch (e: Exception) {
            android.util.Log.w("Avoir", "alarma sin sonido", e)
        }
    }

    private fun stop() {
        vibrator()?.cancel()
        player?.release()
        player = null
        volume?.let { v ->
            try { (getSystemService(AUDIO_SERVICE) as AudioManager).setStreamVolume(AudioManager.STREAM_ALARM, v, 0) } catch (_: Exception) {}
        }
        volume = null
    }

    @Suppress("DEPRECATION")
    private fun vibrator() = getSystemService(VIBRATOR_SERVICE) as? Vibrator
}
