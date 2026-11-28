@file:OptIn(
    androidx.compose.material3.ExperimentalMaterial3Api::class,
    androidx.compose.foundation.layout.ExperimentalLayoutApi::class,
)

package com.dwellio.dwellio

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.window.DialogWindowProvider
import androidx.compose.ui.graphics.luminance
import androidx.core.view.WindowCompat
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.input.*
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.lifecycle.compose.collectAsStateWithLifecycle

@Composable
fun AccountEntry(account: AccountStore, compact: Boolean = false) {
    val state by account.state.collectAsStateWithLifecycle()
    var open by remember { mutableStateOf(false) }
    var initial by remember { mutableStateOf("Log in") }
    Column(
        verticalArrangement = Arrangement.spacedBy(8.dp),
        modifier = Modifier.fillMaxWidth().padding(vertical = 8.dp),
    ) {
        if (state.session == null) {
            Text(
                if (compact) "Account & address" else "Find pieces for your part of the world",
                style =
                    if (compact) MaterialTheme.typography.titleMedium
                    else MaterialTheme.typography.titleLarge,
            )
            Text(
                "Save your country and address for regional recommendations. Rooms stay on this phone.",
                style = MaterialTheme.typography.bodyMedium,
            )
            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Button(
                    {
                        initial = "Create account"
                        open = true
                    },
                    Modifier.testTag("createAccount"),
                ) {
                    Text("Create account")
                }
                OutlinedButton(
                    {
                        initial = "Log in"
                        open = true
                    },
                    Modifier.testTag("login"),
                ) {
                    Text("Log in")
                }
            }
        } else {
            Text(
                state.profile?.displayName?.let { "Hello, $it" } ?: "Your account",
                style = MaterialTheme.typography.titleMedium,
            )
            Text(
                state.profile?.summary ?: "Add your country and address to personalize Discover.",
                style = MaterialTheme.typography.bodyMedium,
            )
            OutlinedButton(
                {
                    initial = "Log in"
                    open = true
                },
                Modifier.testTag("accountProfile"),
            ) {
                Icon(Icons.Default.PersonOutline, null, Modifier.size(18.dp))
                Spacer(Modifier.width(6.dp))
                Text("Account & address")
            }
        }
    }
    if (open)
        Dialog(
            onDismissRequest = { open = false },
            properties = DialogProperties(usePlatformDefaultWidth = false),
        ) {
            Surface(Modifier.fillMaxSize()) { AccountScreen(account, initial) { open = false } }
        }
}

