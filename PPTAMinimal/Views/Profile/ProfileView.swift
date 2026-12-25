//
//  ProfileView.swift
//  PPTAMinimal
//
//  Created by Jovy Zhou on 1/20/25.
//
import SwiftUI

struct ProfileView: View {
    @EnvironmentObject var viewModel: AuthViewModel
    @ObservedObject private var settingsMgr = UserSettingsManager.shared
    private var headerPart1: String
    private var headerPart2: String?
    private var subHeader: String
    
    init(headerPart1: String, headerPart2: String? = nil, subHeader: String) {
        self.headerPart1 = headerPart1
        self.headerPart2 = headerPart2
        self.subHeader = subHeader
    }

    /// My status as Peers see it: none while App Limits are off.
    private var myStatus: TraineeStatus {
        settingsMgr.userSettings.isTracking ? settingsMgr.userSettings.traineeStatus : .noStatus
    }

    private var settingsNeedAttention: Bool {
        !settingsMgr.userSettings.hasViableAppLimits || settingsMgr.userSettings.pressureLevel == .off
    }

    var body: some View {
        if let user = viewModel.currentUser {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 12) {
                    // Hide the Home/Friends tab bar for Settings and everything pushed deeper, so the
                    // only way back out is the back button (no jumping tabs mid-flow).
                    NavigationLink(destination: SettingsView().toolbar(.hidden, for: .tabBar)) {
                        InitialsProfilePicView(
                            name: user.name,
                            profilePicUrl: settingsMgr.userSettings.profileImageURL?.absoluteString,
                            size: 58
                        )
                        // My own status ring, the same colours as the Peer circles on Home (orange: hit
                        // my limit, red: locked, blue: extra time, green: all clear), so it shows on
                        // every tab. A thin line with a small gap around the picture. It's an overlay,
                        // so the picture keeps its size and the header layout doesn't move; the ring
                        // reaches 4pt past the picture's edge. Nothing when App Limits are off.
                        .overlay {
                            Circle()
                                .inset(by: -4)
                                .strokeBorder(myStatus.ringColor ?? .clear, lineWidth: 2)
                        }
                        .overlay(alignment: .bottomTrailing) {
                            if settingsNeedAttention {
                                Image(systemName: "exclamationmark.circle.fill")
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(Color(.systemBackground), .orange)
                                    .font(.system(size: 18, weight: .semibold))
                                    .background(Circle().fill(Color(.systemBackground)).padding(-2))
                            } else {
                                ZStack {
                                    Circle()
                                        .fill(Color.white)
                                        .frame(width: 20, height: 20)
                                    Image(systemName: "gearshape.fill")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(.gray)
                                }
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    
                    VStack(alignment: .leading, spacing: 6) {
                        let fullName = viewModel.currentUser?.name ?? "User"
                        let firstName = fullName.components(separatedBy: " ").first ?? fullName
                        let headerPart2ToShow = headerPart2?.isEmpty == false ? headerPart2! : firstName

                        // Welcome Message with Custom Font
                        (Text(headerPart1) +
                             Text("\(headerPart2ToShow)").font(.custom("BambiBold", size: 20)) +
                         (headerPart2?.isEmpty == false ? Text("") : Text("!").font(.system(size: 20, weight: .bold))))
                            .font(.custom("BambiBold", size: 18))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .layoutPriority(1)

                        Text(subHeader)
                                .font(.custom("SatoshiVariable-Bold_Light", size: 14))
                                .foregroundStyle(Color(.darkGray))                    }
                }

                // Longer Divider
                Rectangle()
                    .fill(Color(.systemGray4))
                    .frame(height: 1)
                    .frame(maxWidth: .infinity) // Extends the divider across the width
                    .padding(.horizontal, -16) // Extends slightly beyond normal padding
            }
            .padding(.horizontal, 24) // Keeps the main layout structured
        }
    }
}

// Allows for preview by disabling or replacing all the required iPhone-only functionality
struct ProfileView_Previews: PreviewProvider {
    static var previews: some View {
        let auth = AuthViewModel()
        auth.currentUser = User(
            id: "preview-user",
            name: "Preview Name",
            email: "preview@example.com"
        )
        
        return ProfileView(headerPart1: "At the ", headerPart2: nil, subHeader: "Gotta be a sweat bro")
            .environmentObject(auth)
    }
}
