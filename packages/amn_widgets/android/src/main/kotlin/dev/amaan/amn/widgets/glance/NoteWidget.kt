package dev.amaan.amn.widgets.glance

import android.content.Context
import android.content.Intent
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.min
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.LocalContext
import androidx.glance.LocalSize
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.action.actionStartActivity
import androidx.glance.appwidget.provideContent
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.size
import dev.amaan.amn.widgets.R

/**
 * The pencil: one tap writes a quick diary note. It opens the app's QuickNoteActivity, a card
 * over the home screen; the note goes into the diary without AMN opening. The amber circle is
 * the diary's own write button.
 */
class NoteWidget : GlanceAppWidget() {
    override val sizeMode = SizeMode.Exact

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        provideContent { NoteContent() }
    }

    companion object {
        /** In the app, not this plugin: the note is written in the diary's Flutter code. */
        const val QUICK_NOTE_ACTIVITY = "dev.amaan.amn.QuickNoteActivity"
    }
}

class NoteWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = NoteWidget()
}

@Composable
private fun NoteContent() {
    val context = LocalContext.current
    val size = LocalSize.current
    // A circle in the middle of the cell, about the size of an app icon.
    val d = (min(size.width, size.height) - 8.dp).coerceIn(40.dp, 64.dp)
    val open = Intent().setClassName(context.packageName, NoteWidget.QUICK_NOTE_ACTIVITY)
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    Box(GlanceModifier.fillMaxSize().clickable(actionStartActivity(open)), contentAlignment = Alignment.Center) {
        Box(GlanceModifier.size(d), contentAlignment = Alignment.Center) {
            Image(ImageProvider(R.drawable.amn_note_circle), null, GlanceModifier.size(d))
            Image(ImageProvider(R.drawable.amn_pencil), "Write in your diary", GlanceModifier.size(d * .42f))
        }
    }
}
