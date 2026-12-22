package com.dhivalabs.clear_sms

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.PersistableBundle
import android.widget.Toast
import androidx.core.app.RemoteInput

class NotificationActionReceiver : BroadcastReceiver() {

    companion object {
        const val ACTION_COPY_OTP = "com.dhivalabs.clear_sms.COPY_OTP"
        const val ACTION_MARK_READ = "com.dhivalabs.clear_sms.MARK_READ"
        const val ACTION_REPLY = "com.dhivalabs.clear_sms.REPLY"
        const val EXTRA_OTP = "otp"
        const val EXTRA_THREAD_ID = "thread_id"
        const val EXTRA_ADDRESS = "address"
        const val EXTRA_NOTIFICATION_ID = "notification_id"
        const val KEY_REPLY = "reply_text"
    }

    override fun onReceive(context: Context, intent: Intent) {
        val app = context.applicationContext
        val threadId = intent.getLongExtra(EXTRA_THREAD_ID, 0L)

        when (intent.action) {
            ACTION_COPY_OTP -> {
                copyCode(context, intent.getStringExtra(EXTRA_OTP) ?: return)
                finish(app, intent, threadId)
            }
            ACTION_MARK_READ -> finish(app, intent, threadId)
            ACTION_REPLY -> {
                val text = RemoteInput.getResultsFromIntent(intent)
                    ?.getCharSequence(KEY_REPLY)?.toString()?.trim()
                val address = intent.getStringExtra(EXTRA_ADDRESS)
                if (text.isNullOrEmpty() || address == null) return
                runInBackground {
                    try {
                        SmsRepository.sendSms(app, address, text)
                        SmsRepository.markThreadRead(app, threadId)
                        cancel(app, intent)
                    } catch (_: Exception) {
                        NotificationHelper.notifyReplyFailed(
                            app, intent.getIntExtra(EXTRA_NOTIFICATION_ID, 0), threadId, text
                        )
                    }
                    MainActivity.notifyMessagesChanged(threadId)
                }
            }
        }
    }

    private fun finish(app: Context, intent: Intent, threadId: Long) {
        cancel(app, intent)
        runInBackground {
            SmsRepository.markThreadRead(app, threadId)
            MainActivity.notifyMessagesChanged(threadId)
        }
    }

    private fun cancel(context: Context, intent: Intent) {
        context.getSystemService(NotificationManager::class.java)
            .cancel(intent.getIntExtra(EXTRA_NOTIFICATION_ID, 0))
    }

    private fun copyCode(context: Context, otp: String) {
        val clip = ClipData.newPlainText("OTP", otp)
        clip.description.extras = PersistableBundle().apply {
            putBoolean("android.content.extra.IS_SENSITIVE", true)
        }
        context.getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
        // Android 13+ shows its own clipboard confirmation overlay.
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            Toast.makeText(context, "Code copied", Toast.LENGTH_SHORT).show()
        }
    }
}
