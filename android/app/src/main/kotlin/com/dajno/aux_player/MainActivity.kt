package com.dajno.aux_player

import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : AudioServiceActivity() {
    private var exposedApk: File? = null
    private var widgetChannel: MethodChannel? = null
    private var pendingAction: String? = null

    private fun auxAction(intent: Intent?): String? =
        intent?.data?.takeIf { it.scheme == AuxWidgets.ACTION_SCHEME }?.toString()

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val action = auxAction(intent) ?: return
        val channel = widgetChannel
        if (channel != null) channel.invokeMethod("action", action) else pendingAction = action
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        pendingAction = auxAction(intent)
        widgetChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "aux/widgets").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "nowPlaying" -> {
                        AuxWidgets.saveNowPlaying(
                            this@MainActivity,
                            call.argument<String>("title"),
                            call.argument<String>("artist"),
                            call.argument<Boolean>("playing") ?: false,
                            call.argument<String>("cover"),
                        )
                        result.success(null)
                    }
                    "shortcuts" -> {
                        AuxWidgets.saveShortcuts(this@MainActivity, call.argument<String>("json") ?: "[]")
                        result.success(null)
                    }
                    "takeAction" -> {
                        result.success(pendingAction)
                        pendingAction = null
                    }
                    else -> result.notImplemented()
                }
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "aux/package_installer")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "canRequestPackageInstalls" -> result.success(
                        Build.VERSION.SDK_INT < Build.VERSION_CODES.O || packageManager.canRequestPackageInstalls()
                    )
                    "openInstallPermissionSettings" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
                        }
                        result.success(null)
                    }
                    "install" -> {
                        val apk = File(call.argument<String>("path")!!)
                        exposedApk = apk
                        if (!signaturesMatch(apk)) {
                            result.success("signatureMismatch")
                        } else {
                            val uri = FileProvider.getUriForFile(this, "$packageName.updates", apk)
                            val intent = Intent(Intent.ACTION_VIEW)
                                .setDataAndType(uri, "application/vnd.android.package-archive")
                                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                            try {
                                startActivity(intent)
                                result.success("started")
                            } catch (e: Exception) {
                                result.success("declined")
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun signaturesMatch(apk: File): Boolean {
        val archive = packageArchiveInfo(apk) ?: return true
        val archiveSigners = signers(archive)
        if (archiveSigners.isEmpty()) return true
        return archiveSigners == signers(installedPackageInfo())
    }

    @Suppress("DEPRECATION")
    private fun packageArchiveInfo(apk: File): PackageInfo? {
        val info = packageManager.getPackageArchiveInfo(apk.path, signatureFlags()) ?: return null
        info.applicationInfo?.sourceDir = apk.path
        info.applicationInfo?.publicSourceDir = apk.path
        return info
    }

    @Suppress("DEPRECATION")
    private fun installedPackageInfo(): PackageInfo = packageManager.getPackageInfo(packageName, signatureFlags())

    @Suppress("DEPRECATION")
    private fun signatureFlags(): Int =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) PackageManager.GET_SIGNING_CERTIFICATES
        else PackageManager.GET_SIGNATURES

    @Suppress("DEPRECATION")
    private fun signers(info: PackageInfo): Set<String> =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.signingInfo?.apkContentsSigners?.map { it.toCharsString() }?.toSet() ?: emptySet()
        } else {
            info.signatures?.map { it.toCharsString() }?.toSet() ?: emptySet()
        }
}
