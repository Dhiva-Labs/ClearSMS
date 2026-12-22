package com.dhivalabs.clear_sms

import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import android.telephony.SubscriptionManager

/**
 * Fires only while ClearSMS is the default SMS app. As default app we are
 * responsible for persisting the incoming message to the Telephony provider.
 */
class SmsDeliverReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_DELIVER_ACTION) return

        val messages = Telephony.Sms.Intents.getMessagesFromIntent(intent) ?: return
        if (messages.isEmpty()) return

        val sender = messages[0].displayOriginatingAddress ?: return
        val body = messages.joinToString(separator = "") { it.displayMessageBody ?: "" }
        val sentAt = messages[0].timestampMillis
        val subscription = intent.getIntExtra(SubscriptionManager.EXTRA_SUBSCRIPTION_INDEX, -1)
        val app = context.applicationContext

        runInBackground {
            var threadId = 0L
            try {
                threadId = store(app, sender, body, sentAt, subscription)
            } finally {
                // Even if storing failed, the user must see the message.
                if (!MainActivity.isShowingThread(threadId)) {
                    NotificationHelper.notifyIncoming(
                        context = app,
                        sender = sender,
                        displayName = SmsRepository.lookupContactName(app, sender) ?: sender,
                        body = body,
                        threadId = threadId,
                    )
                }
            }
            MainActivity.notifyMessagesChanged(threadId)

            // Piggyback clean-up of old messages on message arrival (throttled internally),
            // so retention works even if the app is never opened.
            OldMessageCleaner.cleanup(app)
        }
    }

    private fun store(
        context: Context, sender: String, body: String, sentAt: Long, subscription: Int
    ): Long {
        val threadId = Telephony.Threads.getOrCreateThreadId(context, sender)
        context.contentResolver.insert(
            Telephony.Sms.Inbox.CONTENT_URI,
            ContentValues().apply {
                put(Telephony.Sms.THREAD_ID, threadId)
                put(Telephony.Sms.ADDRESS, sender)
                put(Telephony.Sms.BODY, body)
                // Arrival time keeps threads in order when a message is delayed
                // or the network clock is off.
                put(Telephony.Sms.DATE, System.currentTimeMillis())
                put(Telephony.Sms.DATE_SENT, sentAt)
                put(Telephony.Sms.READ, 0)
                put(Telephony.Sms.SEEN, 0)
                put(Telephony.Sms.TYPE, Telephony.Sms.MESSAGE_TYPE_INBOX)
                if (subscription >= 0) put(Telephony.Sms.SUBSCRIPTION_ID, subscription)
            }
        )
        return threadId
    }
}
