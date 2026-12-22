package com.dhivalabs.clear_sms

import java.net.URLDecoder

/** Parses the part after the scheme in `smsto:+91...?body=...` links. */
object SmsLink {
    fun recipient(encoded: String?): String? =
        encoded?.substringBefore('?')?.let(::decode)
            ?.trim('/', ' ')?.split(',', ';')?.first()?.trim()?.ifEmpty { null }

    fun body(encoded: String?): String? =
        encoded?.substringAfter('?', "")?.split('&')
            ?.firstOrNull { it.startsWith("body=", ignoreCase = true) }
            ?.substringAfter('=')?.let(::decode)?.ifEmpty { null }

    // In these links "+" is a literal plus (country codes), not a space.
    private fun decode(value: String): String = try {
        URLDecoder.decode(value.replace("+", "%2B"), "UTF-8")
    } catch (_: IllegalArgumentException) {
        value
    }
}
