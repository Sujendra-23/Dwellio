import SwiftUI

struct AccountEntry: View {
  @EnvironmentObject var account: AccountStore
  @State private var open = false
  @State private var mode = "Log in"
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      if let session = account.session {
        Text(account.profile?.displayName ?? session.displayName).font(.headline)
        Text(account.profile?.summary ?? "Add your country and address to personalize Discover.")
          .foregroundStyle(.secondary)
        Button("Account & address") { open = true }.buttonStyle(.bordered)
      } else {
        Text("Find pieces for your part of the world").font(.title3.weight(.semibold))
        Text(
          "Save your country and address for regional recommendations. Rooms stay on this device."
        ).foregroundStyle(.secondary)
        ViewThatFits(in: .horizontal) {
          HStack { actions }
          VStack(alignment: .leading) { actions }
        }
      }
    }.padding(.vertical, 8).sheet(isPresented: $open) { AccountView(initialMode: mode) }
  }
  private var actions: some View {
    Group {
      Button("Create account") {
        mode = "Create account"
        open = true
      }.buttonStyle(.borderedProminent).foregroundStyle(Color.dwellioOnAccent)
        .accessibilityIdentifier("createAccount")
      Button("Log in") {
        mode = "Log in"
        open = true
      }.buttonStyle(.bordered).accessibilityIdentifier("login")
    }
  }
}
struct AccountView: View {
  @EnvironmentObject var account: AccountStore
  @Environment(\.dismiss) var dismiss
  @State private var mode: String
  @State private var name = ""
  @State private var email = ""
  @State private var password = ""
  @State private var code = ""
  @State private var showPassword = false
  @State private var address = false
  @State private var logout = false
  @State private var deleting = false
  @State private var deletePassword = ""
  init(initialMode: String = "Log in") { _mode = State(initialValue: initialMode) }
  var body: some View {
    NavigationStack {
      Form {
        if account.busy { Section { ProgressView("Connecting…") } }
        if let error = account.error {
          Section { Text(error).foregroundStyle(.red).accessibilityIdentifier("accountError") }
        }
        if let message = account.message {
          Section { Text(message).foregroundStyle(Color.dwellio) }
        }
        if let session = account.session { profileContent(session) } else { authentication }
      }.navigationTitle(account.session == nil ? mode : "Account & address")
        .navigationBarTitleDisplayMode(.inline).toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("Close") {
              password = ""
              code = ""
              dismiss()
            }
          }
        }.controlSize(.large)
        .sheet(isPresented: $address) {
          if let s = account.session {
            DeliveryAddressView(
              initial: account.profile ?? DeliveryProfile(id: s.userId, displayName: s.displayName))
          }
        }
        .confirmationDialog(
          "Log out on this device?", isPresented: $logout, titleVisibility: .visible
        ) {
          Button("Log out") { account.run { try await account.logout() } }
          Button("Cancel", role: .cancel) {}
        } message: {
          Text(
            "Your saved address and session will be cleared here. Local rooms will stay available.")
        }
        .alert("Delete account and address?", isPresented: $deleting) {
          SecureField("Current password", text: $deletePassword)
          Button("Cancel", role: .cancel) { deletePassword = "" }
          Button("Delete account", role: .destructive) {
            let secret = deletePassword
            deletePassword = ""
            account.run { try await account.deleteAccount(secret) }
          }
        } message: {
          Text(
            "This permanently deletes your online account and saved address. Local room projects stay on this device."
          )
        }
        .onChange(of: account.session?.userId) {
          if $0 == nil {
            mode = "Log in"
            password = ""
            code = ""
          }
        }
        .onDisappear {
          password = ""
          code = ""
          deletePassword = ""
        }
    }
  }
  @ViewBuilder private func profileContent(_ s: AccountSession) -> some View {
    Section {
      Text(s.email).font(.headline).textSelection(.enabled)
      if let profile = account.profile {
        Text(profile.displayName).font(.title3.weight(.semibold))
        Text(
          [profile.addressLine1, profile.addressLine2, profile.summary].filter { !$0.isEmpty }
            .joined(separator: "\n"))
        Button("Edit address") { address = true }.accessibilityIdentifier("editAddress")
      } else {
        Text("Where are you shopping?").font(.title3.weight(.semibold))
        Text(
          account.profileLoaded
            ? "Add your country and address to personalize Discover."
            : "Your address hasn't loaded yet. Refresh before editing it."
        ).foregroundStyle(.secondary)
        if account.profileLoaded {
          Button("Add country & address") { address = true }.accessibilityIdentifier("addAddress")
        }
      }
      Button("Refresh account") { account.refresh() }.disabled(account.busy)
    }
    Section {
      Text(
        "Recommendations use your country and postal code. Full street addresses are saved to your account and are not sent to sellers or AI. Rooms stay on this device and remain available after logout."
      ).font(.footnote).foregroundStyle(.secondary)
      Button("Log out") { logout = true }.disabled(account.busy)
      Button("Delete account", role: .destructive) { deleting = true }.disabled(account.busy)
    }
  }
  private var authentication: some View {
    Group {
      Section {
        Text(
          mode == "Create account"
            ? "A place for your preferences"
            : mode == "Verify email"
              ? "Check your inbox"
              : mode == "Reset password" ? "Get back to your account" : "Welcome back"
        ).font(.title2.weight(.semibold))
        Text(
          "Your account saves your address. Photos, designs and conversations stay on this device."
        ).foregroundStyle(.secondary)
        if !account.configured {
          Text("Accounts are not connected yet. You can keep using local rooms.").foregroundStyle(
            .secondary)
        }
      }
      Section {
        if mode == "Create account" {
          TextField("Name", text: $name).textContentType(.name).accessibilityIdentifier(
            "accountName")
        }
        TextField("Email", text: $email).textContentType(.username).keyboardType(.emailAddress)
          .textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier(
            "accountEmail")
        if ["Log in", "Create account", "Reset password"].contains(mode) {
          Group {
            if showPassword {
              TextField(mode == "Reset password" ? "New password" : "Password", text: $password)
            } else {
              SecureField(mode == "Reset password" ? "New password" : "Password", text: $password)
            }
          }.textContentType(mode == "Log in" ? .password : .newPassword)
            .textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier(
              "accountPassword")
          Toggle("Show password", isOn: $showPassword)
          if mode != "Log in" {
            Text("Use 8–128 characters. A longer, unique password is best.").font(.footnote)
              .foregroundStyle(.secondary)
          }
        }
        if ["Verify email", "Reset password"].contains(mode) {
          Text(
            mode == "Verify email"
              ? "Enter the code in your verification email, or follow its confirmation link and return to Log in."
              : "Request a reset code first, then enter it with your new password."
          ).font(.footnote).foregroundStyle(.secondary)
          TextField("Email code", text: $code).textContentType(.oneTimeCode).keyboardType(
            .numberPad
          ).accessibilityIdentifier("accountCode")
          Button(mode == "Verify email" ? "Resend verification email" : "Send reset code") {
            account.run { try await account.resend(email, recovery: mode == "Reset password") }
          }.disabled(account.busy || !account.configured)
        }
      }.disabled(account.busy)
      Section {
        Button(mode == "Reset password" ? "Update password" : mode) { submit() }.buttonStyle(
          .borderedProminent
        ).foregroundStyle(Color.dwellioOnAccent).disabled(account.busy || !account.configured)
          .accessibilityIdentifier("submitAccount")
        if mode == "Log in" {
          Button("Create a new account") { change("Create account") }
          Button("Forgot password?") { change("Reset password") }
          Button("Verify an existing signup") { change("Verify email") }
        } else {
          Button("Back to log in") { change("Log in") }
        }
        Button("Continue with local rooms") { dismiss() }
      }
    }
  }
  private func change(_ next: String) {
    mode = next
    password = ""
    code = ""
    account.clearNotice()
  }
  private func submit() {
    account.run {
      switch mode {
      case "Create account":
        let confirmation = try await account.signup(name, email, password)
        password = ""
        mode = confirmation ? "Verify email" : "Log in"
      case "Verify email":
        try await account.confirmEmail(email, code)
        code = ""
      case "Reset password":
        try await account.resetPassword(email, code, password)
        password = ""
        code = ""
        mode = "Log in"
      default:
        try await account.login(email, password)
        password = ""
      }
    }
  }
}
struct DeliveryAddressView: View {
  @EnvironmentObject var account: AccountStore
  @Environment(\.dismiss) var dismiss
  @State private var profile: DeliveryProfile
  @State private var countries = false
  @State private var query = ""
  init(initial: DeliveryProfile) { _profile = State(initialValue: initial) }
  var body: some View {
    NavigationStack {
      Form {
        Section {
          Text("Where are you shopping?").font(.title2.weight(.semibold))
          Text(
            "Choose your country and add an address. Delivery coverage depends on seller data; checkout is the final confirmation."
          ).foregroundStyle(.secondary)
        }
        if let error = account.error { Section { Text(error).foregroundStyle(.red) } }
        Section {
          TextField("Name", text: $profile.displayName).textContentType(.name)
            .accessibilityIdentifier("profileName")
          Button {
            countries = true
          } label: {
            LabeledContent("Country", value: countryName(profile.country))
          }.accessibilityIdentifier("profileCountry")
          TextField("Street address", text: $profile.addressLine1).textContentType(
            .streetAddressLine1
          ).accessibilityIdentifier("addressLine1")
          TextField("Apartment / address line 2 (optional)", text: $profile.addressLine2)
            .textContentType(.streetAddressLine2)
          TextField("City / town", text: $profile.city).textContentType(.addressCity)
            .accessibilityIdentifier("addressCity")
          TextField("State / province / region", text: $profile.region).textContentType(
            .addressState
          ).accessibilityIdentifier("addressRegion")
          TextField(
            profile.country == "IN"
              ? "PIN code" : profile.country == "US" ? "ZIP code" : "Postal code (if used)",
            text: $profile.postalCode
          ).textContentType(.postalCode).textInputAutocapitalization(.characters)
            .autocorrectionDisabled().accessibilityIdentifier("addressPostal")
        }.disabled(account.busy)
        if !["IN", "US"].contains(profile.country) {
          Section {
            Text(
              "You can save an address here. Our product catalog currently covers India and the United States."
            ).foregroundStyle(.secondary)
          }
        }
        Section {
          Button(account.busy ? "Saving…" : "Save address") {
            account.run({ try await account.saveProfile(profile) }, onSuccess: { dismiss() })
          }.disabled(account.busy).accessibilityIdentifier("saveAddress")
          Text(
            "Your address is stored with your account. Recommendations use country and postal code; no full street address is sent to sellers or AI."
          ).font(.footnote).foregroundStyle(.secondary)
        }
      }.navigationTitle("Shopping address").navigationBarTitleDisplayMode(.inline).toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
      }
      .sheet(isPresented: $countries) {
        NavigationStack {
          List(
            deliveryCountries.filter {
              query.isEmpty || countryName($0).localizedCaseInsensitiveContains(query)
                || $0.localizedCaseInsensitiveCompare(query) == .orderedSame
            }, id: \.self
          ) { country in
            Button(countryName(country)) {
              if country != profile.country { profile.postalCode = "" }
              profile.country = country
              countries = false
            }
          }.searchable(text: $query, prompt: "Search countries").navigationTitle("Choose country")
            .toolbar {
              ToolbarItem(placement: .confirmationAction) { Button("Done") { countries = false } }
            }
        }
      }
    }
  }
}
