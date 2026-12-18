package app.vinylaudio.vinyl_audio_player

import android.content.Context
import android.content.Intent
import android.database.Cursor
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import java.io.ByteArrayOutputStream
import java.io.FileNotFoundException
import java.util.ArrayDeque

/** Persist only the provider's read permission. No copying collections into private storage. */
internal class SafLibrary(private val context: Context) {
    private val resolver = context.contentResolver
    private val columns = arrayOf(
        Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME,
        Document.COLUMN_LAST_MODIFIED, Document.COLUMN_SIZE, Document.COLUMN_MIME_TYPE,
    )
    private val extensions = setOf(
        "mp3", "wav", "flac", "aac", "m4a", "ogg", "opus", "wma", "aif",
        "aiff", "alac", "m4b", "oga", "mp4", "webm", "ape", "aifc",
    )

    private fun keep(uri: Uri) {
        require(uri.scheme == "content" && !uri.authority.isNullOrEmpty())
        resolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }

    fun keepFolder(uri: Uri): String {
        require(DocumentsContract.isTreeUri(uri))
        keep(uri)
        return uri.toString()
    }

    fun forget(uri: Uri) {
        if (resolver.persistedUriPermissions.any { it.uri == uri && it.isReadPermission }) {
            resolver.releasePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
    }

    private fun rows(uri: Uri): Cursor {
        val c = resolver.query(uri, columns, null, null, null)
            ?: throw FileNotFoundException("Provider unavailable")
        // A transient partial listing must never be mistaken for a deletion.
        if (c.extras.getBoolean(DocumentsContract.EXTRA_LOADING, false) ||
            c.extras.getString(DocumentsContract.EXTRA_ERROR) != null) {
            c.close()
            throw IllegalStateException("Provider not ready")
        }
        return c
    }

    private fun Cursor.field(key: String): String? {
        val index = getColumnIndex(key)
        return if (index < 0 || isNull(index)) null else getString(index)
    }

    private fun Cursor.entry(uri: Uri): Map<String, Any>? {
        val name = field(Document.COLUMN_DISPLAY_NAME)?.takeIf { it.length in 1..1024 }
            ?: return null
        if (name.substringAfterLast('.', "").lowercase() !in extensions) return null
        val id = field(Document.COLUMN_DOCUMENT_ID)
            ?: runCatching { DocumentsContract.getDocumentId(uri) }.getOrNull()
            ?: uri.toString()
        return mapOf(
            "uri" to uri.toString(),
            "identity" to ("${uri.authority}/$id"),
            "name" to name,
            "modified" to (field(Document.COLUMN_LAST_MODIFIED)?.toLongOrNull() ?: 0L),
            "size" to (field(Document.COLUMN_SIZE)?.toLongOrNull() ?: -1L),
        )
    }

    fun keepFiles(uris: Set<Uri>): List<Map<String, Any>> {
        val results = mutableListOf<Map<String, Any>>()
        var failure: Exception? = null
        for (uri in uris) {
            try {
                require(uri.scheme == "content")
                rows(uri).use { cursor ->
                    if (cursor.moveToFirst()) {
                        val entry = cursor.entry(uri) ?: return@use
                        keep(uri)
                        results.add(entry)
                    }
                }
            } catch (e: Exception) {
                failure = e
            }
        }
        if (results.isEmpty()) throw failure ?: IllegalArgumentException("No supported files")
        return results
    }

    fun scan(root: Uri): List<Map<String, Any>> {
        require(DocumentsContract.isTreeUri(root))
        val queue = ArrayDeque<String>()
        queue.add(DocumentsContract.getTreeDocumentId(root))
        val visited = mutableSetOf<String>()
        val files = mutableListOf<Map<String, Any>>()
        var count = 0
        while (queue.isNotEmpty()) {
            val parent = queue.removeFirst()
            if (!visited.add(parent)) continue
            val children = DocumentsContract.buildChildDocumentsUriUsingTree(root, parent)
            rows(children).use { cursor ->
                while (cursor.moveToNext()) {
                    if (Thread.interrupted()) throw InterruptedException()
                    require(++count <= 100_000)
                    val id = cursor.field(Document.COLUMN_DOCUMENT_ID) ?: continue
                    if (cursor.field(Document.COLUMN_MIME_TYPE) == Document.MIME_TYPE_DIR) {
                        queue.add(id)
                    } else {
                        val uri = DocumentsContract.buildDocumentUriUsingTree(root, id)
                        cursor.entry(uri)?.let { files.add(it) }
                    }
                }
            }
        }
        return files
    }

    fun metadata(uri: Uri): Map<String, Any> {
        val tags = mutableMapOf<String, Any>()
        val reader = MediaMetadataRetriever()
        try {
            reader.setDataSource(context, uri)
            fun text(key: String, field: Int) {
                reader.extractMetadata(field)?.take(1024)?.let { tags[key] = it }
            }
            fun number(key: String, field: Int) {
                reader.extractMetadata(field)?.toLongOrNull()?.let { tags[key] = it }
            }
            text("title", MediaMetadataRetriever.METADATA_KEY_TITLE)
            text("artist", MediaMetadataRetriever.METADATA_KEY_ARTIST)
            text("album", MediaMetadataRetriever.METADATA_KEY_ALBUM)
            text("genre", MediaMetadataRetriever.METADATA_KEY_GENRE)
            number("year", MediaMetadataRetriever.METADATA_KEY_YEAR)
            number("bitrate", MediaMetadataRetriever.METADATA_KEY_BITRATE)
            number("duration", MediaMetadataRetriever.METADATA_KEY_DURATION)
            if (Build.VERSION.SDK_INT >= 31) {
                number("sampleRate", MediaMetadataRetriever.METADATA_KEY_SAMPLERATE)
            }
            runCatching { reader.embeddedPicture?.let(::thumbnail) }
                .getOrNull()?.let { tags["art"] = it }
        } catch (_: IllegalArgumentException) {
            // Metadata is optional; unsupported/malformed files fall back to the filename.
        } finally {
            runCatching { reader.release() }
        }
        return tags
    }

    private fun thumbnail(bytes: ByteArray): ByteArray? {
        if (bytes.isEmpty() || bytes.size > 12 * 1024 * 1024) return null
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
        val edge = maxOf(options.outWidth, options.outHeight)
        if (edge !in 1..16000) return null
        options.inJustDecodeBounds = false
        // The decoder treats zero as 1, but our integer division needs it explicitly.
        options.inSampleSize = 1
        while (edge / options.inSampleSize > 512) options.inSampleSize *= 2
        val image = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options) ?: return null
        val small = if (maxOf(image.width, image.height) > 256) {
            val scale = 256.0 / maxOf(image.width, image.height)
            Bitmap.createScaledBitmap(image, maxOf(1, (image.width * scale).toInt()),
                maxOf(1, (image.height * scale).toInt()), true)
        } else image
        try {
            for (quality in intArrayOf(83, 60)) {
                val out = ByteArrayOutputStream()
                if (small.compress(Bitmap.CompressFormat.JPEG, quality, out) && out.size() <= 65536) {
                    return out.toByteArray()
                }
            }
        } finally {
            if (small !== image) small.recycle()
            image.recycle()
        }
        return null
    }

    fun waveform(uri: Uri, cancelled: () -> Boolean): List<Double> =
        DecoderPeaks.read(context, uri, cancelled)
}
