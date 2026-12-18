package com.dpo.mobile

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Hands a downloaded APK to the Android package installer so the app can update itself.
 *
 * - `canInstall`: whether Android lets this app install APKs ("Install unknown apps").
 * - `openInstallSettings`: opens that Android settings page for this app.
 * - `installApk`: replies "need_permission" (and opens the settings page) when installs
 *   from this app are not allowed yet.
 */
class AppUpdatePlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var context: Context

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, CHANNEL)
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "canInstall" -> result.success(canInstallPackages())
            "openInstallSettings" -> {
                openInstallSettings()
                result.success(null)
            }
            "installApk" -> installApk(call, result)
            else -> result.notImplemented()
        }
    }

    private fun installApk(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path")
        if (path.isNullOrBlank()) {
            result.error("bad_args", "path required", null)
            return
        }
        if (!canInstallPackages()) {
            openInstallSettings()
            result.success("need_permission")
            return
        }
        try {
            val uri = FileProvider.getUriForFile(
                context,
                "${context.packageName}.fileprovider",
                File(path),
            )
            val install = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                // CLEAR_TASK drops a package-installer task left over from an earlier update;
                // without it Android reuses that stale task and the install screen never shows.
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
            }
            context.startActivity(install)
            result.success("ok")
        } catch (error: Exception) {
            result.error("install_failed", error.message, null)
        }
    }

    /** True when Android lets this app hand APKs to the installer (always true before Android 8). */
    private fun canInstallPackages(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            context.packageManager.canRequestPackageInstalls()

    /** Opens "Install unknown apps" for this app so the user can switch it on. */
    private fun openInstallSettings() {
        val settings = Intent(
            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
            Uri.parse("package:${context.packageName}"),
        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        context.startActivity(settings)
    }

    companion object {
        private const val CHANNEL = "com.dpo.mobile/app_update"
    }
}
