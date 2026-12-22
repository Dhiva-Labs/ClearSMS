package com.dhivalabs.clear_sms

import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

class ScamDetectorTest {

    private val number = "+919876543210"

    @Test
    fun warnsAboutCommonScams() {
        listOf(
            number to "Dear customer, your SBI account will be blocked today. Update KYC http://sbi-kyc.xyz/a",
            number to "Your electricity will be disconnected tonight. Call 9876501234",
            number to "Congratulations! You have won Rs 25 lakh. Claim: bit.ly/x1",
            number to "Part-time job, earn up to 5000 daily. www.jobs.example",
            "someone@icloud.com" to "Parcel held at customs, pay at https://post.example/pay",
            "VM-HDFCBK" to "Install our new app http://a.example/bank.apk",
            "AX-SHOPIT" to "Offer: http://192.168.4.7/win",
            "AX-SHOPIT" to "Login https://hdfcbank.com@evil.example/x",
        ).forEach { (sender, body) -> assertNotNull(body, ScamDetector.check(sender, body)) }
    }

    @Test
    fun staysQuietAboutOrdinaryMessages() {
        listOf(
            "VM-HDFCBK-S" to "Your account KYC is due. Update at https://hdfcbank.com/kyc",
            "AD-BIGBKT-S" to "Share feedback on order 12345: https://bigbasket.com/f/1",
            number to "Can you verify the bank account number? I will transfer today",
            number to "Reached home. Call me on 9876501234",
            number to "Photos from the trip: https://photos.example.com/a/1",
            "big_shop_x1y2z3a4_agent@rbm.goog" to "You have won a voucher https://shop.example/v",
        ).forEach { (sender, body) -> assertNull(body, ScamDetector.check(sender, body)) }
    }
}
