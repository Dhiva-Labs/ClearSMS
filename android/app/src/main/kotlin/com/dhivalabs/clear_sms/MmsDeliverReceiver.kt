package com.dhivalabs.clear_sms

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Required component for the default-SMS-app role. MMS download is not
 * implemented, so tell the user one arrived instead of dropping it silently.
 */
class MmsDeliverReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        NotificationHelper.notifyUnsupportedMms(context)
    }
}
