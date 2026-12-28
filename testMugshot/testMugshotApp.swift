//
//  testMugshotApp.swift
//  testMugshot
//
//  Created by Joseph Rosso on 11/14/25.
//

import SwiftUI
import UIKit

@main
struct testMugshotApp: App {
    @UIApplicationDelegateAdaptor(MugshotNotificationAppDelegate.self) private var notificationDelegate
    @StateObject private var dataManager: DataManager
    
    init() {
        BatteryDiagnostics.start()
        PerformanceMonitor.mark("App init")
        let manager = DataManager.shared
        _ = NearbyCafeReminderCoordinator.shared
#if DEBUG
        try? SocialShareCheck.shared?.configure(ProcessInfo.processInfo.arguments)
        MugshotLaunchEnvironment.prepareDebugFailureHooks()
        _ = try? MugsyVectorReferenceExporter.exportIfRequested()
        if MugshotLaunchEnvironment.isUITesting {
            if MugshotLaunchEnvironment.savedAuditScenario != nil,
               MugshotLaunchEnvironment.isUITestingSignedOut {
                manager.prepareGuestSession()
            }
            manager.prepareUITestFixture(reset: MugshotLaunchEnvironment.shouldResetUITestState)
            // The standard UI fixture seeds a local user without a session.
            // A Home round trip needs the same guest workspace in composer,
            // Journal and make detail. Keep the existing UI test tab shell.
            // Keep the requested actor across a termination and relaunch, too.
            let guestWorkspace = ProcessInfo.processInfo.arguments.contains("--ui-testing-home-guest")
            if MugshotLaunchEnvironment.savedAuditScenario == nil,
               MugshotLaunchEnvironment.isUITestingSignedOut || guestWorkspace {
                manager.prepareGuestSession()
            }
        }
#endif
        _dataManager = StateObject(wrappedValue: manager)
        // Keep input text legible without painting an inner UIKit background
        // inside SwiftUI's own field surfaces.
        configureTextInputAppearance()
    }
    
    var body: some Scene {
        WindowGroup {
            MugshotRootView(dataManager: dataManager)
        }
    }
    
    private func configureTextInputAppearance() {
        // Configure UITextField appearance for light mode
        let textFieldAppearance = UITextField.appearance()
        textFieldAppearance.textColor = UIColor(Color.espressoBrown)
        
        // Configure UITextView appearance for light mode
        let textViewAppearance = UITextView.appearance()
        textViewAppearance.textColor = UIColor(Color.espressoBrown)
    }
}
