package com.dhivalabs.clear_sms

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class SmsClassifierTest {

    private fun otp(body: String) = SmsClassifier.extractOtp(body)
    private fun category(sender: String, body: String) = SmsClassifier.classify(sender, body)

    @Test
    fun findsCodes() {
        assertEquals("482913", otp("482913 is your OTP for login. Do not share it."))
        assertEquals("4821", otp("Your delivery OTP is 4821"))
        assertEquals("123456", otp("Your WhatsApp code: 123-456"))
        assertEquals("482910", otp("G-482910 is your Google verification code."))
        assertEquals("9021", otp("Use PIN 9021 to continue"))
    }

    @Test
    fun picksTheCodeNotTheAmount() {
        assertEquals(
            "839201",
            otp("OTP for txn of INR 2500 at SWIGGY on card ending 1234 is 839201. Valid 10 mins")
        )
        assertEquals(
            "557120",
            otp("Dear Customer, Rs 15000 will be debited from A/c 99887766. OTP: 557120")
        )
    }

    @Test
    fun ignoresNumbersThatAreNotCodes() {
        assertNull(otp("Rs 5000 debited from A/c XX1234 on 12 Dec 2026. Never share your OTP."))
        assertNull(otp("Use code SAVE50 and get flat 5000 off on orders"))
        assertNull(otp("Ship to: 12 Anna Salai, Chennai, Pin code 600002"))
        assertNull(otp("See you at 1830 near the station"))
        assertNull(otp("Balance is Rs.12,345.67. Bank never asks for OTP"))
    }

    @Test
    fun bankAlertsAreNeverPromotions() {
        // These would otherwise be auto-deleted with old promotions.
        assertEquals(
            SmsClassifier.CATEGORY_TRANSACTION,
            category("VM-HDFCBK", "Rs.500 debited from A/c XX1234. Not you? Click here to report")
        )
        assertEquals(
            SmsClassifier.CATEGORY_TRANSACTION,
            category("AX-ICICIB", "INR 2,000 spent on card XX9876. Exclusive offers await!")
        )
    }

    @Test
    fun usesOperatorTagOnSender() {
        assertEquals(
            SmsClassifier.CATEGORY_PROMOTION, category("VM-SHOPIT-P", "New arrivals are here")
        )
        assertEquals(
            SmsClassifier.CATEGORY_TRANSACTION,
            category("JD-IRCTCI-S", "Your booking offer status: confirmed")
        )
    }

    @Test
    fun sortsTheRest() {
        assertEquals(
            SmsClassifier.CATEGORY_PROMOTION, category("AX-AMAZON", "Mega sale! 50% off. Shop now")
        )
        assertEquals(
            SmsClassifier.CATEGORY_PERSONAL, category("+91 98765 43210", "Win the match today?")
        )
        assertEquals(
            SmsClassifier.CATEGORY_TRANSACTION, category("BT-DELHVY", "Your parcel arrives today")
        )
    }
}
