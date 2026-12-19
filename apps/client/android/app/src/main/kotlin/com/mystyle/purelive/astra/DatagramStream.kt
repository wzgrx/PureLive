package com.mystyle.purelive.astra

import android.content.Context
import android.net.wifi.WifiManager
import android.os.SystemClock
import androidx.media3.common.C
import androidx.media3.common.PlaybackException
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSourceException
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.UdpDataSource
import java.io.IOException
import java.io.InterruptedIOException
import java.net.InetAddress
import java.net.SocketTimeoutException

private const val DATAGRAM_WAIT_MS = 10_000L
private const val SOCKET_POLL_MS = 1_000

/** A single socket per player. Deliver only TS packets to the demuxer.
 * Media3's UDP reader returns a single datagram when given a full-size buffer.
 */
@UnstableApi
internal class DatagramStream(
    private val context: Context,
    private val input: UdpDataSource = UdpDataSource(65536, SOCKET_POLL_MS)
) : DataSource by input {
    private val packet = ByteArray(65536)
    private var start = 0
    private var end = 0
    private var rtp = false
    private var lock: WifiManager.MulticastLock? = null

    override fun open(dataSpec: DataSpec): Long {
        val uri = dataSpec.uri
        val address = uri.host ?: throw IOException("Missing receiver address")
        if (uri.port !in 1..65535) throw IOException("Missing receiver port")
        rtp = uri.scheme == "rtp"
        start = 0
        end = 0
        try {
            if (InetAddress.getByName(address).isMulticastAddress) {
                val wifi = context.applicationContext.getSystemService(WifiManager::class.java)
                lock = wifi?.createMulticastLock("astra:iptv")
                lock?.acquire()
            }
            return input.open(dataSpec.withUri(uri.buildUpon().scheme("udp").build()))
        } catch (e: Exception) {
            runCatching { close() }
            throw e
        }
    }

    private fun byte(i: Int) = packet[i].toInt() and 255

    private fun unpack(size: Int): Boolean {
        var offset = 0
        var limit = size
        if (rtp) {
            if (size < 12 || byte(0) ushr 6 != 2) return false
            val type = byte(1) and 127
            // RFC 2250 MPEG2-TS, or a dynamic assignment containing full TS packets.
            if (type != 33 && type < 96) return false
            offset = 12 + 4 * (byte(0) and 15)
            if (byte(0) and 16 != 0) {
                if (offset + 4 > limit) return false
                val words = byte(offset + 2) * 256 + byte(offset + 3)
                offset += 4 + words * 4
            }
            if (byte(0) and 32 != 0) {
                val padding = byte(size - 1)
                if (padding == 0) return false
                limit -= padding
            }
        }
        if (offset >= limit || (limit - offset) % 188 != 0) return false
        for (i in offset until limit step 188) if (byte(i) != 0x47) return false
        start = offset
        end = limit
        return true
    }

    override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
        if (length == 0) return 0
        // A blocking receive need not wake on Thread.interrupt(). Poll the
        // same socket so a retired player can give up its multicast lock.
        // Timeouts and malformed packets share one budget for usable TS.
        val since = if (start >= end) SystemClock.elapsedRealtime() else 0L
        var dropped = 0
        while (start >= end) {
            if (Thread.currentThread().isInterrupted) throw InterruptedIOException("Reception cancelled")
            if (SystemClock.elapsedRealtime() - since >= DATAGRAM_WAIT_MS)
                throw SocketTimeoutException("No MPEG transport stream")
            val size = try {
                input.read(packet, 0, packet.size)
            } catch (e: DataSourceException) {
                if (e.reason != PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT &&
                    e.cause !is SocketTimeoutException) throw e
                if (SystemClock.elapsedRealtime() - since >= DATAGRAM_WAIT_MS) throw e
                continue
            }
            if (size == C.RESULT_END_OF_INPUT) return size
            if (unpack(size)) break
            if (++dropped >= 64) throw IOException("Missing MPEG transport stream")
        }
        val count = minOf(length, end - start)
        packet.copyInto(buffer, offset, start, start + count)
        start += count
        return count
    }

    override fun close() {
        val held = lock
        lock = null
        start = 0
        end = 0
        try { input.close() } finally {
            runCatching { if (held?.isHeld == true) held.release() }
        }
    }
}
