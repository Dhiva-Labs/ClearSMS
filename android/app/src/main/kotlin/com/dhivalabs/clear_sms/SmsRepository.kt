package com.dhivalabs.clear_sms

import android.app.PendingIntent
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.ContactsContract
import android.provider.Telephony
import android.telephony.SmsManager
import android.telephony.SubscriptionManager
import java.util.concurrent.ConcurrentHashMap

class NotDefaultSmsAppException : IllegalStateException("ClearSMS is not the default SMS app")

/** All calls hit content providers: never use from the main thread. */
object SmsRepository {

    private const val NO_CONTACT = ""
    private const val STALE_OUTBOX_MS = 10 * 60 * 1000L

    // Draft rows from other apps are not messages.
    private const val REAL_MESSAGES =
        "${Telephony.Sms.ADDRESS} IS NOT NULL AND " +
            "${Telephony.Sms.TYPE} != ${Telephony.Sms.MESSAGE_TYPE_DRAFT}"

    private val contactCache = ConcurrentHashMap<String, String>()

    /** Latest message of a thread, classified once and reused across refreshes. */
    private class Head(
        val address: String,
        val body: String,
        val date: Long,
        val category: String,
    )

    private val headCache = HashMap<Long, Head>() // by message id; guarded by its lock

    fun clearContactCache() = contactCache.clear()

    fun lookupContactName(context: Context, address: String): String? {
        // Business sender IDs ("VM-HDFCBK") can't be contacts. Skipping them
        // avoids most lookups, and false hits from keypad-letter matching.
        if (address.none(Char::isDigit) || address.any(Char::isLetter)) return null
        contactCache[address]?.let { return it.ifEmpty { null } }
        // Without the permission nothing is known yet, so don't cache a miss.
        if (context.checkSelfPermission(android.Manifest.permission.READ_CONTACTS) !=
            PackageManager.PERMISSION_GRANTED
        ) return null
        return try {
            val uri = Uri.withAppendedPath(
                ContactsContract.PhoneLookup.CONTENT_FILTER_URI, Uri.encode(address)
            )
            val name = context.contentResolver.query(
                uri, arrayOf(ContactsContract.PhoneLookup.DISPLAY_NAME), null, null, null
            )?.use { c -> if (c.moveToFirst()) c.getString(0) else null }
            contactCache[address] = name ?: NO_CONTACT
            name
        } catch (_: Exception) {
            null
        }
    }

    /** Contacts whose name or number matches [query], for the compose screen. */
    fun searchContacts(context: Context, query: String): List<Map<String, Any?>> {
        if (query.isBlank() ||
            context.checkSelfPermission(android.Manifest.permission.READ_CONTACTS) !=
            PackageManager.PERMISSION_GRANTED
        ) return emptyList()
        val phone = ContactsContract.CommonDataKinds.Phone.CONTENT_FILTER_URI
        val seen = HashSet<String>()
        val found = ArrayList<Map<String, Any?>>()
        context.contentResolver.query(
            Uri.withAppendedPath(phone, Uri.encode(query.trim())),
            arrayOf(
                ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
                ContactsContract.CommonDataKinds.Phone.NUMBER,
            ),
            null, null, null
        )?.use { c ->
            while (c.moveToNext() && found.size < 20) {
                val number = c.getString(1) ?: continue
                val name = c.getString(0) ?: number
                val key = name + "|" + number.filter(Char::isDigit).takeLast(10)
                if (seen.add(key)) found.add(mapOf("name" to name, "address" to number))
            }
        }
        return found
    }

    /**
     * One entry per thread: latest message, unread count, contact name and
     * category (classified from the latest message).
     *
     * The full scan reads only small integer columns. Message text is loaded
     * just for each thread's latest message, and only when it has changed.
     */
    fun getConversations(context: Context): List<Map<String, Any?>> {
        requireDefault(context)
        class Row(val messageId: Long, var unread: Int)

        val threads = LinkedHashMap<Long, Row>()
        context.contentResolver.query(
            Telephony.Sms.CONTENT_URI,
            arrayOf(
                Telephony.Sms._ID, Telephony.Sms.THREAD_ID,
                Telephony.Sms.READ, Telephony.Sms.TYPE
            ),
            REAL_MESSAGES, null,
            "${Telephony.Sms.DATE} DESC, ${Telephony.Sms._ID} DESC"
        )?.use { c ->
            while (c.moveToNext()) {
                val threadId = c.getLong(1)
                val unread =
                    c.getInt(2) == 0 && c.getInt(3) == Telephony.Sms.MESSAGE_TYPE_INBOX
                // Rows come newest-first: the first one per thread is its latest.
                val row = threads.getOrPut(threadId) { Row(c.getLong(0), 0) }
                if (unread) row.unread++
            }
        }

        val heads = loadHeads(context, threads.values.map { it.messageId })
        return threads.mapNotNull { (threadId, row) ->
            val head = heads[row.messageId] ?: return@mapNotNull null
            val name = lookupContactName(context, head.address)
            mapOf(
                "threadId" to threadId,
                "address" to head.address,
                "displayName" to (name ?: head.address),
                "isContact" to (name != null),
                "snippet" to head.body,
                "date" to head.date,
                "unread" to row.unread,
                // A saved contact is always personal, whatever the content.
                "category" to
                    if (name != null) SmsClassifier.CATEGORY_PERSONAL else head.category,
            )
        }
    }

