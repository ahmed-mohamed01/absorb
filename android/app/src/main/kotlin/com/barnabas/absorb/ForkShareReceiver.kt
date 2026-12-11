package com.barnabas.absorb

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle

// Fork-owned: Lectern in the system share menu for text. app_links only
// reads VIEW intents, so the shared text is handed to MainActivity as
// lectern://book?link=<text>&t=<now>, which the app reads like its other
// links (book_link_opener.dart). The time lets the app ignore the replay
// Android sends when it recreates a dead task from this intent. See
// FORK_NOTES.md.
class ForkShareReceiver : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val text = if (intent?.action == Intent.ACTION_SEND) {
            intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
        } else {
            null
        }
        if (!text.isNullOrBlank()) {
            val link = Uri.Builder().scheme("lectern").authority("book")
                .appendQueryParameter("link", text.take(4096))
                .appendQueryParameter("t", System.currentTimeMillis().toString()).build()
            startActivity(
                Intent(Intent.ACTION_VIEW, link, this, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            )
        }
        finish()
    }
}