@Composable
fun AccountScreen(account: AccountStore, initialMode: String = "Log in", onClose: () -> Unit) {
    val accountView=LocalView.current
    val darkSurface=MaterialTheme.colorScheme.surface.luminance()<0.5f
    SideEffect {
        val window=(accountView.parent as? DialogWindowProvider)?.window ?: accountView.context.accountActivity()?.window
        if(window!=null)WindowCompat.getInsetsController(window,accountView).apply {isAppearanceLightStatusBars=!darkSurface;isAppearanceLightNavigationBars=!darkSurface}
    }
    val state by account.state.collectAsStateWithLifecycle()
    var mode by remember { mutableStateOf(initialMode) }
    var name by remember { mutableStateOf("") }
    var email by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var code by remember { mutableStateOf("") }
    var showPassword by remember { mutableStateOf(false) }
    var editing by remember(state.session?.userId) { mutableStateOf(false) }
    var deleting by remember { mutableStateOf(false) }
    var signingOut by remember { mutableStateOf(false) }
    var previousUser by remember { mutableStateOf(state.session?.userId) }
    LaunchedEffect(state.session?.userId) {
        if (previousUser != null && state.session == null) {
            mode = "Log in"
            password = ""
            code = ""
        }
        previousUser = state.session?.userId
    }
    DisposableEffect(Unit) {
        onDispose {
            password = ""
            code = ""
        }
    }
    BackHandler {
        password = ""
        onClose()
    }
    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(if (state.session != null) "Account & address" else mode) },
                navigationIcon = {
                    IconButton({
                        password = ""
                        onClose()
                    }) {
                        Icon(Icons.Default.Close, "Close account")
                    }
                },
            )
        },
    ) { padding ->
        Column(
            Modifier.fillMaxSize()
                .padding(padding)
                .imePadding()
                .verticalScroll(rememberScrollState())
                .padding(20.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            if (state.busy) LinearProgressIndicator(Modifier.fillMaxWidth())
            state.error?.let {
                Text(
                    it,
                    color = MaterialTheme.colorScheme.error,
                    modifier = Modifier.testTag("accountError"),
                )
            }
            state.message?.let { Text(it, color = MaterialTheme.colorScheme.primary) }
            val session = state.session
            if (session == null) {
                Text(
                    if (mode == "Create account") "A place for your preferences"
                    else if (mode == "Verify email") "Check your inbox"
                    else if (mode == "Reset password") "Get back to your account"
                    else "Welcome back",
                    style = MaterialTheme.typography.headlineMedium,
                )
                Text(
                    "Your account saves your address. Photos, designs and conversations stay on this device.",
                )
                if (!account.configured)
                    Text(
                        "Accounts are not connected yet. You can keep using local rooms.",
                        color = MaterialTheme.colorScheme.error,
                    )
                if (mode == "Create account")
                    OutlinedTextField(
                        name,
                        { name = it.take(80) },
                        Modifier.fillMaxWidth().testTag("accountName"),
                        label = { Text("Name") },
                        singleLine = true,
                        enabled = !state.busy,
                    )
                OutlinedTextField(
                    email,
                    { email = it.take(254) },
                    Modifier.fillMaxWidth().testTag("accountEmail"),
                    label = { Text("Email") },
                    singleLine = true,
                    enabled = !state.busy,
                    keyboardOptions =
                        KeyboardOptions(
                            keyboardType = KeyboardType.Email,
                            autoCorrectEnabled = false,
                        ),
                )
                if (mode in listOf("Log in", "Create account", "Reset password")) {
                    OutlinedTextField(
                        password,
                        { password = it.take(128) },
                        Modifier.fillMaxWidth().testTag("accountPassword"),
                        label = {
                            Text(if (mode == "Reset password") "New password" else "Password")
                        },
                        singleLine = true,
                        enabled = !state.busy,
                        visualTransformation =
                            if (showPassword) VisualTransformation.None
                            else PasswordVisualTransformation(),
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                        trailingIcon = {
                            IconButton({ showPassword = !showPassword }) {
                                Icon(
                                    if (showPassword) Icons.Default.VisibilityOff
                                    else Icons.Default.Visibility,
                                    if (showPassword) "Hide password" else "Show password",
                                )
                            }
                        },
                    )
                    if (mode != "Log in")
                        Text(
                            "Use 8–128 characters. A longer, unique password is best.",
                            style = MaterialTheme.typography.bodySmall,
                        )
                }
                if (mode in listOf("Verify email", "Reset password")) {
                    Text(
                        if (mode == "Verify email")
                            "Enter the code in your verification email, or follow its confirmation link and return to Log in."
                        else "Request a reset code first, then enter it with your new password.",
                    )
                    OutlinedTextField(
                        code,
                        { code = it.filter(Char::isDigit).take(8) },
                        Modifier.fillMaxWidth().testTag("accountCode"),
                        label = { Text("Email code") },
                        singleLine = true,
                        keyboardOptions =
                            KeyboardOptions(keyboardType = KeyboardType.NumberPassword),
                        enabled = !state.busy,
                    )
                    TextButton(
                        { account.run({ resend(email, mode == "Reset password") }) },
                        enabled = !state.busy && account.configured,
                    ) {
                        Text(
                            if (mode == "Verify email") "Resend verification email"
                            else "Send reset code",
                        )
                    }
                }
                Button(
                    {
                        when (mode) {
                            "Create account" ->
                                account.run({
                                    val confirmation = signup(name, email, password)
                                    password = ""
                                    mode = if (confirmation) "Verify email" else "Log in"
                                })
                            "Verify email" ->
                                account.run({
                                    confirmEmail(email, code)
                                    code = ""
                                })
                            "Reset password" ->
                                account.run({
                                    resetPassword(email, code, password)
                                    password = ""
                                    code = ""
                                    mode = "Log in"
                                })
                            else ->
                                account.run({
                                    login(email, password)
                                    password = ""
                                })
                        }
                    },
                    Modifier.fillMaxWidth().testTag("submitAccount"),
                    enabled = !state.busy && account.configured,
                ) {
                    Text(
                        if (mode == "Verify email") "Verify email"
                        else if (mode == "Reset password") "Update password" else mode,
                    )
                }
                if (mode == "Log in") {
                    TextButton({
                        mode = "Create account"
                        password = ""
                        account.clearNotice()
                    }) {
                        Text("Create a new account")
                    }
                    TextButton({
                        mode = "Reset password"
                        password = ""
                        account.clearNotice()
                    }) {
                        Text("Forgot password?")
                    }
                    TextButton({
                        mode = "Verify email"
                        password = ""
                        account.clearNotice()
                    }) {
                        Text("Verify an existing signup")
                    }
                } else
                    TextButton({
                        mode = "Log in"
                        password = ""
                        code = ""
                        account.clearNotice()
                    }) {
                        Text("Back to log in")
                    }
                OutlinedButton(onClose, Modifier.fillMaxWidth()) {
                    Text("Continue with local rooms")
                }
            } else {
                Text(session.email, style = MaterialTheme.typography.titleMedium)
                val profile = state.profile
                if (editing || (profile == null && state.profileLoaded)) {
                    key(session.userId, profile) {
                        DeliveryAddressForm(
                            profile
                                ?: DeliveryProfile(
                                    id = session.userId,
                                    displayName = session.displayName,
                                ),
                            state.busy,
                            { editing = false },
                            { value -> account.run({ saveProfile(value) }, { editing = false }) },
                        )
                    }
                } else {
                    if (profile != null) {
                        Text(
                            "Your shopping address",
                            style = MaterialTheme.typography.headlineSmall,
                        )
                        Text(
                            listOf(
                                    profile.displayName,
                                    profile.addressLine1,
                                    profile.addressLine2,
                                    profile.summary,
                                )
                                .filter { it.isNotBlank() }
                                .joinToString("\n"),
                        )
                        OutlinedButton(
                            {
                                editing = true
                                account.clearNotice()
                            },
                            Modifier.fillMaxWidth(),
                        ) {
                            Text("Edit address")
                        }
                    } else Text("Your address hasn't loaded yet.")
                    OutlinedButton(
                        { account.refresh() },
                        Modifier.fillMaxWidth(),
                        enabled = !state.busy,
                    ) {
                        Text("Refresh account")
                    }
                }
                Text(
                    "Recommendations use your country and postal code. Full street addresses are saved to your account and are not sent to sellers or AI. Rooms stay on this device and remain available after logout.",
                    style = MaterialTheme.typography.bodySmall,
                )
                TextButton({ signingOut = true }, enabled = !state.busy) { Text("Log out") }
                TextButton({ deleting = true }, enabled = !state.busy) {
                    Text("Delete account", color = MaterialTheme.colorScheme.error)
                }
            }
        }
    }
    if (signingOut)
        AlertDialog(
            onDismissRequest = { signingOut = false },
            title = { Text("Log out on this phone?") },
            text = {
                Text(
                    "Your saved address and session will be cleared here. Local rooms will stay available.",
                )
            },
            confirmButton = {
                TextButton({
                    signingOut = false
                    account.run({ logout() })
                }) {
                    Text("Log out")
                }
            },
            dismissButton = { TextButton({ signingOut = false }) { Text("Cancel") } },
        )
    if (deleting) {
        var confirmation by remember { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = { deleting = false },
            title = { Text("Delete account and address?") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text(
                        "This permanently deletes your online account and saved address. Local room projects stay on this device.",
                    )
                    OutlinedTextField(
                        confirmation,
                        { confirmation = it.take(128) },
                        label = { Text("Current password") },
                        visualTransformation = PasswordVisualTransformation(),
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                    )
                }
            },
            confirmButton = {
                TextButton(
                    {
                        val secret = confirmation
                        confirmation = ""
                        deleting = false
                        account.run({ deleteAccount(secret) })
                    },
                    enabled = confirmation.isNotEmpty(),
                ) {
                    Text("Delete account")
                }
            },
            dismissButton = {
                TextButton({
                    confirmation = ""
                    deleting = false
                }) {
                    Text("Cancel")
                }
            },
        )
    }
}