    private fun loadHeads(context: Context, ids: List<Long>): Map<Long, Head> =
        synchronized(headCache) {
            headCache.keys.retainAll(ids.toHashSet())
            for (chunk in ids.filterNot(headCache::containsKey).chunked(400)) {
                context.contentResolver.query(
                    Telephony.Sms.CONTENT_URI,
                    arrayOf(
                        Telephony.Sms._ID, Telephony.Sms.ADDRESS,
                        Telephony.Sms.BODY, Telephony.Sms.DATE
                    ),
                    "${Telephony.Sms._ID} IN (${chunk.joinToString(",")})",
                    null, null
                )?.use { c ->
                    while (c.moveToNext()) {
                        val address = c.getString(1) ?: continue
                        val body = c.getString(2) ?: ""
                        headCache[c.getLong(0)] = Head(
                            address, body, c.getLong(3), SmsClassifier.classify(address, body)
                        )
                    }
                }
            }
            HashMap(headCache)
        }

    /**
     * One page of a thread, newest first. Pass the date and id of the oldest
     * message already shown to get the page before it.
     */
    fun getMessages(
        context: Context, threadId: Long, beforeDate: Long?, beforeId: Long?, limit: Int
    ): List<Map<String, Any?>> {
        requireDefault(context)
        var where = "$REAL_MESSAGES AND ${Telephony.Sms.THREAD_ID} = ?"
        val args = arrayListOf(threadId.toString())
        if (beforeDate != null && beforeId != null) {
            where += " AND (${Telephony.Sms.DATE} < ? OR " +
                "(${Telephony.Sms.DATE} = ? AND ${Telephony.Sms._ID} < ?))"
            args += listOf(beforeDate.toString(), beforeDate.toString(), beforeId.toString())
        }
        val messages = ArrayList<Map<String, Any?>>(limit)
        val now = System.currentTimeMillis()
        context.contentResolver.query(
            Telephony.Sms.CONTENT_URI,
            arrayOf(
                Telephony.Sms._ID, Telephony.Sms.ADDRESS, Telephony.Sms.BODY,
                Telephony.Sms.DATE, Telephony.Sms.TYPE
            ),
            where, args.toTypedArray(),
            "${Telephony.Sms.DATE} DESC, ${Telephony.Sms._ID} DESC"
        )?.use { c ->
            while (messages.size < limit && c.moveToNext()) {
                val body = c.getString(2) ?: ""
                val date = c.getLong(3)
                val status = when (c.getInt(4)) {
                    Telephony.Sms.MESSAGE_TYPE_INBOX -> "received"
                    Telephony.Sms.MESSAGE_TYPE_FAILED -> "failed"
                    Telephony.Sms.MESSAGE_TYPE_OUTBOX, Telephony.Sms.MESSAGE_TYPE_QUEUED ->
                        // The phone never reported back (e.g. it was switched off).
                        if (now - date > STALE_OUTBOX_MS) "failed" else "sending"
                    else -> "sent"
                }
                messages.add(
                    mapOf(
                        "id" to c.getLong(0),
                        "address" to c.getString(1),
                        "body" to body,
                        "date" to date,
                        "status" to status,
                        "otp" to
                            if (status == "received") SmsClassifier.extractOtp(body) else null,
                    )
                )
            }
        }
        return messages
    }

