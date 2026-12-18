package com.sabuflix.sabuflix

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Bundle
import android.os.Parcelable
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var multicastLock: WifiManager.MulticastLock? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Procurar TVs (SSDP/mDNS): sem esta trava, muitos Androids descartam os
        // pacotes multicast que as TVs mandam de volta.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sabuflix/multicast").setMethodCallHandler { call, result ->
            when (call.method) {
                "acquire" -> {
                    if (multicastLock == null) {
                        val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                        multicastLock = wifi.createMulticastLock("sabuflix-cast").apply {
                            setReferenceCounted(false)
                        }
                    }
                    multicastLock?.acquire()
                    result.success(null)
                }
                "release" -> {
                    multicastLock?.let { if (it.isHeld) it.release() }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sabuflix/external").setMethodCallHandler { call, result ->
            if (call.method == "open") {
                @Suppress("UNCHECKED_CAST")
                result.success(openExternal(call.arguments as Map<String, Any?>))
            } else {
                result.notImplemented()
            }
        }
    }

    /// Abre o vídeo em outro app (ex.: Web Video Caster), com título, pôster,
    /// legenda e os cabeçalhos HTTP que a fonte exige.
    private fun openExternal(args: Map<String, Any?>): String {
        val url = args["url"] as? String ?: return "invalid"
        val pkg = args["package"] as? String
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(Uri.parse(url), (args["mime"] as? String) ?: "video/*")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            (args["title"] as? String)?.let { putExtra("title", it) }
            (args["poster"] as? String)?.let { putExtra("poster", it) }
            (args["subtitle"] as? String)?.let { sub ->
                putExtra("subtitle", sub)
                putExtra("subs", arrayOf<Parcelable>(Uri.parse(sub)))
                putExtra("subs.name", arrayOf("Português"))
                putExtra("subs.enable", arrayOf<Parcelable>(Uri.parse(sub)))
            }
            @Suppress("UNCHECKED_CAST")
            val headers = (args["headers"] as? Map<String, String>).orEmpty()
            if (headers.isNotEmpty()) {
                val bundle = Bundle()
                headers.forEach { (k, v) -> bundle.putString(k, v) }
                putExtra("android.media.intent.extra.HTTP_HEADERS", bundle)
                putExtra("headers", headers.flatMap { listOf(it.key, it.value) }.toTypedArray())
            }
            if (pkg != null) setPackage(pkg)
        }
        return try {
            startActivity(intent)
            "opened"
        } catch (e: ActivityNotFoundException) {
            if (pkg == null) return "no_app"
            // App não instalado: abre a página dele na Play Store.
            try {
                startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=$pkg")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            } catch (_: ActivityNotFoundException) {
                startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=$pkg")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            }
            "not_installed"
        }
    }

    override fun onDestroy() {
        multicastLock?.let { if (it.isHeld) it.release() }
        super.onDestroy()
    }
}