@Composable
private fun DeliveryAddressForm(
    initial: DeliveryProfile,
    busy: Boolean,
    onCancel: () -> Unit,
    onSave: (DeliveryProfile) -> Unit,
) {
    var p by remember { mutableStateOf(initial) }
    var countries by remember { mutableStateOf(false) }
    Text("Where are you shopping?", style = MaterialTheme.typography.headlineSmall)
    Text(
        "Choose your country and add an address. Delivery coverage depends on seller data; checkout is the final confirmation.",
    )
    OutlinedTextField(
        p.displayName,
        { p = p.copy(displayName = it.take(80)) },
        Modifier.fillMaxWidth().testTag("profileName"),
        label = { Text("Name") },
        singleLine = true,
        enabled = !busy,
    )
    OutlinedButton(
        { countries = true },
        Modifier.fillMaxWidth().testTag("profileCountry"),
        enabled = !busy,
    ) {
        Text("Country: ${countryName(p.country)}")
    }
    OutlinedTextField(
        p.addressLine1,
        { p = p.copy(addressLine1 = it.take(160)) },
        Modifier.fillMaxWidth().testTag("addressLine1"),
        label = { Text("Street address") },
        singleLine = true,
        enabled = !busy,
    )
    OutlinedTextField(
        p.addressLine2,
        { p = p.copy(addressLine2 = it.take(160)) },
        Modifier.fillMaxWidth(),
        label = { Text("Apartment / address line 2 (optional)") },
        singleLine = true,
        enabled = !busy,
    )
    OutlinedTextField(
        p.city,
        { p = p.copy(city = it.take(100)) },
        Modifier.fillMaxWidth().testTag("addressCity"),
        label = { Text("City / town") },
        singleLine = true,
        enabled = !busy,
    )
    OutlinedTextField(
        p.region,
        { p = p.copy(region = it.take(100)) },
        Modifier.fillMaxWidth().testTag("addressRegion"),
        label = { Text("State / province / region") },
        singleLine = true,
        enabled = !busy,
    )
    OutlinedTextField(
        p.postalCode,
        { p = p.copy(postalCode = it.take(20)) },
        Modifier.fillMaxWidth().testTag("addressPostal"),
        label = {
            Text(
                if (p.country == "IN") "PIN code"
                else if (p.country == "US") "ZIP code" else "Postal code (if used)",
            )
        },
        singleLine = true,
        enabled = !busy,
        keyboardOptions =
            KeyboardOptions(
                capitalization = KeyboardCapitalization.Characters,
                autoCorrectEnabled = false,
            ),
    )
    if (p.country !in listOf("IN", "US"))
        Text(
            "You can save an address here. Our product catalog currently covers India and the United States.",
            style = MaterialTheme.typography.bodySmall,
        )
    Button({ onSave(p) }, Modifier.fillMaxWidth().testTag("saveAddress"), enabled = !busy) {
        Text("Save address")
    }
    if (initial.addressLine1.isNotBlank())
        TextButton(onCancel, enabled = !busy) { Text("Cancel address changes") }
    if (countries) {
        var query by remember { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = { countries = false },
            title = { Text("Choose country") },
            text = {
                Column {
                    OutlinedTextField(
                        query,
                        { query = it },
                        label = { Text("Search countries") },
                        singleLine = true,
                    )
                    LazyColumn(Modifier.heightIn(max = 360.dp)) {
                        items(
                            deliveryCountries.filter {
                                countryName(it).contains(query, true) || it.equals(query, true)
                            },
                            key = { it },
                        ) { country ->
                            TextButton(
                                {
                                    p =
                                        p.copy(
                                            country = country,
                                            postalCode =
                                                if (country == p.country) p.postalCode else "",
                                        )
                                    countries = false
                                },
                                Modifier.fillMaxWidth(),
                            ) {
                                Text(countryName(country))
                            }
                        }
                    }
                }
            },
            confirmButton = { TextButton({ countries = false }) { Text("Cancel") } },
        )
    }
}

private tailrec fun android.content.Context.accountActivity(): android.app.Activity? = when(this){is android.app.Activity->this;is android.content.ContextWrapper->baseContext.accountActivity();else->null}
