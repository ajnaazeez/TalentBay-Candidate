package com.waqttix.talentbay.candidate

import android.media.AudioAttributes
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

class MainActivity : FlutterActivity(), TextToSpeech.OnInitListener {
    private val channelName = "com.talentbay.candidate/tara_voice"
    private val mainHandler = Handler(Looper.getMainLooper())

    private var voiceChannel: MethodChannel? = null
    private var tts: TextToSpeech? = null
    private var isTtsInitialized = false
    private var isTtsReady = false
    private var selectedFemaleVoice: Voice? = null
    private var pendingSpeak: PendingSpeakRequest? = null
    private var activeUtteranceId: String? = null

    private data class PendingSpeakRequest(
        val text: String,
        val rate: Float,
        val pitch: Float,
        val volume: Float,
        val result: MethodChannel.Result,
    )

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        ensureTtsInitialized()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ensureTtsInitialized()

        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        voiceChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "speak" -> {
                    val text = call.argument<String>("text")?.trim().orEmpty()
                    if (text.isEmpty()) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    val rate = (call.argument<Double>("rate") ?: 1.11).toFloat()
                    val pitch = (call.argument<Double>("pitch") ?: 1.02).toFloat()
                    val volume = (call.argument<Double>("volume") ?: 0.92).toFloat()
                    handleSpeak(text, rate, pitch, volume, result)
                }
                "stop" -> {
                    pendingSpeak = null
                    activeUtteranceId = null
                    tts?.stop()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun ensureTtsInitialized() {
        if (tts != null) return
        try {
            tts = TextToSpeech(applicationContext, this)
        } catch (_: Throwable) {
            isTtsInitialized = true
            isTtsReady = false
            tts = null
        }
    }

    private fun notifySpeechEndedIfActive(utteranceId: String?) {
        mainHandler.post {
            if (utteranceId == null || utteranceId == activeUtteranceId) {
                activeUtteranceId = null
                voiceChannel?.invokeMethod("onSpeechState", mapOf("speaking" to false))
            }
        }
    }

    override fun onInit(status: Int) {
        isTtsInitialized = true
        val engine = tts
        if (status != TextToSpeech.SUCCESS || engine == null) {
            isTtsReady = false
            pendingSpeak?.result?.success(false)
            pendingSpeak = null
            return
        }

        try {
            engine.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ASSISTANT)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build()
            )

            engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                override fun onStart(utteranceId: String?) {}

                override fun onDone(utteranceId: String?) {
                    notifySpeechEndedIfActive(utteranceId)
                }

                @Deprecated("Deprecated in Java")
                override fun onError(utteranceId: String?) {
                    notifySpeechEndedIfActive(utteranceId)
                }

                override fun onError(utteranceId: String?, errorCode: Int) {
                    notifySpeechEndedIfActive(utteranceId)
                }

                override fun onStop(utteranceId: String?, interrupted: Boolean) {
                    notifySpeechEndedIfActive(utteranceId)
                }
            })

            selectedFemaleVoice = selectPreferredFemaleVoice(engine)
            isTtsReady = selectedFemaleVoice != null
        } catch (_: Throwable) {
            selectedFemaleVoice = null
            isTtsReady = false
        }

        val pending = pendingSpeak
        pendingSpeak = null
        if (pending != null) {
            speakWithSelectedFemaleVoice(pending.text, pending.rate, pending.pitch, pending.volume, pending.result)
        }
    }

    private fun handleSpeak(
        text: String,
        rate: Float,
        pitch: Float,
        volume: Float,
        result: MethodChannel.Result,
    ) {
        ensureTtsInitialized()
        if (!isTtsInitialized) {
            pendingSpeak?.result?.success(false)
            pendingSpeak = PendingSpeakRequest(text, rate, pitch, volume, result)
            return
        }
        speakWithSelectedFemaleVoice(text, rate, pitch, volume, result)
    }

    private fun speakWithSelectedFemaleVoice(
        text: String,
        rate: Float,
        pitch: Float,
        volume: Float,
        result: MethodChannel.Result,
    ) {
        val engine = tts
        if (engine == null || !isTtsReady) {
            result.success(false)
            return
        }

        val voice = selectedFemaleVoice ?: selectPreferredFemaleVoice(engine).also {
            selectedFemaleVoice = it
        }
        if (voice == null) {
            // Never fall back to a default/male voice
            result.success(false)
            return
        }

        engine.stop()
        engine.language = voice.locale
        engine.voice = voice
        engine.setSpeechRate(rate.coerceIn(0.85f, 1.35f))
        engine.setPitch(pitch.coerceIn(0.95f, 1.15f))

        val params = Bundle().apply {
            putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, volume.coerceIn(0.5f, 1.0f))
        }
        val utteranceId = "tara_${System.currentTimeMillis()}"
        activeUtteranceId = utteranceId
        val status = engine.speak(text, TextToSpeech.QUEUE_FLUSH, params, utteranceId)
        if (status != TextToSpeech.SUCCESS) {
            activeUtteranceId = null
        }
        result.success(status == TextToSpeech.SUCCESS)
    }

    private fun selectPreferredFemaleVoice(engine: TextToSpeech): Voice? {
        val availableVoices = try {
            engine.voices
        } catch (_: Throwable) {
            null
        } ?: return null
        val malePattern = Regex(
            "(^|[-_#]|\\b)(male|david|mark|george|daniel|ryan|guy|richard|sean|alex|fred|james|liam|christopher|eric|roger|steffan|rishi|ravi|hemant|prabhat|kishan|aaron|arthur|oliver|thomas|gbg|iol|iom|rjs|tpd|m0[0-9]|m1[0-9])($|[-_#]|\\b)",
            RegexOption.IGNORE_CASE
        )
        val femalePriorityPatterns = listOf(
            Regex("en-us-x-sfg", RegexOption.IGNORE_CASE),
            Regex("en-us-x-tpf", RegexOption.IGNORE_CASE),
            Regex("en-us-x-iob", RegexOption.IGNORE_CASE),
            Regex("en-us-x-tpc", RegexOption.IGNORE_CASE),
            Regex("en-gb-x-gba", RegexOption.IGNORE_CASE),
            Regex("en-gb-x-gbb", RegexOption.IGNORE_CASE),
            Regex("en-gb-x-gbc", RegexOption.IGNORE_CASE),
            Regex("en-au-x-afa", RegexOption.IGNORE_CASE),
            Regex("en-in-x-ena", RegexOption.IGNORE_CASE),
            Regex("en-in-x-enc", RegexOption.IGNORE_CASE),
            Regex("(aria|jenny|ava|emma|sonia|samantha|neerja|heera|female|woman|_f0|-f-|#female)", RegexOption.IGNORE_CASE),
        )

        val candidates = availableVoices.filter { voice ->
            val lang = voice.locale?.language?.lowercase(Locale.ROOT) ?: ""
            val name = voice.name.lowercase(Locale.ROOT)
            lang == "en" && !malePattern.containsMatchIn(name)
        }
        if (candidates.isEmpty()) return null

        var bestVoice: Voice? = null
        var bestScore = -1

        for (voice in candidates) {
            val name = voice.name.lowercase(Locale.ROOT)
            val patternIndex = femalePriorityPatterns.indexOfFirst { it.containsMatchIn(name) }
            if (patternIndex < 0) continue

            var score = (femalePriorityPatterns.size - patternIndex) * 40
            score += when (voice.quality) {
                Voice.QUALITY_VERY_HIGH -> 120
                Voice.QUALITY_HIGH -> 90
                Voice.QUALITY_NORMAL -> 25
                else -> 5
            }
            if (!voice.isNetworkConnectionRequired) {
                score += 20
            }
            val country = voice.locale?.country?.uppercase(Locale.ROOT) ?: ""
            if (country == "US" || country == "GB" || country == "IN") {
                score += 10
            }
            if (score > bestScore) {
                bestScore = score
                bestVoice = voice
            }
        }

        return bestVoice
    }

    override fun onDestroy() {
        pendingSpeak = null
        activeUtteranceId = null
        tts?.stop()
        tts?.shutdown()
        tts = null
        super.onDestroy()
    }
}
