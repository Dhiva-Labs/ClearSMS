package com.dhivalabs.clear_sms

import android.content.BroadcastReceiver
import android.util.Log
import java.util.concurrent.Executors

// One thread keeps messages in arrival order.
private val executor = Executors.newSingleThreadExecutor()

/** Runs [work] off the main thread while keeping the broadcast alive. */
fun BroadcastReceiver.runInBackground(work: () -> Unit) {
    val pending = goAsync()
    executor.execute {
        try {
            work()
        } catch (e: Exception) {
            // Never log message content.
            Log.e("ClearSMS", "Background work failed: ${e.javaClass.simpleName}")
        } finally {
            pending.finish()
        }
    }
}
