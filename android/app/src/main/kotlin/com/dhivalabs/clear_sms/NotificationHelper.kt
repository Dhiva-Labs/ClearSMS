package com.dhivalabs.clear_sms

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.Person
import androidx.core.app.RemoteInput

object NotificationHelper {

    const val CHANNEL_PERSONAL = "personal"
    const val CHANNEL_OTP = "otp"
    const val CHANNEL_TRANSACTION = "transaction"
    const val CHANNEL_ORDER = "order"
    const val CHANNEL_PROMOTION = "promotion"

    private const val ACCENT = 0xFF3D5AFE.toInt()
    private const val MMS_NOTIFICATION_ID = -2

    fun ensureChannels(context: Context) {
        fun channel(id: String, name: String, importance: Int, desc: String) =
            NotificationChannel(id, name, importance).apply { description = desc }

        manager(context).createNotificationChannels(
            listOf(
                channel(
                    CHANNEL_PERSONAL, "Personal messages",
                    NotificationManager.IMPORTANCE_HIGH,
                    "Messages from people"
                ),
                channel(
                    CHANNEL_OTP, "OTP & verification codes",
                    NotificationManager.IMPORTANCE_HIGH,
                    "One-time passwords with quick copy"
                ),
                channel(
                    CHANNEL_TRANSACTION, "Transactions",
                    NotificationManager.IMPORTANCE_DEFAULT,
                    "Bank, card and wallet alerts"
                ),
                channel(
                    CHANNEL_ORDER, "Orders & updates",
                    NotificationManager.IMPORTANCE_DEFAULT,
                    "Orders, bookings, deliveries and service notices"
                ),
                // Promotions are silent by design: visible in the shade if you
                // pull it down, but they never buzz or ping.
                channel(
                    CHANNEL_PROMOTION, "Promotions (silent)",
                    NotificationManager.IMPORTANCE_LOW,
                    "Offers and marketing, delivered silently"
                ),
            )
        )
    }

    fun notificationId(threadId: Long): Int = (threadId % Int.MAX_VALUE).toInt()

    fun cancelThread(context: Context, threadId: Long) =
        manager(context).cancel(notificationId(threadId))

    fun notifyIncoming(
        context: Context,
        sender: String,
        displayName: String,
        body: String,
        threadId: Long,
    ) {
        ensureChannels(context)
        val id = notificationId(threadId)
        val otp = SmsClassifier.extractOtp(body)
        // Same rule as the inbox: codes stand out, saved contacts are personal.
        val category = when {
            otp != null -> SmsClassifier.CATEGORY_OTP
            displayName != sender -> SmsClassifier.CATEGORY_PERSONAL
            else -> SmsClassifier.classify(sender, body)
        }
        val channel = when (category) {
            SmsClassifier.CATEGORY_OTP -> CHANNEL_OTP
            SmsClassifier.CATEGORY_TRANSACTION -> CHANNEL_TRANSACTION
            SmsClassifier.CATEGORY_ORDER -> CHANNEL_ORDER
            SmsClassifier.CATEGORY_PROMOTION -> CHANNEL_PROMOTION
            else -> CHANNEL_PERSONAL
        }

        val warning = if (displayName == sender && AppSettings.scamWarnings(context)) {
            ScamDetector.check(sender, body)
        } else null

        val builder = base(context, channel, id, threadId)
            .setSubText(warning?.let { "Possible scam" })
            // The lock screen shows who wrote, never the text or a code,
            // unless the user allows sensitive content there.
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setPublicVersion(
                base(context, channel, id, threadId)
                    .setContentTitle(displayName)
                    .setContentText("New message")
                    .build()
            )

        if (otp != null) {
            // Lead with the code so it's readable at a glance, and offer
            // one-tap copy without opening the app.
            builder
                .setContentTitle("$otp — your code")
                .setContentText("From $displayName")
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .addAction(
                    0, "Copy code",
                    action(context, NotificationActionReceiver.ACTION_COPY_OTP, id, threadId) {
                        putExtra(NotificationActionReceiver.EXTRA_OTP, otp)
                    }
                )
        } else if (category == SmsClassifier.CATEGORY_PERSONAL) {
            // Keep earlier unread messages of the same chat visible.
            val shown = manager(context).activeNotifications
                .firstOrNull { it.id == id }?.notification
                ?.let(NotificationCompat.MessagingStyle::extractMessagingStyleFromNotification)
            val style = shown ?: NotificationCompat.MessagingStyle(
                Person.Builder().setName("You").build()
            )
            style.addMessage(
                body, System.currentTimeMillis(),
                Person.Builder().setName(displayName).build()
            )
            builder
                .setContentTitle(displayName)
                .setContentText(body)
                .setStyle(style)
                .setPriority(NotificationCompat.PRIORITY_HIGH)
        } else {
            builder
                .setContentTitle(displayName)
                .setContentText(body)
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            if (category == SmsClassifier.CATEGORY_PROMOTION) {
                builder.setPriority(NotificationCompat.PRIORITY_LOW).setSilent(true)
            }
        }

        if (otp == null && SmsClassifier.isPhoneNumber(sender)) {
            builder.addAction(replyAction(context, id, threadId, sender))
        }
        builder.addAction(
            0, "Mark as read",
            action(context, NotificationActionReceiver.ACTION_MARK_READ, id, threadId)
        )
        manager(context).notify(id, builder.build())
    }

