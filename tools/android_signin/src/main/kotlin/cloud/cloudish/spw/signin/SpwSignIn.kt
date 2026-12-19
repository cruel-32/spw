package cloud.cloudish.spw.signin

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.content.pm.PackageManager
import java.security.MessageDigest
import androidx.credentials.CredentialManager
import androidx.credentials.CustomCredential
import androidx.credentials.GetCredentialRequest
import androidx.credentials.exceptions.GetCredentialCancellationException
import androidx.credentials.exceptions.GetCredentialException
import androidx.credentials.exceptions.NoCredentialException
import com.google.android.libraries.identity.googleid.GetGoogleIdOption
import com.google.android.libraries.identity.googleid.GetSignInWithGoogleOption
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot

/**
 * 앱 안 Google 로그인 (Credential Manager 계정 선택 창 → Google ID 토큰).
 * 게임: Engine.get_singleton("SpwSignIn").signIn(웹 클라이언트 ID, nonce)
 *   → 신호 sign_in_done(id_token) 또는 sign_in_failed(code, message)
 *   code: "cancel" 사용자가 닫음 · "no_account" 기기에 쓸 Google 계정 없음 · "error" 그 밖 (브라우저 로그인은 사용자가 선택)
 * 서버가 ID 토큰의 서명·aud(웹 클라이언트 ID)·nonce 를 확인한다 (admin/accounts.mjs /api/auth/native/finish).
 */
class SpwSignIn(godot: Godot) : GodotPlugin(godot) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val done = SignalInfo("sign_in_done", String::class.java)
    private val failed = SignalInfo("sign_in_failed", String::class.java, String::class.java)

    override fun getPluginName() = "SpwSignIn"

    override fun getPluginSignals() = setOf(done, failed)

    // Custom Tabs protocol. Keep OAuth in the system browser's security context.
    @UsedByGodot
    fun openLoginTab(url: String): Boolean {
        val act = activity ?: return false
        val uri = Uri.parse(url)
        if (uri.scheme != "https" || uri.authority != "spw.cloudish.cloud" ||
            uri.path != "/api/auth/go") return false
        val intent = Intent(Intent.ACTION_VIEW, uri).apply {
            putExtras(Bundle().apply { putBinder("android.support.customtabs.extra.SESSION", null) })
            putExtra("android.support.customtabs.extra.TITLE_VISIBILITY", 1)
        }
        return try {
            act.startActivity(intent)
            true
        } catch (_: android.content.ActivityNotFoundException) {
            false
        } catch (_: SecurityException) {
            false
        }
    }

    @UsedByGodot
    @Suppress("DEPRECATION")
    fun signingSha1(): String {
        val act = activity ?: return ""
        return runCatching {
            val pm = act.packageManager
            val cert = if (android.os.Build.VERSION.SDK_INT >= 28) {
                pm.getPackageInfo(act.packageName, PackageManager.GET_SIGNING_CERTIFICATES)
                    .signingInfo?.apkContentsSigners?.firstOrNull()
            } else {
                pm.getPackageInfo(act.packageName, PackageManager.GET_SIGNATURES).signatures?.firstOrNull()
            } ?: return ""
            MessageDigest.getInstance("SHA-1").digest(cert.toByteArray()).joinToString(":") { "%02X".format(it) }
        }.getOrDefault("")
    }

    @UsedByGodot
    fun signIn(webClientId: String, nonce: String) = requestGoogle(webClientId, nonce, false)

    @UsedByGodot
    fun signInSheet(webClientId: String, nonce: String) = requestGoogle(webClientId, nonce, true)

    private fun requestGoogle(webClientId: String, nonce: String, sheetOnly: Boolean) {
        val act = activity
        if (act == null || webClientId.isBlank() || nonce.isBlank()) {
            emitSignal(failed.name, "not_ready", "")
            return
        }
        scope.launch {
            var stage = if (sheetOnly) "sheet" else "button"
            try {
                val cm = CredentialManager.create(act)
                val buttonResult = if (sheetOnly) null else try {
                    val button = GetSignInWithGoogleOption.Builder(webClientId).setNonce(nonce).build()
                    cm.getCredential(act, GetCredentialRequest.Builder().addCredentialOption(button).build())
                } catch (_: NoCredentialException) {
                    null
                }
                val result = buttonResult ?: run {
                    stage = "sheet"
                    val sheet = GetGoogleIdOption.Builder()
                        .setFilterByAuthorizedAccounts(false).setServerClientId(webClientId)
                        .setAutoSelectEnabled(false).setNonce(nonce).build()
                    cm.getCredential(act, GetCredentialRequest.Builder().addCredentialOption(sheet).build())
                }
                stage = "parse"
                val c = result.credential
                if (c is CustomCredential && c.type == GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL) {
                    emitSignal(done.name, GoogleIdTokenCredential.createFrom(c.data).idToken)
                } else {
                    emitSignal(failed.name, "unexpected_type", "")
                }
            } catch (e: Exception) {
                val code = when (e) {
                    is GetCredentialCancellationException -> "cancel"
                    is NoCredentialException -> "no_account"
                    is androidx.credentials.exceptions.GetCredentialProviderConfigurationException -> "provider"
                    is androidx.credentials.exceptions.GetCredentialInterruptedException -> "interrupted"
                    is GetCredentialException -> "credential"
                    else -> "error"
                }
                // Never forward exception text, which can contain account details.
                val message = e.message.orEmpty()
                val outer = Regex("""^(?:statusCode=)?([0-9]{1,5})(?=[:\s]|$)""")
                    .find(message)?.groupValues?.get(1)
                // Play Services can wrap a specific reason inside "16: [xxxxx] ...".
                val detail = Regex("""\[([0-9]{1,5})\]""").find(message)?.groupValues?.get(1)
                val status = listOfNotNull(outer, detail).distinct().joinToString("/").ifEmpty { "-" }
                emitSignal(failed.name, code, "$stage/$status")
            }
        }
    }
}
