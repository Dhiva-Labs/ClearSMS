package com.dhivalabs.clear_sms

import android.content.Context
import android.provider.Telephony

/**
 * Deletes promotional messages older than the configured retention period.
 * Off unless the user turns it on. Only inbox messages classified as
 * promotions are touched; anything from a phone number or saved contact is kept.
 */
object PromoCleaner {

    private const val THROTTLE_MS = 6 * 60 * 60 * 1000L // at most every 6 hours

    /** Returns the number of messages deleted. */
    @Synchronized
    fun cleanup(context: Context, force: Boolean = false): Int {
        if (!AppSettings.autoDeletePromos(context) || !SmsRole.isHeld(context)) return 0
        val now = System.currentTimeMillis()
        if (!force && now - AppSettings.lastCleanup(context) < THROTTLE_MS) return 0

        val cutoff = now - AppSettings.promoRetentionDays(context) * 86_400_000L
        // Routine runs only look at messages that expired since the last run.
        val from = if (force) 0L else AppSettings.cleanedUpTo(context)
        val ids = ArrayList<Long>()
        var deleted = 0
        try {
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
                    val promo = SmsClassifier.classify(address, c.getString(2) ?: "") ==
                        SmsClassifier.CATEGORY_PROMOTION
                    if (promo && SmsRepository.lookupContactName(context, address) == null) {
                        ids.add(c.getLong(0))
                    }
                }
            }
            for (chunk in ids.chunked(200)) {
                deleted += context.contentResolver.delete(
                    Telephony.Sms.CONTENT_URI,
                    "${Telephony.Sms._ID} IN (${chunk.joinToString(",")})",
                    null
                )
            }
        } catch (_: Exception) {
            return deleted // Not recorded as done, so the next run tries again.
        }
        AppSettings.setLastCleanup(context, now)
        AppSettings.setCleanedUpTo(context, cutoff)
        return deleted
    }
}
