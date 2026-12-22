package com.dhivalabs.clear_sms

/**
 * On-device rule-based classifier in the spirit of Microsoft SMS Organizer.
 * Categories: personal, otp, transaction, promotion.
 * Everything runs locally; nothing ever leaves the phone.
 */
object SmsClassifier {

    const val CATEGORY_PERSONAL = "personal"
    const val CATEGORY_OTP = "otp"
    const val CATEGORY_TRANSACTION = "transaction"
    const val CATEGORY_PROMOTION = "promotion"

    private val ignoreCase = RegexOption.IGNORE_CASE

    // Wording that only appears around verification codes.
    private val strongOtpKeyword = Regex(
        "\\b(otp|one[- ]?time (password|passcode|pin|code)|passcode|2fa|verify|" +
            "(verification|security|log[- ]?in|sign[- ]?in|access|auth|authentication|" +
            "confirmation|activation) (code|pin))\\b",
        ignoreCase
    )

    // "code" and "pin" alone also appear in coupons and postal addresses, so
    // they only count right next to the digits.
    private val weakOtpKeyword = Regex("\\b(code|pin)\\b", ignoreCase)

    // 4-8 digits, or 3+3 ("123 456"), not part of an amount, date, masked
    // account ("XX1234") or longer number.
    private val codeCandidate = Regex(
        "(?<![\\w.,/*+-])(?:[A-Za-z]{1,3}-)?" +
            "(\\d{3}[- ]\\d{3}(?![- ]?\\d)|\\d{4,8})(?!\\w|[.,/:-]\\d)"
    )

    // Text that, directly before a number, means the number is not a code.
    private val notACodePrefix = Regex(
        "(₹|\\brs\\.?|\\binr|\\busd|\\beur|[$€£]|" +
            "\\b(a/c|acct?|account|card|ending|ending (in|with)|ref|reference|txn|order|" +
            "invoice|bill|id|call|dial|sms to|helpline)\\.?( ?(no|number|id))?\\.?|" +
            "\\b(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\\.?,?)" +
            "\\s*[:#-]?\\s*$",
        ignoreCase
    )
    private val postalPrefix = Regex("\\bpin ?code\\s*[:-]?\\s*$", ignoreCase)

    private const val STRONG_REACH = 120
    private const val WEAK_REACH = 25

    private val transactionKeywords = Regex(
        "\\b(debited|credited|withdrawn|deposited|a/c|acct|account|txn|transaction|" +
            "balance|bal|upi|neft|imps|rtgs|autopay|e-?mandate|emi|payment|paid|" +
            "purchase of|spent|received|transferred|refund(ed)?|invoice|bill|" +
            "statement|card ending|min(imum)? due|credit card|debit card)\\b",
        ignoreCase
    )

    // Money actually moved on an account. Banks often append marketing or
    // "click here" lines to these, which must not turn them into promotions.
    private val moneyMoved = Regex(
        "\\b(debited|credited|withdrawn|deposited|transferred|spent|refunded)\\b", ignoreCase
    )
    private val accountReference = Regex(
        "(\\b(a/c|acct?|account|card|upi|neft|imps|rtgs|wallet)\\b|[x*]{2,}\\d{3,})", ignoreCase
    )
    private val currencyPattern = Regex(
        "(₹|\\brs\\.?\\s?\\d|\\binr\\b|\\$\\d|\\busd\\b|\\beur\\b)", ignoreCase
    )

    private val promoKeywords = Regex(
        "\\b(sale|% off|percent off|discount|offers?|deals?|cashback|coupon|promo|" +
            "flat \\d+|buy 1|buy one|free delivery|limited time|hurry|shop now|" +
            "order now|subscribe|unsubscribe|t&c|tnc apply|exclusive|mega|" +
            "bumper|lucky draw|win|congratulations you|click here|link below|" +
            "download now|install now|recharge now|best price|lowest price)\\b",
        ignoreCase
    )

    // Alphanumeric sender IDs (e.g. "VM-HDFCBK", "AX-AMAZON") are businesses,
    // never people. A sender that parses as a phone number is likely a person.
    private val senderPunctuation = Regex("[\\s()-]")
    private val phoneNumberSender = Regex("^\\+?\\d{7,15}$")

    // Indian operators tag registered senders with the message type:
    // P(romotional), S(ervice), T(ransactional), G(overnment).
    private val taggedSender = Regex("^[A-Z]{2}-[A-Z0-9]{3,9}-([PSTG])$", ignoreCase)

    /** True for ordinary phone numbers: senders that can be replied to. */
    fun isPhoneNumber(sender: String): Boolean =
        phoneNumberSender.matches(senderPunctuation.replace(sender, ""))

    fun classify(sender: String, body: String): String {
        if (extractOtp(body) != null) return CATEGORY_OTP

        val hasCurrency = currencyPattern.containsMatchIn(body)
        if (hasCurrency && moneyMoved.containsMatchIn(body) &&
            accountReference.containsMatchIn(body)
        ) {
            return CATEGORY_TRANSACTION
        }

        when (taggedSender.find(sender.trim())?.groupValues?.get(1)?.uppercase()) {
            "P" -> return CATEGORY_PROMOTION
            "S", "T", "G" -> return CATEGORY_TRANSACTION
        }

        val isBusiness = !isPhoneNumber(sender)
        val looksPromo = promoKeywords.containsMatchIn(body)
        return when {
            looksPromo && isBusiness -> CATEGORY_PROMOTION
            // Business sender with no promo signal: service or government alert.
            isBusiness -> CATEGORY_TRANSACTION
            hasCurrency && transactionKeywords.containsMatchIn(body) -> CATEGORY_TRANSACTION
            else -> CATEGORY_PERSONAL
        }
    }

    /** Returns the verification code if the message carries one, else null. */
    fun extractOtp(body: String): String? {
        val strong = strongOtpKeyword.findAll(body).map { it.range }.toList()
        val weak = if (strong.isEmpty()) {
            if (promoKeywords.containsMatchIn(body)) return null
            weakOtpKeyword.findAll(body).map { it.range }.toList()
        } else {
            emptyList()
        }
        val keywords = strong.ifEmpty { weak }
        if (keywords.isEmpty()) return null
        val reach = if (strong.isNotEmpty()) STRONG_REACH else WEAK_REACH

        // The code is the acceptable number closest to the keyword.
        var best: String? = null
        var bestDistance = reach + 1
        for (match in codeCandidate.findAll(body)) {
            val digits = match.groupValues[1].filter(Char::isDigit)
            val before = body.substring(maxOf(0, match.range.first - 30), match.range.first)
            if (notACodePrefix.containsMatchIn(before)) continue
            if (digits.length == 6 && postalPrefix.containsMatchIn(before)) continue
            val distance = keywords.minOf { k ->
                if (k.last < match.range.first) match.range.first - k.last
                else maxOf(0, k.first - match.range.last)
            }
            if (distance < bestDistance) {
                bestDistance = distance
                best = digits
            }
        }
        return best
    }
}
