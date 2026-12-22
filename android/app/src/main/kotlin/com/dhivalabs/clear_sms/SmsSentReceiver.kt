package com.dhivalabs.clear_sms

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony

/** The radio's verdict on an outgoing message: moves it to Sent or Failed. */
class SmsSentReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val uri = intent.data ?: return
        val sent = resultCode == Activity.RESULT_OK
        val app = context.applicationContext
        runInBackground {
            // Long messages report once per part: one failed part fails the
            // whole message, whatever order the reports arrive in.
            if (!sent) {
                SmsRepository.setMessageType(app, uri, Telephony.Sms.MESSAGE_TYPE_FAILED)
            } else if (SmsRepository.messageType(app, uri) == Telephony.Sms.MESSAGE_TYPE_OUTBOX) {
                SmsRepository.setMessageType(app, uri, Telephony.Sms.MESSAGE_TYPE_SENT)
            }
            MainActivity.notifyMessagesChanged(null)
        }
    }
}
