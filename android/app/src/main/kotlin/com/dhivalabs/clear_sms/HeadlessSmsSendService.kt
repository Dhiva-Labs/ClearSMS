package com.dhivalabs.clear_sms

import android.app.Service
import android.content.Intent
import android.os.IBinder
import android.util.Log
import kotlin.concurrent.thread

/**
 * Required component for the default-SMS-app role: handles "respond via
 * message" quick replies from the in-call screen.
 */
class HeadlessSmsSendService : Service() {

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val recipient = SmsLink.recipient(intent?.data?.encodedSchemeSpecificPart)
        val body = intent?.getStringExtra(Intent.EXTRA_TEXT)
        if (recipient == null || body.isNullOrBlank()) {
            stopSelf(startId)
            return START_NOT_STICKY
        }
        thread {
            try {
                SmsRepository.sendSms(applicationContext, recipient, body)
            } catch (e: Exception) {
                Log.e("ClearSMS", "Quick reply failed: ${e.javaClass.simpleName}")
            } finally {
                stopSelf(startId)
            }
        }
        return START_NOT_STICKY
    }
}