    /** The typed reply is shown so it isn't lost. */
    fun notifyReplyFailed(context: Context, id: Int, threadId: Long, text: String) {
        manager(context).notify(
            id,
            base(context, CHANNEL_PERSONAL, id, threadId)
                .setContentTitle("Reply not sent")
                .setContentText(text)
                .setStyle(NotificationCompat.BigTextStyle().bigText(text))
                .build()
        )
    }

    fun notifyUnsupportedMms(context: Context) {
        ensureChannels(context)
        val text = "ClearSMS can't open picture or group messages yet. " +
            "Ask the sender to share it another way."
        manager(context).notify(
            MMS_NOTIFICATION_ID,
            NotificationCompat.Builder(context, CHANNEL_PERSONAL)
                .setSmallIcon(R.drawable.ic_notification)
                .setColor(ACCENT)
                .setAutoCancel(true)
                .setContentTitle("Multimedia message received")
                .setContentText(text)
                .setStyle(NotificationCompat.BigTextStyle().bigText(text))
                .build()
        )
    }

    private fun manager(context: Context) =
        context.getSystemService(NotificationManager::class.java)

    private fun base(
        context: Context, channel: String, id: Int, threadId: Long
    ): NotificationCompat.Builder {
        val open = Intent(context, MainActivity::class.java).apply {
            action = Intent.ACTION_VIEW
            putExtra(MainActivity.EXTRA_THREAD_ID, threadId)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        return NotificationCompat.Builder(context, channel)
            .setSmallIcon(R.drawable.ic_notification)
            .setColor(ACCENT)
            .setAutoCancel(true)
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setContentIntent(
                PendingIntent.getActivity(
                    context, id, open,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
            )
    }

    private fun action(
        context: Context, name: String, id: Int, threadId: Long,
        mutability: Int = PendingIntent.FLAG_IMMUTABLE,
        extras: Intent.() -> Unit = {},
    ): PendingIntent = PendingIntent.getBroadcast(
        context, id,
        Intent(context, NotificationActionReceiver::class.java).apply {
            action = name
            putExtra(NotificationActionReceiver.EXTRA_NOTIFICATION_ID, id)
            putExtra(NotificationActionReceiver.EXTRA_THREAD_ID, threadId)
            extras()
        },
        PendingIntent.FLAG_UPDATE_CURRENT or mutability
    )

    private fun replyAction(
        context: Context, id: Int, threadId: Long, address: String
    ): NotificationCompat.Action {
        // Android writes the typed text into this intent, so it must be mutable.
        val mutable = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            PendingIntent.FLAG_MUTABLE
        } else {
            0
        }
        val intent =
            action(context, NotificationActionReceiver.ACTION_REPLY, id, threadId, mutable) {
                putExtra(NotificationActionReceiver.EXTRA_ADDRESS, address)
            }
        return NotificationCompat.Action.Builder(0, "Reply", intent)
            .addRemoteInput(
                RemoteInput.Builder(NotificationActionReceiver.KEY_REPLY)
                    .setLabel("Text message").build()
            )
            .build()
    }
}
