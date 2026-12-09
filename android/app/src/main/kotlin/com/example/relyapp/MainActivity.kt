package com.example.relyapp

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.Ringtone
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "com.example.relyapp/audio_routing"
    private val soundChannelName = "com.example.relyapp/system_sounds"
    private var activeSystemSound: Ringtone? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName).setMethodCallHandler { call, result ->
            val audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            if (audioManager == null) {
                result.error("UNAVAILABLE", "AudioManager not available", null)
                return@setMethodCallHandler
            }

            when (call.method) {
                "routeToEarpiece" -> {
                    try {
                        audioManager.mode = AudioManager.MODE_IN_COMMUNICATION
                        audioManager.isSpeakerphoneOn = false

                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            val devices = audioManager.availableCommunicationDevices
                            val earpiece = devices.firstOrNull { it.type == AudioDeviceInfo.TYPE_BUILTIN_EARPIECE }
                            if (earpiece != null) {
                                audioManager.setCommunicationDevice(earpiece)
                            }
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("ERROR", e.message, null)
                    }
                }
                "routeToSpeaker" -> {
                    try {
                        audioManager.mode = AudioManager.MODE_IN_COMMUNICATION
                        audioManager.isSpeakerphoneOn = true

                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            val devices = audioManager.availableCommunicationDevices
                            val speaker = devices.firstOrNull { it.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER }
                            if (speaker != null) {
                                audioManager.setCommunicationDevice(speaker)
                            } else {
                                audioManager.clearCommunicationDevice()
                            }
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("ERROR", e.message, null)
                    }
                }
                "resetRouting" -> {
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            audioManager.clearCommunicationDevice()
                        }
                        audioManager.isSpeakerphoneOn = false
                        audioManager.mode = AudioManager.MODE_NORMAL
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("ERROR", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, soundChannelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "playRingtone" -> playSystemSound(RingtoneManager.TYPE_RINGTONE, true, result)
                "playNotification" -> playSystemSound(RingtoneManager.TYPE_NOTIFICATION, false, result)
                "playAlarm" -> playSystemSound(RingtoneManager.TYPE_ALARM, true, result)
                "stop" -> {
                    stopSystemSound()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    /// Plays the device's real system ringtone through RingtoneManager so the
    /// fake call / SMS / calendar alert sounds exactly like the phone's own
    /// notification channels instead of a bundled asset.
    private fun playSystemSound(type: Int, loop: Boolean, result: MethodChannel.Result) {
        try {
            stopSystemSound()
            val uri: Uri = RingtoneManager.getDefaultUri(type)
                ?: run {
                    result.success(false)
                    return
                }
            val ringtone = RingtoneManager.getRingtone(applicationContext, uri)
                ?: run {
                    result.success(false)
                    return
                }

            val attributes = AudioAttributes.Builder()
                .setUsage(
                    when (type) {
                        RingtoneManager.TYPE_ALARM -> AudioAttributes.USAGE_ALARM
                        RingtoneManager.TYPE_NOTIFICATION -> AudioAttributes.USAGE_NOTIFICATION
                        else -> AudioAttributes.USAGE_NOTIFICATION_RINGTONE
                    }
                )
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            ringtone.audioAttributes = attributes

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                ringtone.isLooping = loop
            }
            ringtone.play()
            activeSystemSound = ringtone
            result.success(true)
        } catch (e: Exception) {
            result.error("ERROR", e.message, null)
        }
    }

    private fun stopSystemSound() {
        try {
            activeSystemSound?.stop()
        } catch (_: Exception) {
            // The system may have already stopped the ringtone.
        }
        activeSystemSound = null
    }

    override fun onDestroy() {
        stopSystemSound()
        super.onDestroy()
    }
}
