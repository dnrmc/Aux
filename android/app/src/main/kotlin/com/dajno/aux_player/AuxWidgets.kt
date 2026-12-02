package com.dajno.aux_player

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.RectF
import android.net.Uri
import android.support.v4.media.session.PlaybackStateCompat
import android.view.View
import android.widget.RemoteViews
import androidx.media.session.MediaButtonReceiver
import org.json.JSONArray

object AuxWidgets {
    const val ACTION_SCHEME = "aux"
    private const val PREFS = "aux_widgets"
    private const val KEY_TITLE = "title"
    private const val KEY_ARTIST = "artist"
    private const val KEY_PLAYING = "playing"
    private const val KEY_COVER = "cover"
    private const val KEY_SHORTCUTS = "shortcuts"
    private const val COVER_PIXELS = 256
    private const val COVER_CORNER_RATIO = 0.12f
    private const val OPEN_APP_REQUEST = 100
    private const val SHORTCUT_REQUEST_BASE = 200
    private val slotIds = intArrayOf(R.id.widget_slot_0, R.id.widget_slot_1, R.id.widget_slot_2, R.id.widget_slot_3)
    private val slotIconIds = intArrayOf(R.id.widget_slot_icon_0, R.id.widget_slot_icon_1, R.id.widget_slot_icon_2, R.id.widget_slot_icon_3)
    private val slotLabelIds = intArrayOf(R.id.widget_slot_label_0, R.id.widget_slot_label_1, R.id.widget_slot_label_2, R.id.widget_slot_label_3)

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun saveNowPlaying(context: Context, title: String?, artist: String?, playing: Boolean, cover: String?) {
        prefs(context).edit()
            .putString(KEY_TITLE, title)
            .putString(KEY_ARTIST, artist)
            .putBoolean(KEY_PLAYING, playing)
            .putString(KEY_COVER, cover)
            .apply()
        refresh(context)
    }

    fun saveShortcuts(context: Context, json: String) {
        prefs(context).edit().putString(KEY_SHORTCUTS, json).apply()
        refresh(context)
    }

    fun refresh(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        for (provider in listOf(NowPlayingWidget::class.java, CompactWidget::class.java, ShortcutsWidget::class.java)) {
            val ids = manager.getAppWidgetIds(ComponentName(context, provider))
            if (ids.isEmpty()) continue
            val views = when (provider) {
                NowPlayingWidget::class.java -> player(context, R.layout.widget_now_playing)
                CompactWidget::class.java -> player(context, R.layout.widget_compact)
                else -> shortcuts(context)
            }
            manager.updateAppWidget(ids, views)
        }
    }

    fun player(context: Context, layout: Int): RemoteViews {
        val prefs = prefs(context)
        val views = RemoteViews(context.packageName, layout)
        views.setTextViewText(R.id.widget_title, prefs.getString(KEY_TITLE, null) ?: "Aux")
        views.setTextViewText(R.id.widget_artist, prefs.getString(KEY_ARTIST, null) ?: "Tap to open")
        val cover = prefs.getString(KEY_COVER, null)?.let { loadCover(it) }
        if (cover != null) views.setImageViewBitmap(R.id.widget_cover, cover) else views.setImageViewResource(R.id.widget_cover, R.drawable.launch_logo)
        val playing = prefs.getBoolean(KEY_PLAYING, false)
        views.setImageViewResource(R.id.widget_play_pause, if (playing) R.drawable.widget_pause else R.drawable.widget_play)
        views.setOnClickPendingIntent(R.id.widget_play_pause, media(context, PlaybackStateCompat.ACTION_PLAY_PAUSE))
        views.setOnClickPendingIntent(R.id.widget_next, media(context, PlaybackStateCompat.ACTION_SKIP_TO_NEXT))
        if (layout == R.layout.widget_now_playing) {
            views.setOnClickPendingIntent(R.id.widget_previous, media(context, PlaybackStateCompat.ACTION_SKIP_TO_PREVIOUS))
        }
        views.setOnClickPendingIntent(R.id.widget_root, open(context, null, OPEN_APP_REQUEST))
        return views
    }

    fun shortcuts(context: Context): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_shortcuts)
        val items = try {
            JSONArray(prefs(context).getString(KEY_SHORTCUTS, "[]"))
        } catch (e: Exception) {
            JSONArray()
        }
        views.setViewVisibility(R.id.widget_empty, if (items.length() == 0) View.VISIBLE else View.GONE)
        views.setViewVisibility(R.id.widget_slots, if (items.length() == 0) View.GONE else View.VISIBLE)
        for (slot in slotIds.indices) {
            if (slot >= items.length()) {
                views.setViewVisibility(slotIds[slot], View.GONE)
                continue
            }
            val item = items.getJSONObject(slot)
            views.setViewVisibility(slotIds[slot], View.VISIBLE)
            views.setTextViewText(slotLabelIds[slot], item.optString("name"))
            views.setImageViewResource(slotIconIds[slot], if (item.optString("kind") == "station") R.drawable.widget_radio else R.drawable.widget_playlist)
            views.setOnClickPendingIntent(slotIds[slot], open(context, item.optString("uri"), SHORTCUT_REQUEST_BASE + slot))
        }
        return views
    }

    private fun media(context: Context, action: Long): PendingIntent =
        MediaButtonReceiver.buildMediaButtonPendingIntent(context, action)

    private fun open(context: Context, uri: String?, requestCode: Int): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            if (!uri.isNullOrEmpty()) {
                action = Intent.ACTION_VIEW
                data = Uri.parse(uri)
            }
        }
        return PendingIntent.getActivity(context, requestCode, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    private fun loadCover(path: String): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        if (bounds.outWidth <= 0) return null
        var sample = 1
        while (bounds.outWidth / (sample * 2) >= COVER_PIXELS) sample *= 2
        val source = BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample }) ?: return null
        val side = minOf(source.width, source.height)
        val output = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(output)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        val rect = RectF(0f, 0f, side.toFloat(), side.toFloat())
        val corner = side * COVER_CORNER_RATIO
        canvas.drawRoundRect(rect, corner, corner, paint)
        paint.xfermode = PorterDuffXfermode(PorterDuff.Mode.SRC_IN)
        canvas.drawBitmap(source, ((side - source.width) / 2).toFloat(), ((side - source.height) / 2).toFloat(), paint)
        return output
    }
}

abstract class AuxWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        AuxWidgets.refresh(context)
    }
}

class NowPlayingWidget : AuxWidgetProvider()

class CompactWidget : AuxWidgetProvider()

class ShortcutsWidget : AuxWidgetProvider()
