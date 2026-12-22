package com.dhivalabs.clear_sms

import android.content.Context
import android.content.SharedPreferences

/**
 * Shared app settings. Lives in Android SharedPreferences (not Flutter-side)
 * so the SMS receiver and cleanup can read them with no Flutter engine running.
 */
object AppSettings {
    private const val PREFS = "clear_sms_settings"

    const val KEY_AUTO_DELETE_PROMOS = "auto_delete_promos"
    const val KEY_PROMO_RETENTION_DAYS = "promo_retention_days"
    const val KEY_FOCUS_CATEGORIES = "focus_categories"
    const val KEY_SHOW_SAVED_MMS = "show_saved_mms"
    const val KEY_APP_LOCK = "app_lock"
    const val KEY_APP_LOCK_MINUTES = "app_lock_minutes"
    const val KEY_BLOCK_SCREENSHOTS = "block_screenshots"
    const val KEY_SCAM_WARNINGS = "scam_warnings"
    const val KEY_OTP_RETENTION_HOURS = "otp_retention_hours"
    private const val KEY_CODES_CLEANED_UP_TO = "codes_cleaned_up_to"
    const val KEY_DEFAULT_SIM = "default_sim"
    private const val KEY_FOCUS_KNOWS_ORDERS = "focus_knows_orders"
    private const val KEY_LAST_CLEANUP = "last_promo_cleanup"
    private const val KEY_CLEANED_UP_TO = "promo_cleaned_up_to"

    val DEFAULT_FOCUS = setOf(
        SmsClassifier.CATEGORY_PERSONAL,
        SmsClassifier.CATEGORY_TRANSACTION,
        SmsClassifier.CATEGORY_ORDER,
        SmsClassifier.CATEGORY_OTP,
    )

    fun prefs(context: Context): SharedPreferences =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    // Opt-in: deleting messages must always be the user's own choice.
    fun autoDeletePromos(context: Context): Boolean =
        prefs(context).getBoolean(KEY_AUTO_DELETE_PROMOS, false)

    fun promoRetentionDays(context: Context): Int =
        prefs(context).getInt(KEY_PROMO_RETENTION_DAYS, 14)

    fun focusCategories(context: Context): Set<String> {
        val prefs = prefs(context)
        val saved = prefs.getStringSet(KEY_FOCUS_CATEGORIES, null) ?: return DEFAULT_FOCUS
        // Orders used to be part of transactions: a choice saved back then
        // keeps showing them until the user changes it.
        val addOrders = SmsClassifier.CATEGORY_TRANSACTION in saved &&
            !prefs.getBoolean(KEY_FOCUS_KNOWS_ORDERS, false)
        return if (addOrders) saved + SmsClassifier.CATEGORY_ORDER else saved.toSet()
    }

    /** Opt-in: lists picture messages and RCS chats saved by other apps. */
    fun showSavedMms(context: Context): Boolean =
        prefs(context).getBoolean(KEY_SHOW_SAVED_MMS, false)

    /** SIM for new chats: a subscription id or one of the values below. */
    const val SIM_PHONE_DEFAULT = -1
    const val SIM_ASK = -2

    fun defaultSim(context: Context): Int =
        prefs(context).getInt(KEY_DEFAULT_SIM, SIM_PHONE_DEFAULT)

    // Security options, all off until the user turns them on.
    fun appLock(context: Context): Boolean = prefs(context).getBoolean(KEY_APP_LOCK, false)

    /** How long the app may be left before it locks; 0 locks right away. */
    fun appLockMinutes(context: Context): Int = prefs(context).getInt(KEY_APP_LOCK_MINUTES, 0)

    fun blockScreenshots(context: Context): Boolean =
        prefs(context).getBoolean(KEY_BLOCK_SCREENSHOTS, false)

    fun scamWarnings(context: Context): Boolean =
        prefs(context).getBoolean(KEY_SCAM_WARNINGS, false)

    /** Verification codes older than this are deleted; 0 keeps them. */
    fun otpRetentionHours(context: Context): Int =
        prefs(context).getInt(KEY_OTP_RETENTION_HOURS, 0)

    fun codesCleanedUpTo(context: Context): Long =
        prefs(context).getLong(KEY_CODES_CLEANED_UP_TO, 0L)

    fun setCodesCleanedUpTo(context: Context, time: Long) =
        prefs(context).edit().putLong(KEY_CODES_CLEANED_UP_TO, time).apply()

    fun lastCleanup(context: Context): Long =
        prefs(context).getLong(KEY_LAST_CLEANUP, 0L)

    fun setLastCleanup(context: Context, time: Long) =
        prefs(context).edit().putLong(KEY_LAST_CLEANUP, time).apply()

    /** Messages older than this were already checked by [OldMessageCleaner]. */
    fun cleanedUpTo(context: Context): Long =
        prefs(context).getLong(KEY_CLEANED_UP_TO, 0L)

    fun setCleanedUpTo(context: Context, time: Long) =
        prefs(context).edit().putLong(KEY_CLEANED_UP_TO, time).apply()

    private fun appVersion(context: Context): String = try {
        context.packageManager.getPackageInfo(context.packageName, 0).versionName ?: ""
    } catch (_: Exception) {
        ""
    }

    fun asMap(context: Context): Map<String, Any> = mapOf(
        "autoDeletePromos" to autoDeletePromos(context),
        "promoRetentionDays" to promoRetentionDays(context),
        "focusCategories" to focusCategories(context).toList(),
        "showSavedMms" to showSavedMms(context),
        "appLock" to appLock(context),
        "appLockMinutes" to appLockMinutes(context),
        "blockScreenshots" to blockScreenshots(context),
        "scamWarnings" to scamWarnings(context),
        "otpRetentionHours" to otpRetentionHours(context),
        "defaultSim" to defaultSim(context),
        "appVersion" to appVersion(context),
    )

    fun update(context: Context, values: Map<String, Any?>) {
        val editor = prefs(context).edit()
        (values["autoDeletePromos"] as? Boolean)?.let {
            editor.putBoolean(KEY_AUTO_DELETE_PROMOS, it)
        }
        (values["promoRetentionDays"] as? Number)?.let {
            editor.putInt(KEY_PROMO_RETENTION_DAYS, it.toInt())
        }
        (values["showSavedMms"] as? Boolean)?.let {
            editor.putBoolean(KEY_SHOW_SAVED_MMS, it)
        }
        for ((name, key) in listOf(
            "appLock" to KEY_APP_LOCK,
            "blockScreenshots" to KEY_BLOCK_SCREENSHOTS,
            "scamWarnings" to KEY_SCAM_WARNINGS,
        )) {
            (values[name] as? Boolean)?.let { editor.putBoolean(key, it) }
        }
        (values["appLockMinutes"] as? Number)?.let {
            editor.putInt(KEY_APP_LOCK_MINUTES, it.toInt())
        }
        (values["otpRetentionHours"] as? Number)?.let {
            editor.putInt(KEY_OTP_RETENTION_HOURS, it.toInt())
        }
        (values["defaultSim"] as? Number)?.let {
            editor.putInt(KEY_DEFAULT_SIM, it.toInt())
        }
        @Suppress("UNCHECKED_CAST")
        (values["focusCategories"] as? List<String>)?.let {
            editor.putStringSet(KEY_FOCUS_CATEGORIES, it.toSet())
            editor.putBoolean(KEY_FOCUS_KNOWS_ORDERS, true)
        }
        editor.apply()
    }
}
