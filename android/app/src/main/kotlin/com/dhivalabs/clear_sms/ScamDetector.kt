package com.dhivalabs.clear_sms

/**
 * Spots common SMS scams with rules on the phone. It cannot know for sure, so
 * the app says "possible", and it stays quiet about saved contacts.
 */
object ScamDetector {

    private val ignoreCase = RegexOption.IGNORE_CASE

    private val link = Regex(
        "\\b(?:https?://|www\\.)[^\\s<>\"]+|\\b(?:[a-z0-9-]+\\.)+[a-z]{2,}/[^\\s<>\"]*", ignoreCase
    )
    private val phoneInText = Regex("(?<![\\w.])\\+?\\d[\\d -]{8,13}\\d(?!\\w)")
    private val appFile = Regex("\\.apk([?#].*)?$", ignoreCase)
    private val numericHost = Regex("^\\d{1,3}(\\.\\d{1,3}){3}$")

    private val bankTopic = Regex(
        "\\b(bank|kyc|pan card|aadhaa?r|net ?banking|(debit|credit|atm) card|" +
            "your (a/c|account|upi))\\b",
        ignoreCase
    )
    private val pressure = Regex(
        "\\b(block(ed)?|suspend(ed)?|deactivat\\w*|expir\\w*|updat\\w*|verify|" +
            "fr(ee|o)ze\\w*|immediately|urgent\\w*)\\b",
        ignoreCase
    )
    private val lure = Regex(
        "\\b(you('ve| have)? won|lottery|lucky draw|prize|claim (your|now)|" +
            "loan (is )?(pre-?)?approved|part[- ]time job|work from home|" +
            "earn (rs|₹|inr|up ?to)|(electricity|power|gas) .{0,40}" +
            "(disconnect\\w*|cut)|(parcel|package) .{0,40}(address|customs|held))",
        ignoreCase
    )

    /** Why the message looks like a scam, or null. */
    fun check(sender: String, body: String): String? {
        val links = link.findAll(body).map { it.value.trimEnd('.', ',', ')', '!', '?') }.toList()
        // These are wrong whoever sends them.
        if (links.any(appFile::containsMatchIn)) {
            return "It links to an app file. Install apps only from an app store."
        }
        if (links.any(::hidesDestination)) return "Its link hides where it really goes."

        // Registered senders ("VM-HDFCBK") are checked by the operators.
        val isUnregistered = SmsClassifier.isPhoneNumber(sender) ||
            ('@' in sender && SmsClassifier.businessName(sender) == null)
        if (!isUnregistered) return null
        if (links.isEmpty() && !phoneInText.containsMatchIn(body)) return null
        if (bankTopic.containsMatchIn(body) && pressure.containsMatchIn(body)) {
            return "It is about a bank account but came from an ordinary number."
        }
        if (lure.containsMatchIn(body)) {
            return "It uses wording common in scams and came from an unknown number."
        }
        return null
    }

    private fun hidesDestination(url: String): Boolean {
        val authority = url.substringAfter("://").substringBefore('/').substringBefore('?')
        val host = authority.substringAfterLast('@').substringBefore(':')
        return '@' in authority || numericHost.matches(host) ||
            host.split('.').any { it.startsWith("xn--", ignoreCase = true) }
    }
}
