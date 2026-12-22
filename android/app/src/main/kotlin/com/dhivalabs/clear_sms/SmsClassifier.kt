package com.dhivalabs.clear_sms

/**
 * On-device rule-based classifier in the spirit of Microsoft SMS Organizer.
 * Categories: personal, otp, transaction, order, promotion.
 * Everything runs locally; nothing ever leaves the phone.
 */
object SmsClassifier {

    const val CATEGORY_PERSONAL = "personal"
    const val CATEGORY_OTP = "otp"
    const val CATEGORY_TRANSACTION = "transaction"
    const val CATEGORY_ORDER = "order"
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

    private val moneyMoved = Regex(
        "\\b(debited|credited|withdrawn|deposited|transferred|spent|refunded)\\b", ignoreCase
    )
    // Weaker banking words: they count only with an account number.
    private val accountActivity = Regex(
        "\\b(balance|bal|emi|autopay|e-?mandate|payment|paid|sent|received|purchase|" +
            "statement|due|txn|transaction)\\b",
        ignoreCase
    )
    private val accountReference = Regex(
        "\\b(a/c|acct?|account|card|upi|neft|imps|rtgs|wallet)\\b", ignoreCase
    )
    // "A/c XX1234", "card ending 1234", "a/c no. 1234" or a masked "*1234".
    private val accountNumber = Regex(
        "(?<![a-z0-9])[x*]+\\d{3,}|" +
            "\\b(a/c|acct?|account|card)\\s*(no\\.?|number|ending)?\\s*(with|in)?\\s*" +
            "[:.-]?\\s*[x*.]*\\d{3,}",
        ignoreCase
    )
    // Some bank alerts leave the currency out: "debited by 500.0".
    private val moneyAmount = Regex(
        "(₹|\\brs\\.?\\s?\\d|\\binr(\\b|\\d)|\\$\\d|\\busd\\b|\\beur\\b|" +
            "\\b(debited|credited) (by|with|for) \\d)",
        ignoreCase
    )

    // Order wording of any kind.
    private val orderWords = Regex(
        "\\b(orders?|booking|booked|shipment|shipped|parcel|package|courier|" +
            "delivery|delivered|dispatched|pnr|ticket)\\b",
        ignoreCase
    )
    // Wording about one particular order, which advertising does not carry.
    private val orderReference = Regex(
        "\\b(order|booking|shipment|tracking|awb|refund|ticket)\\s*" +
            "((id|no\\.?|number|ref(erence)?)\\s*(is\\b)?\\s*[:#-]*|#)\\s*[a-z-]*\\d|" +
            "\\bpnr\\b|\\bout for delivery\\b|" +
            "\\b(has been|was|is) (shipped|dispatched|delivered)\\b",
        ignoreCase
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

    // Sender names of banks, card issuers and wallets ("VM-HDFCBK").
    private val bankSender = Regex(
        "BANK|BNK|HDFC|ICICI|SBI|AXIS|KOTAK|IDFC|IDBI|INDUS|PAYTM|PHONPE|GPAY|" +
            "MOBIKW|AMZPAY|AMEX|ONECRD|^(BOB|BOI|PNB|CRED|YESB|CANB|UNIONB)|BK$"
    )
    private val senderPrefix = Regex("^[A-Z]{2}-")
    private val senderTag = Regex("-[PSTG]$")

    // Indian operators tag registered senders with the message type:
    // P(romotional), S(ervice), T(ransactional), G(overnment).
    private val taggedSender = Regex("^[A-Z]{2}-[A-Z0-9]{3,9}-([PSTG])$", ignoreCase)

    /** True for ordinary phone numbers: senders that can be replied to. */
    fun isPhoneNumber(sender: String): Boolean =
        phoneNumberSender.matches(senderPunctuation.replace(sender, ""))

    private fun isBank(sender: String): Boolean {
        val name = sender.trim().uppercase()
            .replace(senderPrefix, "").replace(senderTag, "")
        return bankSender.containsMatchIn(name)
    }

    fun classify(sender: String, body: String): String {
        if (extractOtp(body) != null) return CATEGORY_OTP

        val isBusiness = !isPhoneNumber(sender)
        val isBank = isBusiness && isBank(sender)
        if (movesMoney(body, isBusiness, isBank)) return CATEGORY_TRANSACTION
        if (!isBusiness) return CATEGORY_PERSONAL

        val tag = taggedSender.find(sender.trim())?.groupValues?.get(1)?.uppercase()
        val isPromo = when (tag) {
            "P" -> true
            "S", "T", "G" -> false
            else -> promoKeywords.containsMatchIn(body) &&
                !orderReference.containsMatchIn(body)
        }
        return when {
            isPromo -> CATEGORY_PROMOTION
            // Other notices from a bank stay with its transactions.
            isBank -> CATEGORY_TRANSACTION
            // Orders, bookings, deliveries and any other service notice.
            else -> CATEGORY_ORDER
        }
    }

    /**
     * RCS cards with pictures and buttons are nearly always advertising, even
     * without the usual words, unless they are about an order.
     */
    fun classifyCard(sender: String, body: String): String {
        val category = classify(sender, body)
        val isAd = when (category) {
            CATEGORY_ORDER -> !orderReference.containsMatchIn(body)
            // A card from a bank is no transaction unless money moved.
            CATEGORY_TRANSACTION -> !movesMoney(body, isBusiness = true, isBank = true)
            else -> false
        }
        return if (isAd) CATEGORY_PROMOTION else category
    }

    /**
     * Name for an RCS business address: "big_shop_x1y2z3a4_agent@rbm.goog" is
     * "Big Shop". Null for any other address.
     */
    fun businessName(address: String): String? {
        val words = address.substringBefore('@').split('_')
        if ('@' !in address || words.size < 2 || words.last() != "agent") return null
        val name = words.dropLast(1)
        val withoutId =
            if (name.size > 1 && name.last().length == 8) name.dropLast(1) else name
        return withoutId.filter(String::isNotEmpty)
            .joinToString(" ") { it.replaceFirstChar(Char::uppercase) }
            .ifEmpty { null }
    }

    /** True if the message reports an amount on a bank account, card or wallet. */
    private fun movesMoney(body: String, isBusiness: Boolean, isBank: Boolean): Boolean {
        if (!moneyAmount.containsMatchIn(body)) return false
        val moved = moneyMoved.containsMatchIn(body)
        if (accountNumber.containsMatchIn(body)) {
            return moved || (isBusiness && accountActivity.containsMatchIn(body))
        }
        if (!moved || !isBusiness) return false
        // "Refund for order 123 will be credited to your account" is about the
        // order; the bank sends its own alert when the money arrives.
        return isBank ||
            (accountReference.containsMatchIn(body) && !orderWords.containsMatchIn(body))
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
