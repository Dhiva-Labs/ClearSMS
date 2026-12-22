package com.dhivalabs.clear_sms

import android.app.KeyguardManager
import android.app.role.RoleManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.database.ContentObserver
import android.hardware.biometrics.BiometricManager.Authenticators
import android.hardware.biometrics.BiometricPrompt
import android.net.Uri
import android.os.Build
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.provider.ContactsContract
import android.provider.Telephony
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class MainActivity : FlutterActivity() {

    companion object {
        const val EXTRA_THREAD_ID = "thread_id"
        private const val CHANNEL = "clear_sms/core"
        private const val GOOGLE_MESSAGES = "com.google.android.apps.messaging"
        private const val REQ_DEFAULT_SMS = 4201
        private const val REQ_PERMISSIONS = 4202
        private const val REQ_SCREEN_LOCK = 4203

        // Set while the activity is alive so receivers can push live updates.
        @Volatile
        private var instance: MainActivity? = null

        @Volatile
        private var resumed = false

        @Volatile
        private var openThreadId: Long? = null

        /** True when the user is looking at this thread right now. */
        fun isShowingThread(threadId: Long): Boolean = resumed && openThreadId == threadId

        /** Null [threadId] means "some thread": every open screen reloads. */
        fun notifyMessagesChanged(threadId: Long?) {
            val activity = instance ?: return
            activity.runOnUiThread {
                activity.channel?.invokeMethod(
                    "onMessagesChanged", mapOf("threadId" to threadId)
                )
            }
        }
    }

    private var channel: MethodChannel? = null
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var pendingLaunch: Map<String, Any?>? = null
    private var pendingAuth: MethodChannel.Result? = null
    private var contactsObserver: ContentObserver? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        instance = this
        NotificationHelper.ensureChannels(this)
        pendingLaunch = parseLaunch(intent)
        applyWindowSecurity()

        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).apply {
            setMethodCallHandler(::onMethodCall)
        }
        watchContacts()

        scope.launch {
            val deleted = withContext(Dispatchers.IO) {
                OldMessageCleaner.cleanup(applicationContext)
            }
            if (deleted > 0) notifyMessagesChanged(null)
        }
    }

    private fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isDefaultSmsApp" -> result.success(SmsRole.isHeld(this))
            "requestDefaultSmsApp" -> {
                requestDefaultSmsApp()
                result.success(null)
            }
            "requestPermissions" -> {
                requestRuntimePermissions()
                result.success(null)
            }
            "getConversations" -> background(result) {
                SmsRepository.getConversations(applicationContext)
            }
            "getMessages" -> {
                val threadId = call.long("threadId") ?: return badArgs(result)
                val beforeDate = call.long("beforeDate")
                val beforeId = call.long("beforeId")
                val limit = call.long("limit")?.toInt() ?: 60
                background(result) {
                    SmsRepository.getMessages(
                        applicationContext, threadId, beforeDate, beforeId, limit
                    )
                }
            }
            "searchContacts" -> {
                val query = call.argument<String>("query") ?: ""
                background(result) { SmsRepository.searchContacts(applicationContext, query) }
            }
            "sendSms" -> {
                val address = call.argument<String>("address")
                val body = call.argument<String>("body")
                if (address.isNullOrBlank() || body.isNullOrBlank()) return badArgs(result)
                val sim = call.long("sim")?.toInt()
                background(result) {
                    SmsRepository.sendSms(applicationContext, address, body, sim)
                }
            }
            "getSims" -> {
                val threadId = call.long("threadId")
                background(result) { SmsRepository.getSims(applicationContext, threadId) }
            }
            "resendMessage" -> {
                val id = call.long("messageId") ?: return badArgs(result)
                background(result) { SmsRepository.resend(applicationContext, id) }
            }
            "deleteMessage" -> {
                val id = call.long("messageId") ?: return badArgs(result)
                background(result) { SmsRepository.deleteMessage(applicationContext, id) }
            }
            "setOpenThread" -> {
                openThreadId = call.long("threadId")
                result.success(null)
            }
            "markThreadRead" -> {
                val threadId = call.long("threadId") ?: return badArgs(result)
                NotificationHelper.cancelThread(this, threadId)
                background(result) {
                    SmsRepository.markThreadRead(applicationContext, threadId)
                    null
                }
            }
            "deleteThread" -> {
                val threadId = call.long("threadId") ?: return badArgs(result)
                NotificationHelper.cancelThread(this, threadId)
                background(result) { SmsRepository.deleteThread(applicationContext, threadId) }
            }
            "consumeLaunch" -> {
                result.success(pendingLaunch)
                pendingLaunch = null
            }
            "authenticate" -> authenticate(call.argument<String>("title") ?: "", result)
            "getSettings" -> result.success(AppSettings.asMap(this))
            "openNotificationSettings" -> result.success(
                open(
                    Intent(android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                        .putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, packageName)
                )
            )
            "openDefaultAppsSettings" -> {
                startActivity(
                    Intent(android.provider.Settings.ACTION_MANAGE_DEFAULT_APPS_SETTINGS)
                )
                result.success(null)
            }
            "contactPhoto" -> {
                val address = call.argument<String>("address") ?: return badArgs(result)
                background(result) { SmsRepository.contactPhoto(applicationContext, address) }
            }
            "mediaBytes" -> {
                val id = call.long("id") ?: return badArgs(result)
                background(result) { SavedMms.mediaBytes(applicationContext, id) }
            }
            "openMedia" -> {
                val id = call.long("id") ?: return badArgs(result)
                val view = Intent(Intent.ACTION_VIEW)
                    .setDataAndType(SavedMms.mediaUri(id), call.argument<String>("type"))
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                result.success(open(view))
            }
            "openContact" -> {
                val address = call.argument<String>("address") ?: return badArgs(result)
                background(result) { open(contactIntent(address)) }
            }
            "openLink" -> {
                val uri = Uri.parse(call.argument<String>("uri") ?: return badArgs(result))
                val action = when (uri.scheme?.lowercase()) {
                    "http", "https" -> Intent.ACTION_VIEW
                    "mailto" -> Intent.ACTION_SENDTO
                    // Only fills in the number; the user presses call.
                    "tel" -> Intent.ACTION_DIAL
                    else -> return badArgs(result)
                }
                result.success(open(Intent(action, uri)))
            }
            "shareText" -> {
                val text = call.argument<String>("text") ?: return badArgs(result)
                val send = Intent(Intent.ACTION_SEND)
                    .setType("text/plain").putExtra(Intent.EXTRA_TEXT, text)
                result.success(open(Intent.createChooser(send, null)))
            }
            "openGoogleMessages" ->
                result.success(openGoogleMessages(call.argument<String>("address")))
            "updateSettings" -> {
                @Suppress("UNCHECKED_CAST")
                val values = call.arguments as? Map<String, Any?> ?: emptyMap()
                AppSettings.update(this, values)
                applyWindowSecurity()
                val cleaningRulesChanged = "autoDeletePromos" in values ||
                    "promoRetentionDays" in values || "otpRetentionHours" in values
                background(result) {
                    if (cleaningRulesChanged) OldMessageCleaner.cleanup(applicationContext, force = true)
                    else 0
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun MethodCall.long(name: String): Long? = argument<Number>(name)?.toLong()

    private fun badArgs(result: MethodChannel.Result) =
        result.error("BAD_ARGS", "Missing or invalid argument", null)

    /** Runs [work] on an IO thread and answers Flutter on the main thread. */
    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        scope.launch {
            val outcome = withContext(Dispatchers.IO) { runCatching(work) }
            outcome.fold(
                onSuccess = { result.success(it) },
                onFailure = {
                    if (it is NotDefaultSmsAppException) {
                        result.error("NOT_DEFAULT", it.message, null)
                    } else {
                        result.error("FAILED", it.javaClass.simpleName, null)
                    }
                }
            )
        }
    }

    /** What the app was opened for: a notification's thread or an sms: link. */
    private fun parseLaunch(intent: Intent?): Map<String, Any?>? {
        if (intent == null) return null
        // Reopening from Recents replays the old intent.
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return null
        val threadId = intent.getLongExtra(EXTRA_THREAD_ID, -1)
        if (threadId > 0) return mapOf("threadId" to threadId)
        val data = intent.data
        if (data?.scheme?.lowercase() in setOf("sms", "smsto", "mms", "mmsto")) {
            val link = data?.encodedSchemeSpecificPart
            return mapOf(
                "address" to (SmsLink.recipient(link) ?: ""),
                "body" to (
                    intent.getStringExtra("sms_body")
                        ?: intent.getStringExtra(Intent.EXTRA_TEXT)
                        ?: SmsLink.body(link) ?: ""
                    ),
            )
        }
        return null
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        parseLaunch(intent)?.let { channel?.invokeMethod("onLaunch", it) }
    }

    override fun onResume() {
        super.onResume()
        resumed = true
    }

    override fun onPause() {
        resumed = false
        super.onPause()
    }

    override fun onDestroy() {
        if (instance === this) {
            instance = null
            openThreadId = null
        }
        contactsObserver?.let(contentResolver::unregisterContentObserver)
        scope.cancel()
        super.onDestroy()
    }

    /** Refreshes names in the list after a contact is added or renamed. */
    private fun watchContacts() {
        if (contactsObserver != null || !hasPermission(android.Manifest.permission.READ_CONTACTS)) {
            return
        }
        val handler = Handler(Looper.getMainLooper())
        val changed = Runnable {
            SmsRepository.clearContactCache()
            notifyMessagesChanged(null)
        }
        val observer = object : ContentObserver(handler) {
            override fun onChange(selfChange: Boolean) {
                // Contact sync fires in bursts.
                handler.removeCallbacks(changed)
                handler.postDelayed(changed, 1500)
            }
        }
        contentResolver.registerContentObserver(
            ContactsContract.Contacts.CONTENT_URI, true, observer
        )
        contactsObserver = observer
    }

    /**
     * Opens Google Messages, on the chat with [address] if given. RCS works only
     * there, and Google Messages itself asks to become the default app for it.
     */
    private fun openGoogleMessages(address: String?): Boolean {
        val intent = if (address.isNullOrBlank()) {
            packageManager.getLaunchIntentForPackage(GOOGLE_MESSAGES) ?: return false
        } else {
            Intent(Intent.ACTION_SENDTO, Uri.fromParts("smsto", address, null))
                .setPackage(GOOGLE_MESSAGES)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return open(intent)
    }

    /** False if no app can handle [intent]. */
    private fun open(intent: Intent): Boolean = try {
        startActivity(intent)
        true
    } catch (_: ActivityNotFoundException) {
        false
    } catch (_: SecurityException) {
        false
    }

    /** Shows the saved contact, or offers to save the number. */
    private fun contactIntent(address: String): Intent {
        val saved = SmsRepository.contactUri(applicationContext, address)
        if (saved != null) return Intent(Intent.ACTION_VIEW, saved)
        return Intent(Intent.ACTION_INSERT_OR_EDIT)
            .setType(ContactsContract.Contacts.CONTENT_ITEM_TYPE)
            .putExtra(ContactsContract.Intents.Insert.PHONE, address)
    }

    /** Screenshots, screen sharing and the preview in recent apps. */
    private fun applyWindowSecurity() {
        val block = AppSettings.blockScreenshots(this)
        val lock = AppSettings.appLock(this)
        val canHideRecents = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU
        if (canHideRecents) setRecentsScreenshotEnabled(!block && !lock)
        // Older versions can hide the preview only together with screenshots.
        if (block || (lock && !canHideRecents)) {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
    }

    /** Fingerprint, face or the phone's PIN, pattern or password. */
    private fun authenticate(title: String, result: MethodChannel.Result) {
        val keyguard = getSystemService(KeyguardManager::class.java)
        if (!keyguard.isDeviceSecure) return result.success("no_screen_lock")
        finishAuth("cancelled")
        pendingAuth = result
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            @Suppress("DEPRECATION")
            val confirm = keyguard.createConfirmDeviceCredentialIntent(title, null)
                ?: return finishAuth("no_screen_lock")
            startActivityForResult(confirm, REQ_SCREEN_LOCK)
            return
        }
        BiometricPrompt.Builder(this)
            .setTitle(title)
            .setAllowedAuthenticators(
                Authenticators.BIOMETRIC_WEAK or Authenticators.DEVICE_CREDENTIAL
            )
            .build()
            .authenticate(
                CancellationSignal(), mainExecutor,
                object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(
                        auth: BiometricPrompt.AuthenticationResult
                    ) = finishAuth("ok")

                    override fun onAuthenticationError(code: Int, message: CharSequence) =
                        finishAuth("cancelled")
                }
            )
    }

    private fun finishAuth(outcome: String) {
        pendingAuth?.success(outcome)
        pendingAuth = null
    }

    private fun requestDefaultSmsApp() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val roles = getSystemService(RoleManager::class.java)
            if (roles.isRoleAvailable(RoleManager.ROLE_SMS) &&
                !roles.isRoleHeld(RoleManager.ROLE_SMS)
            ) {
                startActivityForResult(
                    roles.createRequestRoleIntent(RoleManager.ROLE_SMS), REQ_DEFAULT_SMS
                )
            }
        } else {
            val intent = Intent(Telephony.Sms.Intents.ACTION_CHANGE_DEFAULT)
                .putExtra(Telephony.Sms.Intents.EXTRA_PACKAGE_NAME, packageName)
            startActivityForResult(intent, REQ_DEFAULT_SMS)
        }
    }

    private fun hasPermission(name: String) =
        checkSelfPermission(name) == PackageManager.PERMISSION_GRANTED

    /**
     * Google Play requires the default-app prompt to come before any SMS
     * permission prompt, so this does nothing until the role is held.
     */
    private fun requestRuntimePermissions() {
        if (!SmsRole.isHeld(this)) return
        val wanted = mutableListOf(
            android.Manifest.permission.READ_SMS,
            android.Manifest.permission.SEND_SMS,
            android.Manifest.permission.RECEIVE_SMS,
            android.Manifest.permission.READ_CONTACTS,
            android.Manifest.permission.READ_PHONE_STATE,
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            wanted.add(android.Manifest.permission.POST_NOTIFICATIONS)
        }
        val missing = wanted.filterNot(::hasPermission)
        if (missing.isNotEmpty()) requestPermissions(missing.toTypedArray(), REQ_PERMISSIONS)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_SCREEN_LOCK) {
            finishAuth(if (resultCode == RESULT_OK) "ok" else "cancelled")
        }
        if (requestCode == REQ_DEFAULT_SMS) {
            val granted = SmsRole.isHeld(this)
            if (granted) requestRuntimePermissions()
            channel?.invokeMethod("onDefaultSmsAppChanged", mapOf("granted" to granted))
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_PERMISSIONS) {
            watchContacts()
            channel?.invokeMethod("onPermissionsChanged", null)
        }
    }
}
