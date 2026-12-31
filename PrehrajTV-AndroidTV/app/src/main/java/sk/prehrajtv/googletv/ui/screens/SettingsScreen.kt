package sk.prehrajtv.googletv.ui.screens

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import sk.prehrajtv.googletv.core.persistence.PersistenceStore
import sk.prehrajtv.googletv.core.prehrajto.PrehrajToService
import sk.prehrajtv.googletv.models.AccountProfile
import sk.prehrajtv.googletv.ui.components.*

@Composable
fun SettingsScreen(
    prehrajTo: PrehrajToService,
    persistence: PersistenceStore,
    profile: AccountProfile?,
    onProfileChanged: (AccountProfile?) -> Unit,
    onToast: (String) -> Unit
) {
    val scope = rememberCoroutineScope()
    var prefs by remember { mutableStateOf(persistence.loadPreferences()) }
    var showLoginForm by remember { mutableStateOf(false) }
    var showCookieForm by remember { mutableStateOf(false) }
    var emailInput by remember { mutableStateOf("") }
    var passwordInput by remember { mutableStateOf("") }
    var cookieInput by remember { mutableStateOf("") }
    var isBusy by remember { mutableStateOf(false) }

    fun updatePrefs(transform: (sk.prehrajtv.googletv.models.UserPreferences) -> sk.prehrajtv.googletv.models.UserPreferences) {
        prefs = transform(prefs)
        persistence.savePreferences(prefs)
    }

    LazyColumn(
        modifier = Modifier
            .fillMaxSize()
            .padding(top = 84.dp, start = 48.dp, end = 48.dp),
        contentPadding = PaddingValues(bottom = 48.dp),
        verticalArrangement = Arrangement.spacedBy(20.dp)
    ) {
        item {
            Text("Nastavenia", color = Color.White, fontSize = 30.sp, fontWeight = FontWeight.ExtraBold)
        }

        // Prehraj.to Premium Account Card
        item {
            val isPremium = profile?.isPremium == true
            Surface(
                shape = RoundedCornerShape(20.dp),
                color = if (isPremium) TVTheme.VipGold.copy(alpha = 0.12f) else TVTheme.GlassSurface,
                border = BorderStroke(1.5.dp, if (isPremium) TVTheme.VipGold.copy(alpha = 0.55f) else TVTheme.SpecularBorder),
                modifier = Modifier.fillMaxWidth()
            ) {
                Column(modifier = Modifier.padding(24.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        Text("Prehraj.to účet", color = Color.White, fontSize = 22.sp, fontWeight = FontWeight.Bold)
                        SmallBadge(
                            text = profile?.tierLabel ?: "Neprihlásený",
                            fg = if (isPremium) Color.Black else Color.White,
                            bg = if (isPremium) TVTheme.VipGold else Color.White.copy(alpha = 0.14f)
                        )
                    }

                    if (profile != null) {
                        Text(profile.email ?: profile.username, color = Color.White, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
                        val meta = listOfNotNull(
                            profile.expiresAtText?.let { "Platnosť do: $it" },
                            profile.remainingCreditText?.let { "Kredit / Dáta: $it" }
                        ).joinToString("  •  ")
                        if (meta.isNotEmpty()) Text(meta, color = TVTheme.TextSecondary, fontSize = 14.sp)

                        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            TVActionButton(if (isBusy) "Overujem…" else "↻ Obnoviť stav účtu", isPrimary = true, enabled = !isBusy) {
                                scope.launch {
                                    isBusy = true
                                    runCatching { prehrajTo.fetchAccountStatus() }
                                        .onSuccess { onProfileChanged(it); onToast("Stav účtu aktualizovaný.") }
                                        .onFailure { onToast(it.message ?: "Chyba overenia") }
                                    isBusy = false
                                }
                            }
                            TVActionButton("🔑 Zadať session cookie") { showCookieForm = !showCookieForm; showLoginForm = false }
                            TVActionButton("Odhlásiť sa") {
                                scope.launch {
                                    prehrajTo.logout()
                                    onProfileChanged(null)
                                    onToast("Účet bol odhlásený.")
                                }
                            }
                        }
                    } else {
                        Text("Pripojte svoj Prehraj.to Premium účet pre plnú rýchlosť bez obmedzení.", color = TVTheme.TextSecondary, fontSize = 15.sp)
                        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            TVActionButton("★ Pripojiť Premium účet", isPrimary = true) { showLoginForm = !showLoginForm; showCookieForm = false }
                            TVActionButton("🔑 Zadať session cookie") { showCookieForm = !showCookieForm; showLoginForm = false }
                        }
                    }

                    if (showLoginForm) {
                        Spacer(Modifier.height(6.dp))
                        OutlinedTextField(
                            value = emailInput,
                            onValueChange = { emailInput = it },
                            singleLine = true,
                            label = { Text("E-mail") },
                            colors = OutlinedTextFieldDefaults.colors(focusedTextColor = Color.White, unfocusedTextColor = Color.White),
                            modifier = Modifier.fillMaxWidth(0.6f)
                        )
                        OutlinedTextField(
                            value = passwordInput,
                            onValueChange = { passwordInput = it },
                            singleLine = true,
                            label = { Text("Heslo") },
                            visualTransformation = PasswordVisualTransformation(),
                            colors = OutlinedTextFieldDefaults.colors(focusedTextColor = Color.White, unfocusedTextColor = Color.White),
                            modifier = Modifier.fillMaxWidth(0.6f)
                        )
                        TVActionButton(if (isBusy) "Prihlasujem…" else "Prihlásiť sa", isPrimary = true, enabled = !isBusy) {
                            scope.launch {
                                isBusy = true
                                runCatching { prehrajTo.login(emailInput, passwordInput) }
                                    .onSuccess {
                                        passwordInput = ""
                                        showLoginForm = false
                                        onProfileChanged(it)
                                        onToast("Prihlásenie úspešné.")
                                    }
                                    .onFailure { onToast(it.message ?: "Neplatné prihlásenie") }
                                isBusy = false
                            }
                        }
                    }

                    if (showCookieForm) {
                        Spacer(Modifier.height(6.dp))
                        OutlinedTextField(
                            value = cookieInput,
                            onValueChange = { cookieInput = it },
                            singleLine = true,
                            label = { Text("PHPSESSID=...; ...") },
                            colors = OutlinedTextFieldDefaults.colors(focusedTextColor = Color.White, unfocusedTextColor = Color.White),
                            modifier = Modifier.fillMaxWidth(0.8f)
                        )
                        TVActionButton(if (isBusy) "Overujem…" else "Overiť a uložiť cookie", isPrimary = true, enabled = !isBusy) {
                            scope.launch {
                                isBusy = true
                                runCatching { prehrajTo.importSessionCookies(cookieInput) }
                                    .onSuccess {
                                        cookieInput = ""
                                        showCookieForm = false
                                        onProfileChanged(it)
                                        onToast("Session cookie bola overená.")
                                    }
                                    .onFailure { onToast(it.message ?: "Neplatná cookie") }
                                isBusy = false
                            }
                        }
                    }
                }
            }
        }

        // Playback Preferences
        item {
            Surface(
                shape = RoundedCornerShape(20.dp),
                color = TVTheme.GlassSurface,
                border = BorderStroke(1.dp, TVTheme.SpecularBorder),
                modifier = Modifier.fillMaxWidth()
            ) {
                Column(modifier = Modifier.padding(24.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                    Text("Prehrávanie a titulky", color = Color.White, fontSize = 20.sp, fontWeight = FontWeight.Bold)

                    Text("Predvolené rozlíšenie", color = TVTheme.TextSecondary, fontSize = 14.sp)
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        listOf("auto" to "Auto / Najvyššia", "4k" to "4K UHD", "1080p" to "1080p", "720p" to "720p").forEach { (k, lbl) ->
                            TVFilterPill(lbl, prefs.preferredResolution == k) { updatePrefs { it.copy(preferredResolution = k) } }
                        }
                    }

                    Text("Predvolený jazyk zvuku", color = TVTheme.TextSecondary, fontSize = 14.sp)
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        listOf("sk" to "Slovenčina (SK)", "cz" to "Čeština (CZ)", "en" to "Angličtina (EN)").forEach { (k, lbl) ->
                            TVFilterPill(lbl, prefs.preferredAudioLanguage == k) { updatePrefs { it.copy(preferredAudioLanguage = k) } }
                        }
                    }

                    Text("Veľkosť písma titulkov", color = TVTheme.TextSecondary, fontSize = 14.sp)
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        listOf(20, 26, 32, 38).forEach { sz ->
                            TVFilterPill("${sz} sp", prefs.subtitleFontSizeSp == sz) { updatePrefs { it.copy(subtitleFontSizeSp = sz) } }
                        }
                    }

                    Text("Farba titulkov", color = TVTheme.TextSecondary, fontSize = 14.sp)
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        listOf("white" to "Biela", "yellow" to "Žltá", "cyan" to "Azúrová").forEach { (k, lbl) ->
                            TVFilterPill(lbl, prefs.subtitleColor == k) { updatePrefs { it.copy(subtitleColor = k) } }
                        }
                    }
                }
            }
        }
    }
}
