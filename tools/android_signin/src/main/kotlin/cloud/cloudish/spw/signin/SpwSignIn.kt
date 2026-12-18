package cloud.cloudish.spw.signin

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
 *   code: "cancel" 사용자가 닫음 · "no_account" 기기에 쓸 Google 계정 없음 · "error" 그 밖 (게임은 브라우저 로그인으로 넘어감)
 * 서버가 ID 토큰의 서명·aud(웹 클라이언트 ID)·nonce 를 확인한다 (admin/accounts.mjs /api/auth/google/native).
 */
class SpwSignIn(godot: Godot) : GodotPlugin(godot) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val done = SignalInfo("sign_in_done", String::class.java)
    private val failed = SignalInfo("sign_in_failed", String::class.java, String::class.java)

    override fun getPluginName() = "SpwSignIn"

    override fun getPluginSignals() = setOf(done, failed)

    @UsedByGodot
    fun signIn(webClientId: String, nonce: String) {
        val act = activity
        if (act == null || webClientId.isEmpty()) {
            emitSignal(failed.name, "error", "준비되지 않았어요")
            return
        }
        val cm = CredentialManager.create(act)
        scope.launch {
            try {
                // 1) 아래에서 올라오는 계정 선택 창 (이 기기의 모든 Google 계정)
                val sheet = GetGoogleIdOption.Builder()
                    .setFilterByAuthorizedAccounts(false)
                    .setServerClientId(webClientId)
                    .setAutoSelectEnabled(false)
                    .setNonce(nonce)
                    .build()
                val result = try {
                    cm.getCredential(act, GetCredentialRequest.Builder().addCredentialOption(sheet).build())
                } catch (e: NoCredentialException) {
                    // 2) 창을 띄울 수 없으면 "Google로 로그인" 대화 상자 (계정 추가도 가능)
                    val button = GetSignInWithGoogleOption.Builder(webClientId).setNonce(nonce).build()
                    cm.getCredential(act, GetCredentialRequest.Builder().addCredentialOption(button).build())
                }
                val c = result.credential
                if (c is CustomCredential && c.type == GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL) {
                    emitSignal(done.name, GoogleIdTokenCredential.createFrom(c.data).idToken)
                } else {
                    emitSignal(failed.name, "error", "Google 로그인 정보가 아니에요")
                }
            } catch (e: GetCredentialCancellationException) {
                emitSignal(failed.name, "cancel", "로그인을 취소했어요")
            } catch (e: NoCredentialException) {
                emitSignal(failed.name, "no_account", e.message ?: "쓸 수 있는 Google 계정이 없어요")
            } catch (e: GetCredentialException) {
                emitSignal(failed.name, "error", "${e.type}: ${e.message}")
            } catch (e: Exception) {
                emitSignal(failed.name, "error", e.message ?: "알 수 없는 오류")
            }
        }
    }
}
