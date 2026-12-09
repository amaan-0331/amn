package dev.amaan.amn.widgets.glance

import android.appwidget.AppWidgetManager
import android.content.Context
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.longPreferencesKey
import androidx.glance.GlanceId
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetManager
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.glance.appwidget.state.updateAppWidgetState

/**
 * Glance keeps a widget's composition alive for a while and only recomposes when the
 * widget's own Glance state changes. Settings and forecasts live outside that state, so
 * every redraw bumps this key; the widgets read it, which makes them recompose and re-read
 * their data.
 */
internal val RENDER_VERSION = longPreferencesKey("amn_render_version")

/** Read inside a widget's content to subscribe to redraws. */
internal fun Any?.renderVersion(): Long? = (this as? Preferences)?.get(RENDER_VERSION)

/**
 * The GlanceId for [appWidgetId], or null unless that widget is one of [receiver]'s.
 * Glance's getGlanceIdBy accepts any of this app's widgets, and drawing one with the wrong
 * GlanceAppWidget replaces it: a clock job once painted a clock over the diary pencil.
 */
fun glanceIdOf(context: Context, appWidgetId: Int, receiver: Class<out GlanceAppWidgetReceiver>): GlanceId? {
    val info = AppWidgetManager.getInstance(context).getAppWidgetInfo(appWidgetId) ?: return null
    if (info.provider.className != receiver.name) return null
    return GlanceAppWidgetManager(context).getGlanceIdBy(appWidgetId)
}

suspend fun GlanceAppWidget.redraw(context: Context, id: GlanceId) {
    updateAppWidgetState(context, id) { it[RENDER_VERSION] = System.nanoTime() }
    update(context, id)
}

suspend fun GlanceAppWidget.redrawAll(context: Context) {
    GlanceAppWidgetManager(context).getGlanceIds(this::class.java).forEach { redraw(context, it) }
}
