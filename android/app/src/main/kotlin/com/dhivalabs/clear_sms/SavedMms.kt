package com.dhivalabs.clear_sms

import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.provider.Telephony
import org.json.JSONObject

/**
 * Reads picture messages and the RCS chats that Google Messages copies into
 * Android's MMS store. ClearSMS can show and delete these, not send them.
 *
 * SMS and MMS number their messages separately, so everywhere outside this
 * file an MMS has a negative id.
 */
object SavedMms {

    class Row(
        val id: Long, val threadId: Long, val date: Long, val box: Int,
        val unread: Boolean, val subscription: Int?,
    )

    class Media(val id: Long, val type: String)
    class Link(val label: String, val uri: String)

    class Content {
        val texts = ArrayList<String>()
        val media = ArrayList<Media>()
        val links = ArrayList<Link>()
        var isCard = false
        val text get() = texts.filter(String::isNotBlank).joinToString("\n")
    }

    // PDU header types: sent and fully received messages. Others are notices.
    private const val SEND_REQ = 128
    private const val RETRIEVE_CONF = 132
    private const val ADDRESS_FROM = 137
    private const val ADDRESS_TO = 151
    private const val CARD_TYPE = "application/vnd.gsma.botmessage"
    private val PARTS: Uri = Uri.parse("content://mms/part")

    /** Newest first. Only small columns: contents are read separately. */
    fun rows(context: Context, where: String = "1", limit: Int = Int.MAX_VALUE): List<Row> {
        val rows = ArrayList<Row>()
        context.contentResolver.query(
            Telephony.Mms.CONTENT_URI,
            arrayOf(
                Telephony.Mms._ID, Telephony.Mms.THREAD_ID, Telephony.Mms.DATE,
                Telephony.Mms.MESSAGE_BOX, Telephony.Mms.READ, Telephony.Mms.SUBSCRIPTION_ID
            ),
            "${Telephony.Mms.MESSAGE_TYPE} IN ($SEND_REQ, $RETRIEVE_CONF) AND " +
                "${Telephony.Mms.MESSAGE_BOX} != ${Telephony.Mms.MESSAGE_BOX_DRAFTS} AND ($where)",
            null,
            "${Telephony.Mms.DATE} DESC, ${Telephony.Mms._ID} ASC"
        )?.use { c ->
            while (rows.size < limit && c.moveToNext()) {
                val box = c.getInt(3)
                rows += Row(
                    id = -c.getLong(0),
                    threadId = c.getLong(1),
                    date = c.getLong(2) * 1000, // Stored in seconds, unlike SMS.
                    box = box,
                    unread = c.getInt(4) == 0 && box == Telephony.Mms.MESSAGE_BOX_INBOX,
                    subscription = if (c.isNull(5)) null else c.getInt(5),
                )
            }
        }
        return rows
    }

    /** One page of a thread, older than the given message if there is one. */
    fun page(
        context: Context, threadId: Long, beforeDate: Long?, beforeId: Long?, limit: Int
    ): List<Row> {
        var where = "${Telephony.Mms.THREAD_ID} = $threadId"
        if (beforeDate != null && beforeId != null) {
            val date = "${Telephony.Mms.DATE} * 1000"
            where += " AND ($date < $beforeDate OR " +
                "($date = $beforeDate AND ${Telephony.Mms._ID} > ${-beforeId}))"
        }
        return rows(context, where, limit)
    }

    /** Text, pictures and buttons of the given messages. */
    fun contents(context: Context, ids: List<Long>): Map<Long, Content> {
        val found = HashMap<Long, Content>()
        for (chunk in ids.chunked(400)) {
            context.contentResolver.query(
                PARTS, arrayOf("_id", "mid", "ct", "text"),
                "mid IN (${chunk.joinToString(",") { (-it).toString() }})", null, "_id ASC"
            )?.use { c ->
                while (c.moveToNext()) {
                    val partId = c.getLong(0)
                    val type = c.getString(2) ?: continue
                    val content = found.getOrPut(-c.getLong(1)) { Content() }
                    when {
                        type.startsWith("text/plain") ->
                            content.texts += c.getString(3) ?: read(context, partId)
                        type.startsWith(CARD_TYPE) -> readCard(read(context, partId), content)
                        type.startsWith("image/") || type.startsWith("video/") ||
                            type.startsWith("audio/") -> content.media += Media(partId, type)
                    }
                }
            }
        }
        return found
    }

    /** What the list shows for a message with no text. */
    fun summary(content: Content?): String = when {
        content == null -> "Message"
        content.text.isNotEmpty() -> content.text
        content.media.any { it.type.startsWith("video/") } -> "Video"
        content.media.any { it.type.startsWith("image/") } -> "Picture"
        content.media.isNotEmpty() -> "Audio"
        else -> "Message"
    }

    /** The other side of the chat. */
    fun address(context: Context, row: Row): String? {
        val wanted =
            if (row.box == Telephony.Mms.MESSAGE_BOX_INBOX) ADDRESS_FROM else ADDRESS_TO
        return context.contentResolver.query(
            Uri.parse("content://mms/${-row.id}/addr"), arrayOf("address"),
            "type = $wanted", null, null
        )?.use { c -> if (c.moveToFirst()) c.getString(0) else null }
    }

    fun mediaUri(partId: Long): Uri = ContentUris.withAppendedId(PARTS, partId)

    fun mediaBytes(context: Context, partId: Long): ByteArray? =
        context.contentResolver.openInputStream(mediaUri(partId))?.use { it.readBytes() }

    fun markThreadRead(context: Context, threadId: Long) {
        context.contentResolver.update(
            Telephony.Mms.CONTENT_URI,
            ContentValues().apply {
                put(Telephony.Mms.READ, 1)
                put(Telephony.Mms.SEEN, 1)
            },
            "${Telephony.Mms.THREAD_ID} = $threadId AND ${Telephony.Mms.READ} = 0", null
        )
    }

    private fun read(context: Context, partId: Long): String = try {
        mediaBytes(context, partId)?.decodeToString() ?: ""
    } catch (_: Exception) {
        ""
    }

    /** RCS business cards: a title, text and buttons, alone or in a row. */
    private fun readCard(json: String, into: Content) {
        into.isCard = true
        try {
            val message = JSONObject(json).optJSONObject("message") ?: return
            message.optJSONObject("generalPurposeCard")?.optJSONObject("content")
                ?.let { addCard(it, into) }
            message.optJSONObject("generalPurposeCardCarousel")?.optJSONArray("content")
                ?.let { cards ->
                    for (i in 0 until cards.length()) {
                        cards.optJSONObject(i)?.let { addCard(it, into) }
                    }
                }
        } catch (_: Exception) {
            // Not the documented format: any pictures are still shown.
        }
    }

    private fun addCard(card: JSONObject, into: Content) {
        into.texts += card.optString("title")
        into.texts += card.optString("description")
        val suggestions = card.optJSONArray("suggestions") ?: return
        for (i in 0 until suggestions.length()) {
            val action = suggestions.optJSONObject(i)?.optJSONObject("action") ?: continue
            val url = action.optJSONObject("urlAction")?.optJSONObject("openUrl")
                ?.optString("url").orEmpty()
            val phone = action.optJSONObject("dialerAction")?.optJSONObject("dialPhoneNumber")
                ?.optString("phoneNumber").orEmpty()
            val uri = url.ifEmpty { if (phone.isEmpty()) "" else "tel:$phone" }
            if (uri.isNotEmpty()) {
                into.links += Link(action.optString("displayText").ifEmpty { "Open" }, uri)
            }
        }
    }
}