    /**
     * Stores the message in the Outbox and hands it to the radio.
     * [SmsSentReceiver] later moves it to Sent or Failed. Returns the thread id.
     */
    fun sendSms(context: Context, address: String, body: String): Long {
        requireDefault(context)
        val threadId = Telephony.Threads.getOrCreateThreadId(context, address)
        val subscription = replySubscription(context, threadId)
        val uri = context.contentResolver.insert(
            Telephony.Sms.CONTENT_URI,
            ContentValues().apply {
                put(Telephony.Sms.THREAD_ID, threadId)
                put(Telephony.Sms.ADDRESS, address)
                put(Telephony.Sms.BODY, body)
                put(Telephony.Sms.DATE, System.currentTimeMillis())
                put(Telephony.Sms.READ, 1)
                put(Telephony.Sms.SEEN, 1)
                put(Telephony.Sms.TYPE, Telephony.Sms.MESSAGE_TYPE_OUTBOX)
                if (subscription != null) put(Telephony.Sms.SUBSCRIPTION_ID, subscription)
            }
        ) ?: throw IllegalStateException("Could not store the message")

        try {
            val smsManager = smsManager(context, subscription)
            val parts = smsManager.divideMessage(body)
            val sentIntents = ArrayList<PendingIntent>(parts.size)
            for (i in parts.indices) {
                sentIntents += PendingIntent.getBroadcast(
                    context, i,
                    Intent(context, SmsSentReceiver::class.java).setData(uri),
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
            }
            if (parts.size > 1) {
                smsManager.sendMultipartTextMessage(address, null, parts, sentIntents, null)
            } else {
                smsManager.sendTextMessage(address, null, body, sentIntents[0], null)
            }
        } catch (_: Exception) {
            // Keep the text: the thread shows it as failed, with a retry.
            setMessageType(context, uri, Telephony.Sms.MESSAGE_TYPE_FAILED)
        }
        return threadId
    }

    /** Sends a failed message again, replacing the failed copy. */
    fun resend(context: Context, messageId: Long): Boolean {
        requireDefault(context)
        val uri = ContentUris.withAppendedId(Telephony.Sms.CONTENT_URI, messageId)
        val (address, body) = context.contentResolver.query(
            uri, arrayOf(Telephony.Sms.ADDRESS, Telephony.Sms.BODY), null, null, null
        )?.use { c ->
            if (c.moveToFirst()) c.getString(0) to (c.getString(1) ?: "") else null
        } ?: return false
        if (address.isNullOrBlank() || body.isEmpty()) return false
        sendSms(context, address, body)
        context.contentResolver.delete(uri, null, null)
        return true
    }

    fun setMessageType(context: Context, uri: Uri, type: Int) {
        try {
            context.contentResolver.update(
                uri, ContentValues().apply { put(Telephony.Sms.TYPE, type) }, null, null
            )
        } catch (_: Exception) {
            // No longer the default SMS app.
        }
    }

    fun messageType(context: Context, uri: Uri): Int? = try {
        context.contentResolver.query(uri, arrayOf(Telephony.Sms.TYPE), null, null, null)
            ?.use { c -> if (c.moveToFirst()) c.getInt(0) else null }
    } catch (_: Exception) {
        null
    }

    /**
     * On dual-SIM phones, reply from the SIM that last received a message in
     * this thread. Null means the phone's default SMS SIM.
     */
    private fun replySubscription(context: Context, threadId: Long): Int? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return null
        return try {
            context.contentResolver.query(
                Telephony.Sms.CONTENT_URI, arrayOf(Telephony.Sms.SUBSCRIPTION_ID),
                "${Telephony.Sms.THREAD_ID} = ? AND " +
                    "${Telephony.Sms.TYPE} = ${Telephony.Sms.MESSAGE_TYPE_INBOX}",
                arrayOf(threadId.toString()), "${Telephony.Sms.DATE} DESC"
            )?.use { c -> if (c.moveToFirst() && !c.isNull(0)) c.getInt(0) else null }
                // Ignore SIMs that are no longer in the phone.
                ?.takeIf { it >= 0 && SubscriptionManager.getSlotIndex(it) >= 0 }
        } catch (_: Exception) {
            null
        }
    }

    @Suppress("DEPRECATION")
    private fun smsManager(context: Context, subscription: Int?): SmsManager =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val manager = context.getSystemService(SmsManager::class.java)
            if (subscription == null) manager else manager.createForSubscriptionId(subscription)
        } else if (subscription != null) {
            SmsManager.getSmsManagerForSubscriptionId(subscription)
        } else {
            SmsManager.getDefault()
        }

    fun markThreadRead(context: Context, threadId: Long) {
        if (!SmsRole.isHeld(context)) return
        val values = ContentValues().apply {
            put(Telephony.Sms.READ, 1)
            put(Telephony.Sms.SEEN, 1)
        }
        try {
            context.contentResolver.update(
                Telephony.Sms.CONTENT_URI, values,
                "${Telephony.Sms.THREAD_ID} = ? AND ${Telephony.Sms.READ} = 0",
                arrayOf(threadId.toString())
            )
        } catch (_: Exception) {
            // Lost the default role in between.
        }
    }

    fun deleteThread(context: Context, threadId: Long): Boolean =
        delete(context, "${Telephony.Sms.THREAD_ID} = ?", threadId)

    fun deleteMessage(context: Context, messageId: Long): Boolean =
        delete(context, "${Telephony.Sms._ID} = ?", messageId)

    private fun delete(context: Context, where: String, id: Long): Boolean {
        if (!SmsRole.isHeld(context)) return false
        return try {
            context.contentResolver.delete(
                Telephony.Sms.CONTENT_URI, where, arrayOf(id.toString())
            ) > 0
        } catch (_: Exception) {
            false
        }
    }

    private fun requireDefault(context: Context) {
        if (!SmsRole.isHeld(context)) throw NotDefaultSmsAppException()
    }
}
