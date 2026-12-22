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
            SmsClassifier.CATEGORY_ORDER,
            category("JD-IRCTCI-S", "Your booking offer status: confirmed")
        )
    }

    @Test
    fun transactionsAreMoneyOnAccounts() {
        listOf(
            "AD-HDFCBK-S" to "Sent Rs.250.00 From HDFC Bank A/C *1234 To SWIGGY On 12/12/26 Ref 634512345678",
            "JD-SBIUPI-S" to "Dear UPI user A/C X1234 debited by 500.0 on date 12Dec26 trf to RAVI Refno 634512345678",
            "VM-ICICIT" to "ICICI Bank Acct XX123 credited with Rs 9,000.00 on 12-Dec-26",
            "AX-PAYTMB" to "Rs 200 spent from your wallet at Big Basket for order 8812",
            "JM-SBICRD-S" to "Your statement for card ending 4321: total due Rs 8,450, due on 05 Jan",
            "VK-LOCALC" to "INR500 debited from A/c no. 99881 towards EMI",
            "AD-AXISBK-S" to "Your KYC is due for renewal. Visit your branch",
        ).forEach { (sender, body) ->
            assertEquals(body, SmsClassifier.CATEGORY_TRANSACTION, category(sender, body))
        }
    }

    @Test
    fun ordersAndServiceNoticesAreNotTransactions() {
        listOf(
            "AD-BIGBKT-S" to "Help us to serve you better by sharing your feedback on order ID 1234567890",
            "BIGBKT" to "Help us serve better. Click here to share feedback on Order ID: BNN-123456",
            "VM-SWIGGY" to "Your Swiggy order #17788 of Rs 349 is on the way",
            "VM-SWIGGY-S" to "Refund of Rs 349 for order 17788 will be credited to your account. Refund ref no 5512",
            "JD-IRCTCI" to "PNR 4512345678 booked. Fare Rs 1,240",
            "AX-FLPKRT" to "Your package is out for delivery. Click here to track",
            "TX-AIRTEL-S" to "Your plan expires tomorrow",
        ).forEach { (sender, body) ->
            assertEquals(body, SmsClassifier.CATEGORY_ORDER, category(sender, body))
        }
    }

    @Test
    fun peopleTalkingAboutMoneyStayPersonal() {
        assertEquals(
            SmsClassifier.CATEGORY_PERSONAL,
            category("+919876543210", "I paid Rs 200 for the bill, transferred to your account")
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
            SmsClassifier.CATEGORY_ORDER, category("BT-DELHVY", "Your parcel arrives today")
        )
    }

    @Test
    fun rcsBusinessMessages() {
        assertEquals("Big Shop", SmsClassifier.businessName("big_shop_x1y2z3a4_agent@rbm.goog"))
        assertEquals("Shop", SmsClassifier.businessName("shop_agent@rbm.goog"))
        assertNull(SmsClassifier.businessName("+919876543210"))
        assertNull(SmsClassifier.businessName("me@example.com"))
        assertEquals(
            SmsClassifier.CATEGORY_PROMOTION, SmsClassifier.classifyCard("Shop", "New colours are in")
        )
        assertEquals(
            SmsClassifier.CATEGORY_PROMOTION,
            SmsClassifier.classifyCard("Axis Bank", "A new credit card for you. Apply today")
        )
        assertEquals(
            SmsClassifier.CATEGORY_TRANSACTION,
            SmsClassifier.classifyCard("Axis Bank", "Rs 500 debited from A/c XX1234")
        )
        assertEquals(
            SmsClassifier.CATEGORY_ORDER,
            SmsClassifier.classifyCard("Shop", "Order #1234 has been shipped")
        )
    }
}
