package com.mystyle.purelive.astra

import android.net.Uri
import android.os.SystemClock
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.BaseDataSource
import androidx.media3.datasource.DataSpec
import io.github.thibaultbee.srtdroid.core.enums.ErrorType
import io.github.thibaultbee.srtdroid.core.enums.SockOpt
import io.github.thibaultbee.srtdroid.core.enums.Transtype
import io.github.thibaultbee.srtdroid.core.models.SrtError
import io.github.thibaultbee.srtdroid.core.models.SrtSocket
import io.github.thibaultbee.srtdroid.core.models.SrtUrl
import java.io.IOException
import java.io.InterruptedIOException
import java.net.SocketException
import java.net.SocketTimeoutException

/** Receive live MPEG-TS over one outgoing SRT connection on the loader thread.
 * Preserve message tails across short extractor reads. Never bind a listener
 * or forward the station URL, stream id or encryption options in diagnostics.
 */
@UnstableApi
internal class LiveSrtSource : BaseDataSource(true) {
    private var client: SrtSocket? = null
    private var active: Uri? = null
    private val packet = ByteArray(2048)
    private var cursor = 0
    private var available = 0

    private fun checkActive() {
        if (Thread.currentThread().isInterrupted) throw InterruptedIOException()
    }

    override fun open(dataSpec: DataSpec): Long {
        check(client == null)
        transferInitializing(dataSpec)
        checkActive()
        val uri = dataSpec.uri
        if (dataSpec.position != 0L || uri.scheme != "srt" || !uri.userInfo.isNullOrEmpty() ||
            uri.toString().length > 16384) throw IOException("Invalid live SRT request")
        try {
            val source = SrtUrl(uri)
            require(source.mode == null || source.mode == SrtUrl.Mode.CALLER)
            require(source.transtype == null || source.transtype == Transtype.LIVE)
            val socket = SrtSocket()
            client = socket
            socket.setSockFlag(SockOpt.TRANSTYPE, Transtype.LIVE)
            socket.setSockFlag(SockOpt.CONNTIMEO, (source.connectTimeoutInMs ?: 4000).coerceIn(250, 5000))
            socket.setSockFlag(SockOpt.RCVTIMEO, 800)
            (source.receiverLatencyInMs ?: source.latencyInMs)?.let {
                socket.setSockFlag(SockOpt.RCVLATENCY, it.coerceIn(0, 8000))
            }
            source.streamId?.let {
                require(it.toByteArray().size <= 512)
                socket.setSockFlag(SockOpt.STREAMID, it)
            }
            source.passphrase?.let {
                require(it.toByteArray().size in 10..79)
                source.pbKeyLength?.takeIf { size -> size != 0 }?.let { size ->
                    require(size in setOf(16, 24, 32))
                    socket.setSockFlag(SockOpt.PBKEYLEN, size)
                }
                socket.setSockFlag(SockOpt.PASSPHRASE, it)
            }
            checkActive()
            socket.connect(source.hostname, source.port)
            checkActive()
        } catch (cancelled: InterruptedIOException) {
            close()
            throw cancelled
        } catch (_: Exception) {
            close()
            throw IOException("SRT caller connection failed")
        } catch (_: LinkageError) {
            close()
            throw IOException("SRT backend unavailable")
        }
        active = uri
        transferStarted(dataSpec)
        return C.LENGTH_UNSET.toLong()
    }

    private fun receive(socket: SrtSocket): Int {
        val deadline = SystemClock.elapsedRealtime() + 10000L
        while (true) {
            checkActive()
            try {
                return socket.recv(packet)
            } catch (_: SocketTimeoutException) {
                if (!socket.isConnected) throw IOException("SRT connection closed")
            } catch (_: SocketException) {
                val error = SrtError.lastError
                if ((error != ErrorType.ETIMEOUT && error != ErrorType.EASYNCRCV) ||
                    !socket.isConnected) throw IOException("SRT receive failed")
            }
            if (SystemClock.elapsedRealtime() >= deadline) throw SocketTimeoutException()
        }
    }

    override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
        if (length == 0) return 0
        checkActive()
        val socket = client ?: throw IOException("SRT source closed")
        if (available == 0) {
            cursor = 0
            available = receive(socket)
        }
        val amount = minOf(available, length)
        packet.copyInto(buffer, offset, cursor, cursor + amount)
        cursor += amount
        available -= amount
        bytesTransferred(amount)
        return amount
    }

    override fun getUri(): Uri? = active

    override fun close() {
        val started = active != null
        active = null
        val previous = client
        client = null
        cursor = 0
        available = 0
        try {
            previous?.close()
        } catch (_: Exception) {
            // The loader may already have observed a broken transport.
        } catch (_: LinkageError) {
            // Library initialization failed on this ABI.
        } finally {
            if (started) transferEnded()
        }
    }
}
