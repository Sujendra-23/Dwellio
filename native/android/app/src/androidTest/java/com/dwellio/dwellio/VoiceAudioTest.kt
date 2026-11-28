package com.dwellio.dwellio

import android.Manifest
import android.util.Base64
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.rule.GrantPermissionRule
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test

class VoiceAudioTest {
    @get:Rule val permission = GrantPermissionRule.grant(Manifest.permission.RECORD_AUDIO)

    @Test
    fun nativePCMInputPlaybackInterruptionAndClose() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        check(context.packageName.endsWith(".dev"))
        val audio = NativeVoiceAudio(context)
        val received = CountDownLatch(2)
        val failure = AtomicReference<String?>(null)
        try {
            audio.startPlayback()
            audio.startMicrophone(
                { bytes ->
                    if (bytes.isEmpty() || bytes.size % 2 != 0 || bytes.size > 24000)
                        failure.set("Invalid 24k PCM packet")
                    received.countDown()
                },
                { failure.set(it) },
            )
            assertTrue("Microphone did not deliver PCM", received.await(5, TimeUnit.SECONDS))
            assertNull(failure.get())
            audio.enqueue("reply_audio", Base64.encodeToString(ByteArray(4800), Base64.NO_WRAP))
            Thread.sleep(70)
            val played = audio.interrupt()
            assertTrue(played.milliseconds in 0..150)
            audio.stopMicrophone()
            val restarted = CountDownLatch(1)
            audio.startMicrophone({ restarted.countDown() }, { failure.set(it) })
            assertTrue("Microphone did not restart", restarted.await(5, TimeUnit.SECONDS))
            assertNull(failure.get())
        } finally {
            audio.close()
        }
    }
}
