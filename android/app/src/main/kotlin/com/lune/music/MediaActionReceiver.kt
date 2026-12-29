package com.lune.music

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Receives taps on the notification's previous / play-pause / next actions. */
class MediaActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val command = when (intent.action) {
            LuneMediaSession.ACTION_TOGGLE -> "toggle"
            LuneMediaSession.ACTION_NEXT -> "next"
            LuneMediaSession.ACTION_PREVIOUS -> "previous"
            LuneMediaSession.ACTION_FAVORITE -> "favorite"
            LuneMediaSession.ACTION_CLOSE -> "close"
            else -> return
        }
        LuneMediaSession.dispatch(context, command)
    }
}
