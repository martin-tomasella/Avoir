package ar.avoir.campo

import android.content.SharedPreferences
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    // Mientras pregunta "¿Estás bien?" la app se ve sobre la pantalla bloqueada; el resto del tiempo, no.
    private val onPref = SharedPreferences.OnSharedPreferenceChangeListener { p, key -> if (key == ALERT) overLock(p) }
    private val prefs by lazy { getSharedPreferences(PREFS, MODE_PRIVATE) }

    override fun onCreate(savedInstanceState: Bundle?) {
        overLock(prefs)
        super.onCreate(savedInstanceState)
        prefs.registerOnSharedPreferenceChangeListener(onPref)
    }

    override fun onDestroy() {
        prefs.unregisterOnSharedPreferenceChangeListener(onPref)
        super.onDestroy()
    }

    private fun overLock(p: SharedPreferences) {
        if (Build.VERSION.SDK_INT < 27) return
        val on = !p.getString(ALERT, "").isNullOrEmpty()
        setShowWhenLocked(on)
        setTurnScreenOn(on)
    }
}
