package com.dhivalabs.clear_sms

import android.content.Context
import android.provider.Telephony

/**
 * Deletes old promotions and old verification codes, each only if the user
 * turned it on. Anything from a phone number or saved contact is kept.
 */
object OldMessageCleaner {

    private const val THROTTLE_MS = 6 * 60 * 60 * 1000L // at most every 6 hours

    /** Returns the number of messages deleted. */
    @Synchronized
    fun cleanup(context: Context, force: Boolean = false): Int {
        val promos = AppSettings.autoDeletePromos(context)
        val codeHours = AppSettings.otpRetentionHours(context)
        if ((!promos && codeHours <= 0) || !SmsRole.isHeld(context)) return 0
        val now = System.currentTimeMillis()
        if (!force && now - AppSettings.lastCleanup(context) < THROTTLE_MS) return 0

        var deleted = 0
        try {
            // Routine runs only look at messages that expired since the last run.
            if (promos) {
                val cutoff = now - AppSettings.promoRetentionDays(context) * 86_400_000L
                val from = if (force) 0L else AppSettings.cleanedUpTo(context)
                deleted += sweep(context, from, cutoff) { sender, body ->
                    SmsClassifier.classify(sender, body) == SmsClassifier.CATEGORY_PROMOTION
                }
                AppSettings.setCleanedUpTo(context, cutoff)
            }
            if (codeHours > 0) {
                val cutoff = now - codeHours * 3_600_000L
                val from = if (force) 0L else AppSettings.codesCleanedUpTo(context)
                deleted += sweep(context, from, cutoff) { _, body ->
                    SmsClassifier.extractOtp(body) != null
                }
                AppSettings.setCodesCleanedUpTo(context, cutoff)
            }
        } catch (_: Exception) {
            return deleted // Not recorded as done, so the next run tries again.
        }
        AppSettings.setLastCleanup(context, now)
        return deleted
    }

    private fun sweep(
        context: Context, from: Long, cutoff: Long, matches: (String, String) -> Boolean
    ): Int {
        val ids = ArrayList<Long>()
        context.contentResolver.query(
            Telephony.Sms.CONTENT_URI,
            arrayOf(Telephony.Sms._ID, Telephony.Sms.ADDRESS, Telephony.Sms.BODY),
            "${Telephony.Sms.DATE} >= ? AND ${Telephony.Sms.DATE} < ? " +
                "AND ${Telephony.Sms.TYPE} = ?",
            arrayOf(
                from.toString(), cutoff.toString(),
                Telephony.Sms.MESSAGE_TYPE_INBOX.toString()
            ),
            null
        )?.use { c ->
            while (c.moveToNext()) {
                val address = c.getString(1) ?: continue
                if (SmsClassifier.isPhoneNumber(address)) continue
                if (matches(address, c.getString(2) ?: "") &&
                    SmsRepository.lookupContactName(context, address) == null
                ) {
                    ids.add(c.getLong(0))
                }
            }
        }
        return ids.chunked(200).sumOf { chunk ->
            context.contentResolver.delete(
                Telephony.Sms.CONTENT_URI,
                "${Telephony.Sms._ID} IN (${chunk.joinToString(",")})",
                null
            )
        }
    }
}
