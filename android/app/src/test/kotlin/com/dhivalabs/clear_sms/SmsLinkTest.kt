package com.dhivalabs.clear_sms

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class SmsLinkTest {
    @Test
    fun parsesRecipientAndBody() {
        assertEquals("+919876543210", SmsLink.recipient("+919876543210?body=Hi%20there"))
        assertEquals("Hi & bye", SmsLink.body("123?body=Hi%20%26%20bye"))
        assertEquals("+91 98", SmsLink.recipient("%2B91%2098"))
        assertEquals("111", SmsLink.recipient("111,222"))
        assertEquals("100%", SmsLink.body("1?body=100%"))
    }

    @Test
    fun handlesEmptyLinks() {
        assertNull(SmsLink.recipient(""))
        assertNull(SmsLink.recipient(null))
        assertNull(SmsLink.body("123"))
    }
}
