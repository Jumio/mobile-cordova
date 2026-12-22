//
//  JumioMobileSDK.swift
//
//  Copyright © 2021 Jumio Corporation All rights reserved.
//

import Cordova
import Jumio
import UIKit

@objc(JumioMobileSDK)
class JumioMobileSDK: CDVPlugin, JumioPreloaderDelegate {
    fileprivate var jumio: Jumio.SDK?
    fileprivate var jumioVC: Jumio.ViewController?
    fileprivate var callbackId: String?

    override func pluginInitialize() {
        super.pluginInitialize()
        registerLegacyClassName()
    }

    private func registerLegacyClassName() {
        guard let bundleName = Bundle.main.infoDictionary?["CFBundleName"] as? String else { return }
        let legacyName = "\(bundleName).JumioMobileSDK"
        guard NSClassFromString(legacyName) == nil,
              let placeholder = objc_allocateClassPair(NSObject.self, legacyName, 0) else { return }
        objc_registerClassPair(placeholder)
    }

    @objc(initialize:) func initialize(_ command: CDVInvokedUrlCommand) {
        guard let callbackId = command.callbackId else {
            print("Error: No callbackId provided by Cordova.")
            return
        }

        guard let token = command.argument(at: 0) as? String, !token.isEmpty else {
            let pluginResult = CDVPluginResult(status: CDVCommandStatus.error, messageAs: "Missing required parameters one-time session authorization token.")
            commandDelegate.send(pluginResult, callbackId: callbackId)
            return
        }

        guard let dataCenterString = command.argument(at: 1) as? String,
              let validDataCenter = getJumioDataCenter(dataCenterString) else {

            let pluginResult = CDVPluginResult(status: CDVCommandStatus.error, messageAs: "Invalid Datacenter value.")
            commandDelegate.send(pluginResult, callbackId: callbackId)
            return
        }

        jumio = Jumio.SDK()
        jumio?.defaultUIDelegate = self
        jumio?.token = token
        jumio?.dataCenter = validDataCenter
        jumio?.setResourcesBundle(Bundle.main)

        let pluginResult = CDVPluginResult(status: CDVCommandStatus.ok)
        commandDelegate.send(pluginResult, callbackId: callbackId)
    }

    @objc(start:) func start(_ command: CDVInvokedUrlCommand) {
        callbackId = command.callbackId

        guard let jumio = jumio else { return }
        jumio.startDefaultUI()

        // Check if customization argument is added
        if let customizations = command.argument(at: 0) as? [String: Any?] {
            let customTheme = customizeSDKColors(customizations: customizations)
            jumio.customize(theme: customTheme)
        }

        jumioVC = try? jumio.viewController()

        guard let jumioVC = jumioVC else { return }

        jumioVC.modalPresentationStyle = .fullScreen

        DispatchQueue.main.async {
            self.viewController.present(jumioVC, animated: true)
        }
    }

    /// Cordova posts `CDVPluginHandleOpenURLNotification` for every URL that opens the app.
    override func handleOpenURL(_ notification: Notification) {
        guard let url = notification.object as? URL else { return }
        _ = Jumio.SDK.handleDeeplinkURL(url)
    }

    @objc(setPreloaderFinishedBlock:) func setPreloaderFinishedBlock(_ command: CDVInvokedUrlCommand) {
        callbackId = command.callbackId

        Jumio.Preloader.shared.delegate = self
    }

    @objc(preloadIfNeeded:) func preloadIfNeeded(_ command: CDVInvokedUrlCommand) {
        Jumio.Preloader.shared.preloadIfNeeded()
    }

    func jumio(finished: Jumio.Preloader) {
        guard let savedCallbackId = self.callbackId else {
            print("Error: No saved callbackId found to return the result to Cordova.")
            return
        }

        let pluginResult = CDVPluginResult(status: CDVCommandStatus.ok, messageAs: [] )
        commandDelegate.send(pluginResult, callbackId: savedCallbackId)
    }

    private func getIDResult(idResult: Jumio.IDResult) -> [String: Any] {
        let result: [String: Any?] = [
            "selectedCountry": idResult.country,
            "selectedDocumentType": idResult.idType,
            "selectedDocumentSubType": idResult.idSubType,
            "idNumber": idResult.documentNumber,
            "personalNumber": idResult.personalNumber,
            "issuingDate": idResult.issuingDate,
            "expiryDate": idResult.expiryDate,
            "issuingCountry": idResult.issuingCountry,
            "firstName": idResult.firstName,
            "lastName": idResult.lastName,
            "gender": idResult.gender,
            "nationality": idResult.nationality,
            "dateOfBirth": idResult.dateOfBirth,
            "addressLine": idResult.address,
            "city": idResult.city,
            "subdivision": idResult.subdivision,
            "postCode": idResult.postalCode,
            "placeOfBirth": idResult.placeOfBirth,
            "mrzLine1": idResult.mrzLine1,
            "mrzLine2": idResult.mrzLine2,
            "mrzLine3": idResult.mrzLine3,
        ]

        return result.compactMapValues { $0 }
    }

    private func getFaceResult(faceResult: Jumio.FaceResult) -> [String: Any] {
        let result: [String: Any?] = [
            "passed": (faceResult.passed ?? false) ? "true" : "false",
        ]

        return result.compactMapValues { $0 }
    }

    private func getJumioDataCenter(_ dataCenter: String) -> Jumio.DataCenter? {
        switch dataCenter.lowercased() {
        case "eu":
            return .EU
        case "sg":
            return .SG
        case "us":
            return .US
        default:
            return nil
        }
    }
}

extension JumioMobileSDK: Jumio.DefaultUIDelegate {
    func jumio(sdk: Jumio.SDK, finished result: Jumio.Result) {
        jumioVC?.dismiss(animated: true) { [weak self] in
            guard let weakself = self else { return }

            weakself.jumioVC = nil
            weakself.jumio = nil

            weakself.handleResult(jumioResult: result)
        }
    }

    private func handleResult(jumioResult: Jumio.Result) {
        let accountId = jumioResult.accountId
        let workflowId = jumioResult.workflowExecutionId
        let authenticationResult = jumioResult.isSuccess
        let credentialInfos = jumioResult.credentialInfos

        if authenticationResult == true {
            var body: [String: Any?] = [
                "accountId": accountId,
                "workflowId": workflowId,
            ]
            var credentialArray = [[String: Any?]]()

            credentialInfos.forEach { credentialInfo in
                var eventResultMap: [String: Any?] = [
                    "credentialId": credentialInfo.id,
                    "credentialCategory": "\(credentialInfo.category)",
                ]

                if credentialInfo.category == .id, let idResult = jumioResult.getIDResult(of: credentialInfo) {
                    eventResultMap = eventResultMap.merging(getIDResult(idResult: idResult), uniquingKeysWith: { first, _ in first })
                } else if credentialInfo.category == .face, let faceResult = jumioResult.getFaceResult(of: credentialInfo) {
                    eventResultMap = eventResultMap.merging(getFaceResult(faceResult: faceResult), uniquingKeysWith: { first, _ in first })
                }

                credentialArray.append(eventResultMap.compactMapValues { $0 })
            }
            body["credentials"] = credentialArray

            sendScanResult(body: body.compactMapValues { $0 })
        } else {
            guard let error = jumioResult.error else { return }
            let errorMessage = error.message
            let errorCode = error.code

            let body: [String: Any?] = [
                "errorCode": errorCode,
                "errorMessage": errorMessage,
            ]

            sendScanErrorMessage(body: body)
        }
    }

    private func sendErrorMessage(errorMessage: String) {
        guard let savedCallbackId = self.callbackId else {
            print("Error: No saved callbackId found to return the result to Cordova.")
            return
        }

        let result = ["errorMessage": errorMessage]
        let pluginResult = CDVPluginResult(status: CDVCommandStatus.error, messageAs: result)
        commandDelegate.send(pluginResult, callbackId: savedCallbackId)
    }

    private func sendScanErrorMessage(body: [String: Any?]) {
        guard let savedCallbackId = self.callbackId else {
            print("Error: No saved callbackId found to return the result to Cordova.")
            return
        }

        let pluginResult = CDVPluginResult(status: CDVCommandStatus.error, messageAs: body as [AnyHashable: Any])
        commandDelegate.send(pluginResult, callbackId: savedCallbackId)
    }

    private func sendScanResult(body: [String: Any?]) {
        guard let savedCallbackId = self.callbackId else {
            print("Error: No saved callbackId found to return the result to Cordova.")
            return
        }

        let pluginResult = CDVPluginResult(status: CDVCommandStatus.ok, messageAs: body as [AnyHashable: Any])
        commandDelegate.send(pluginResult, callbackId: savedCallbackId)
    }
}

extension JumioMobileSDK {
    func customizeSDKColors(customizations: [String: Any?]) -> Jumio.Theme {
        var customTheme = Jumio.Theme()

        // Face
        if let facePrimary = customizations["facePrimary"] as? [String: String?], let light = facePrimary["light"] as? String, let dark = facePrimary["dark"] as? String {
            customTheme.face.primary = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let facePrimary = customizations["facePrimary"] as? String {
            customTheme.face.primary = Jumio.Theme.Value(UIColor(hexString: facePrimary))
        }

        if let faceSecondary = customizations["faceSecondary"] as? [String: String?], let light = faceSecondary["light"] as? String, let dark = faceSecondary["dark"] as? String {
            customTheme.face.secondary = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let faceSecondary = customizations["faceSecondary"] as? String {
            customTheme.face.secondary = Jumio.Theme.Value(UIColor(hexString: faceSecondary))
        }

        if let faceOutline = customizations["faceOutline"] as? [String: String?], let light = faceOutline["light"] as? String, let dark = faceOutline["dark"] as? String {
            customTheme.face.outline = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let faceOutline = customizations["faceOutline"] as? String {
            customTheme.face.outline = Jumio.Theme.Value(UIColor(hexString: faceOutline))
        }

        // ScanHelp
        if let faceAnimationForeground = customizations["faceAnimationForeground"] as? [String: String?], let light = faceAnimationForeground["light"] as? String, let dark = faceAnimationForeground["dark"] as? String {
            customTheme.scanHelp.faceAnimationForeground = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let faceAnimationForeground = customizations["faceAnimationForeground"] as? String {
            customTheme.scanHelp.faceAnimationForeground = Jumio.Theme.Value(UIColor(hexString: faceAnimationForeground))
        }

        // Primary & Secondry Buttons
        if let primaryButtonBackground = customizations["primaryButtonBackground"] as? [String: String?], let light = primaryButtonBackground["light"] as? String, let dark = primaryButtonBackground["dark"] as? String {
            customTheme.primaryButton.background = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let primaryButtonBackground = customizations["primaryButtonBackground"] as? String {
            customTheme.primaryButton.background = Jumio.Theme.Value(UIColor(hexString: primaryButtonBackground))
        }

        if let primaryButtonBackgroundPressed = customizations["primaryButtonBackgroundPressed"] as? [String: String?], let light = primaryButtonBackgroundPressed["light"] as? String, let dark = primaryButtonBackgroundPressed["dark"] as? String {
            customTheme.primaryButton.backgroundPressed = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let primaryButtonBackgroundPressed = customizations["primaryButtonBackgroundPressed"] as? String {
            customTheme.primaryButton.backgroundPressed = Jumio.Theme.Value(UIColor(hexString: primaryButtonBackgroundPressed))
        }

        if let primaryButtonBackgroundDisabled = customizations["primaryButtonBackgroundDisabled"] as? [String: String?], let light = primaryButtonBackgroundDisabled["light"] as? String, let dark = primaryButtonBackgroundDisabled["dark"] as? String {
            customTheme.primaryButton.backgroundDisabled = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let primaryButtonBackgroundDisabled = customizations["primaryButtonBackgroundDisabled"] as? String {
            customTheme.primaryButton.backgroundDisabled = Jumio.Theme.Value(UIColor(hexString: primaryButtonBackgroundDisabled))
        }

        if let primaryButtonForeground = customizations["primaryButtonForeground"] as? [String: String?], let light = primaryButtonForeground["light"] as? String, let dark = primaryButtonForeground["dark"] as? String {
            customTheme.primaryButton.foreground = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let primaryButtonForeground = customizations["primaryButtonForeground"] as? String {
            customTheme.primaryButton.foreground = Jumio.Theme.Value(UIColor(hexString: primaryButtonForeground))
        }

        if let primaryButtonForegroundPressed = customizations["primaryButtonForegroundPressed"] as? [String: String?], let light = primaryButtonForegroundPressed["light"] as? String, let dark = primaryButtonForegroundPressed["dark"] as? String {
            customTheme.primaryButton.foregroundPressed = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let primaryButtonForegroundPressed = customizations["primaryButtonForegroundPressed"] as? String {
            customTheme.primaryButton.foregroundPressed = Jumio.Theme.Value(UIColor(hexString: primaryButtonForegroundPressed))
        }

        if let primaryButtonForegroundDisabled = customizations["primaryButtonForegroundDisabled"] as? [String: String?], let light = primaryButtonForegroundDisabled["light"] as? String, let dark = primaryButtonForegroundDisabled["dark"] as? String {
            customTheme.primaryButton.foregroundDisabled = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let primaryButtonForegroundDisabled = customizations["primaryButtonForegroundDisabled"] as? String {
            customTheme.primaryButton.foregroundDisabled = Jumio.Theme.Value(UIColor(hexString: primaryButtonForegroundDisabled))
        }

        if let primaryButtonOutline = customizations["primaryButtonOutline"] as? [String: String?], let light = primaryButtonOutline["light"] as? String, let dark = primaryButtonOutline["dark"] as? String {
            customTheme.primaryButton.outline = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let primaryButtonOutline = customizations["primaryButtonOutline"] as? String {
            customTheme.primaryButton.outline = Jumio.Theme.Value(UIColor(hexString: primaryButtonOutline))
        }

        if let secondaryButtonBackground = customizations["secondaryButtonBackground"] as? [String: String?], let light = secondaryButtonBackground["light"] as? String, let dark = secondaryButtonBackground["dark"] as? String {
            customTheme.secondaryButton.background = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let secondaryButtonBackground = customizations["secondaryButtonBackground"] as? String {
            customTheme.secondaryButton.background = Jumio.Theme.Value(UIColor(hexString: secondaryButtonBackground))
        }

        if let secondaryButtonBackgroundPressed = customizations["secondaryButtonBackgroundPressed"] as? [String: String?], let light = secondaryButtonBackgroundPressed["light"] as? String, let dark = secondaryButtonBackgroundPressed["dark"] as? String {
            customTheme.secondaryButton.backgroundPressed = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let secondaryButtonBackgroundPressed = customizations["secondaryButtonBackgroundPressed"] as? String {
            customTheme.secondaryButton.backgroundPressed = Jumio.Theme.Value(UIColor(hexString: secondaryButtonBackgroundPressed))
        }

        if let secondaryButtonBackgroundDisabled = customizations["secondaryButtonBackgroundDisabled"] as? [String: String?], let light = secondaryButtonBackgroundDisabled["light"] as? String, let dark = secondaryButtonBackgroundDisabled["dark"] as? String {
            customTheme.secondaryButton.backgroundDisabled = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let secondaryButtonBackgroundDisabled = customizations["secondaryButtonBackgroundDisabled"] as? String {
            customTheme.secondaryButton.backgroundDisabled = Jumio.Theme.Value(UIColor(hexString: secondaryButtonBackgroundDisabled))
        }

        if let secondaryButtonForeground = customizations["secondaryButtonForeground"] as? [String: String?], let light = secondaryButtonForeground["light"] as? String, let dark = secondaryButtonForeground["dark"] as? String {
            customTheme.secondaryButton.foreground = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let secondaryButtonForeground = customizations["secondaryButtonForeground"] as? String {
            customTheme.secondaryButton.foreground = Jumio.Theme.Value(UIColor(hexString: secondaryButtonForeground))
        }

        if let secondaryButtonForegroundPressed = customizations["secondaryButtonForegroundPressed"] as? [String: String?], let light = secondaryButtonForegroundPressed["light"] as? String, let dark = secondaryButtonForegroundPressed["dark"] as? String {
            customTheme.secondaryButton.foregroundPressed = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let secondaryButtonForegroundPressed = customizations["secondaryButtonForegroundPressed"] as? String {
            customTheme.secondaryButton.foregroundPressed = Jumio.Theme.Value(UIColor(hexString: secondaryButtonForegroundPressed))
        }

        if let secondaryButtonForegroundDisabled = customizations["secondaryButtonForegroundDisabled"] as? [String: String?], let light = secondaryButtonForegroundDisabled["light"] as? String, let dark = secondaryButtonForegroundDisabled["dark"] as? String {
            customTheme.secondaryButton.foregroundDisabled = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let secondaryButtonForegroundDisabled = customizations["secondaryButtonForegroundDisabled"] as? String {
            customTheme.secondaryButton.foregroundDisabled = Jumio.Theme.Value(UIColor(hexString: secondaryButtonForegroundDisabled))
        }

        if let secondaryButtonOutline = customizations["secondaryButtonOutline"] as? [String: String?], let light = secondaryButtonOutline["light"] as? String, let dark = secondaryButtonOutline["dark"] as? String {
            customTheme.secondaryButton.outline = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let secondaryButtonOutline = customizations["secondaryButtonOutline"] as? String {
            customTheme.secondaryButton.outline = Jumio.Theme.Value(UIColor(hexString: secondaryButtonOutline))
        }

        // Bubble, Circle and Selection Icon
        if let bubbleBackground = customizations["bubbleBackground"] as? [String: String?], let light = bubbleBackground["light"] as? String, let dark = bubbleBackground["dark"] as? String {
            customTheme.bubble.background = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let bubbleBackground = customizations["bubbleBackground"] as? String {
            customTheme.bubble.background = Jumio.Theme.Value(UIColor(hexString: bubbleBackground))
        }

        if let bubbleForeground = customizations["bubbleForeground"] as? [String: String?], let light = bubbleForeground["light"] as? String, let dark = bubbleForeground["dark"] as? String {
            customTheme.bubble.foreground = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let bubbleForeground = customizations["bubbleForeground"] as? String {
            customTheme.bubble.foreground = Jumio.Theme.Value(UIColor(hexString: bubbleForeground))
        }

        if let bubbleBackgroundSelected = customizations["bubbleBackgroundSelected"] as? [String: String?], let light = bubbleBackgroundSelected["light"] as? String, let dark = bubbleBackgroundSelected["dark"] as? String {
            customTheme.bubble.backgroundSelected = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let bubbleBackgroundSelected = customizations["bubbleBackgroundSelected"] as? String {
            customTheme.bubble.backgroundSelected = Jumio.Theme.Value(UIColor(hexString: bubbleBackgroundSelected))
        }

        if let bubbleOutline = customizations["bubbleOutline"] as? [String: String?], let light = bubbleOutline["light"] as? String, let dark = bubbleOutline["dark"] as? String {
            customTheme.bubble.outline = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let bubbleOutline = customizations["bubbleOutline"] as? String {
            customTheme.bubble.outline = Jumio.Theme.Value(UIColor(hexString: bubbleOutline))
        }

        // Loading, Error
        if let loadingCirclePlain = customizations["loadingCirclePlain"] as? [String: String?], let light = loadingCirclePlain["light"] as? String, let dark = loadingCirclePlain["dark"] as? String {
            customTheme.loading.circlePlain = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let loadingCirclePlain = customizations["loadingCirclePlain"] as? String {
            customTheme.loading.circlePlain = Jumio.Theme.Value(UIColor(hexString: loadingCirclePlain))
        }

        if let loadingCircleGradientStart = customizations["loadingCircleGradientStart"] as? [String: String?], let light = loadingCircleGradientStart["light"] as? String, let dark = loadingCircleGradientStart["dark"] as? String {
            customTheme.loading.loadingCircleGradientStart = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let loadingCircleGradientStart = customizations["loadingCircleGradientStart"] as? String {
            customTheme.loading.loadingCircleGradientStart = Jumio.Theme.Value(UIColor(hexString: loadingCircleGradientStart))
        }

        if let loadingCircleGradientEnd = customizations["loadingCircleGradientEnd"] as? [String: String?], let light = loadingCircleGradientEnd["light"] as? String, let dark = loadingCircleGradientEnd["dark"] as? String {
            customTheme.loading.loadingCircleGradientEnd = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let loadingCircleGradientEnd = customizations["loadingCircleGradientEnd"] as? String {
            customTheme.loading.loadingCircleGradientEnd = Jumio.Theme.Value(UIColor(hexString: loadingCircleGradientEnd))
        }

        if let loadingErrorCircleGradientStart = customizations["loadingErrorCircleGradientStart"] as? [String: String?], let light = loadingErrorCircleGradientStart["light"] as? String, let dark = loadingErrorCircleGradientStart["dark"] as? String {
            customTheme.loading.errorCircleGradientStart = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let loadingErrorCircleGradientStart = customizations["loadingErrorCircleGradientStart"] as? String {
            customTheme.loading.errorCircleGradientStart = Jumio.Theme.Value(UIColor(hexString: loadingErrorCircleGradientStart))
        }

        if let loadingErrorCircleGradientEnd = customizations["loadingErrorCircleGradientEnd"] as? [String: String?], let light = loadingErrorCircleGradientEnd["light"] as? String, let dark = loadingErrorCircleGradientEnd["dark"] as? String {
            customTheme.loading.errorCircleGradientEnd = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let loadingErrorCircleGradientEnd = customizations["loadingErrorCircleGradientEnd"] as? String {
            customTheme.loading.errorCircleGradientEnd = Jumio.Theme.Value(UIColor(hexString: loadingErrorCircleGradientEnd))
        }

        if let loadingCircleIcon = customizations["loadingCircleIcon"] as? [String: String?], let light = loadingCircleIcon["light"] as? String, let dark = loadingCircleIcon["dark"] as? String {
            customTheme.loading.circleIcon = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let loadingCircleIcon = customizations["loadingCircleIcon"] as? String {
            customTheme.loading.circleIcon = Jumio.Theme.Value(UIColor(hexString: loadingCircleIcon))
        }

        // Scan Overlay
        if let scanOverlay = customizations["scanOverlay"] as? [String: String?], let light = scanOverlay["light"] as? String, let dark = scanOverlay["dark"] as? String {
            customTheme.scanOverlay.scanOverlay = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let scanOverlay = customizations["scanOverlay"] as? String {
            customTheme.scanOverlay.scanOverlay = Jumio.Theme.Value(UIColor(hexString: scanOverlay))
        }

        if let scanOverlayBackground = customizations["scanOverlayBackground"] as? [String: String?], let light = scanOverlayBackground["light"] as? String, let dark = scanOverlayBackground["dark"] as? String {
            customTheme.scanOverlay.scanBackground = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let scanOverlayBackground = customizations["scanOverlayBackground"] as? String {
            customTheme.scanOverlay.scanBackground = Jumio.Theme.Value(UIColor(hexString: scanOverlayBackground))
        }

        if let scanOverlayLivenessStroke = customizations["scanOverlayLivenessStroke"] as? [String: String?], let light = scanOverlayLivenessStroke["light"] as? String, let dark = scanOverlayLivenessStroke["dark"] as? String {
            customTheme.scanOverlay.livenessStroke = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let scanOverlayLivenessStroke = customizations["scanOverlayLivenessStroke"] as? String {
            customTheme.scanOverlay.livenessStroke = Jumio.Theme.Value(UIColor(hexString: scanOverlayLivenessStroke))
        }

        if let scanOverlayLivenessStrokeAnimation = customizations["scanOverlayLivenessStrokeAnimation"] as? [String: String?], let light = scanOverlayLivenessStrokeAnimation["light"] as? String, let dark = scanOverlayLivenessStrokeAnimation["dark"] as? String {
            customTheme.scanOverlay.livenessStrokeAnimation = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let scanOverlayLivenessStrokeAnimation = customizations["scanOverlayLivenessStrokeAnimation"] as? String {
            customTheme.scanOverlay.livenessStrokeAnimation = Jumio.Theme.Value(UIColor(hexString: scanOverlayLivenessStrokeAnimation))
        }

        if let scanOverlayLivenessStrokeAnimationCompleted = customizations["scanOverlayLivenessStrokeAnimationCompleted"] as? [String: String?], let light = scanOverlayLivenessStrokeAnimationCompleted["light"] as? String, let dark = scanOverlayLivenessStrokeAnimationCompleted["dark"] as? String {
            customTheme.scanOverlay.livenessStrokeAnimationCompleted = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let scanOverlayLivenessStrokeAnimationCompleted = customizations["scanOverlayLivenessStrokeAnimationCompleted"] as? String {
            customTheme.scanOverlay.livenessStrokeAnimationCompleted = Jumio.Theme.Value(UIColor(hexString: scanOverlayLivenessStrokeAnimationCompleted))
        }

        // NFC
        if let nfcPassportCover = customizations["nfcPassportCover"] as? [String: String?], let light = nfcPassportCover["light"] as? String, let dark = nfcPassportCover["dark"] as? String {
            customTheme.nfc.passportCover = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let nfcPassportCover = customizations["nfcPassportCover"] as? String {
            customTheme.nfc.passportCover = Jumio.Theme.Value(UIColor(hexString: nfcPassportCover))
        }

        if let nfcPassportPageDark = customizations["nfcPassportPageDark"] as? [String: String?], let light = nfcPassportPageDark["light"] as? String, let dark = nfcPassportPageDark["dark"] as? String {
            customTheme.nfc.passportPageDark = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let nfcPassportPageDark = customizations["nfcPassportPageDark"] as? String {
            customTheme.nfc.passportPageDark = Jumio.Theme.Value(UIColor(hexString: nfcPassportPageDark))
        }

        if let nfcPassportPageLight = customizations["nfcPassportPageLight"] as? [String: String?], let light = nfcPassportPageLight["light"] as? String, let dark = nfcPassportPageLight["dark"] as? String {
            customTheme.nfc.passportPageLight = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let nfcPassportPageLight = customizations["nfcPassportPageLight"] as? String {
            customTheme.nfc.passportPageLight = Jumio.Theme.Value(UIColor(hexString: nfcPassportPageLight))
        }

        if let nfcPassportForeground = customizations["nfcPassportForeground"] as? [String: String?], let light = nfcPassportForeground["light"] as? String, let dark = nfcPassportForeground["dark"] as? String {
            customTheme.nfc.passportForeground = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let nfcPassportForeground = customizations["nfcPassportForeground"] as? String {
            customTheme.nfc.passportForeground = Jumio.Theme.Value(UIColor(hexString: nfcPassportForeground))
        }

        if let nfcPhoneCover = customizations["nfcPhoneCover"] as? [String: String?], let light = nfcPhoneCover["light"] as? String, let dark = nfcPhoneCover["dark"] as? String {
            customTheme.nfc.phoneCover = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let nfcPhoneCover = customizations["nfcPhoneCover"] as? String {
            customTheme.nfc.phoneCover = Jumio.Theme.Value(UIColor(hexString: nfcPhoneCover))
        }

        if let nfcPhoneScreen = customizations["nfcPhoneScreen"] as? [String: String?], let light = nfcPhoneScreen["light"] as? String, let dark = nfcPhoneScreen["dark"] as? String {
            customTheme.nfc.phoneScreen = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let nfcPhoneScreen = customizations["nfcPhoneScreen"] as? String {
            customTheme.nfc.phoneScreen = Jumio.Theme.Value(UIColor(hexString: nfcPhoneScreen))
        }

        if let nfcChipPrimary = customizations["nfcChipPrimary"] as? [String: String?], let light = nfcChipPrimary["light"] as? String, let dark = nfcChipPrimary["dark"] as? String {
            customTheme.nfc.chipPrimary = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let nfcChipPrimary = customizations["nfcChipPrimary"] as? String {
            customTheme.nfc.chipPrimary = Jumio.Theme.Value(UIColor(hexString: nfcChipPrimary))
        }

        if let nfcChipSecondary = customizations["nfcChipSecondary"] as? [String: String?], let light = nfcChipSecondary["light"] as? String, let dark = nfcChipSecondary["dark"] as? String {
            customTheme.nfc.chipSecondary = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let nfcChipSecondary = customizations["nfcChipSecondary"] as? String {
            customTheme.nfc.chipSecondary = Jumio.Theme.Value(UIColor(hexString: nfcChipSecondary))
        }

        if let nfcChipGlow = customizations["nfcChipGlow"] as? [String: String?], let light = nfcChipGlow["light"] as? String, let dark = nfcChipGlow["dark"] as? String {
            customTheme.nfc.chipGlow = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let nfcChipGlow = customizations["nfcChipGlow"] as? String {
            customTheme.nfc.chipGlow = Jumio.Theme.Value(UIColor(hexString: nfcChipGlow))
        }

        if let nfcPulse = customizations["nfcPulse"] as? [String: String?], let light = nfcPulse["light"] as? String, let dark = nfcPulse["dark"] as? String {
            customTheme.nfc.pulse = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let nfcPulse = customizations["nfcPulse"] as? String {
            customTheme.nfc.pulse = Jumio.Theme.Value(UIColor(hexString: nfcPulse))
        }

        // ScanView
        if let scanViewTooltipForeground = customizations["scanViewTooltipForeground"] as? [String: String?], let light = scanViewTooltipForeground["light"] as? String, let dark = scanViewTooltipForeground["dark"] as? String {
            customTheme.scanView.tooltipForeground = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let scanViewTooltipForeground = customizations["scanViewTooltipForeground"] as? String {
            customTheme.scanView.tooltipForeground = Jumio.Theme.Value(UIColor(hexString: scanViewTooltipForeground))
        }

        if let scanViewTooltipBackground = customizations["scanViewTooltipBackground"] as? [String: String?], let light = scanViewTooltipBackground["light"] as? String, let dark = scanViewTooltipBackground["dark"] as? String {
            customTheme.scanView.tooltipBackground = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let scanViewTooltipBackground = customizations["scanViewTooltipBackground"] as? String {
            customTheme.scanView.tooltipBackground = Jumio.Theme.Value(UIColor(hexString: scanViewTooltipBackground))
        }

        if let scanViewForeground = customizations["scanViewForeground"] as? [String: String?], let light = scanViewForeground["light"] as? String, let dark = scanViewForeground["dark"] as? String {
            customTheme.scanView.foreground = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let scanViewForeground = customizations["scanViewForeground"] as? String {
            customTheme.scanView.foreground = Jumio.Theme.Value(UIColor(hexString: scanViewForeground))
        }

        if let scanViewShutter = customizations["scanViewShutter"] as? [String: String?], let light = scanViewShutter["light"] as? String, let dark = scanViewShutter["dark"] as? String {
            customTheme.scanView.shutter = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let scanViewShutter = customizations["scanViewShutter"] as? String {
            customTheme.scanView.shutter = Jumio.Theme.Value(UIColor(hexString: scanViewShutter))
        }

        if let scanViewLoadingbarForeground = customizations["scanViewLoadingbarForeground"] as? [String: String?], let light = scanViewLoadingbarForeground["light"] as? String, let dark = scanViewLoadingbarForeground["dark"] as? String {
            customTheme.scanView.loadingbarForeground = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let scanViewLoadingbarForeground = customizations["scanViewLoadingbarForeground"] as? String {
            customTheme.scanView.loadingbarForeground = Jumio.Theme.Value(UIColor(hexString: scanViewLoadingbarForeground))
        }

        if let scanViewLoadingbarBackground = customizations["scanViewLoadingbarBackground"] as? [String: String?], let light = scanViewLoadingbarBackground["light"] as? String, let dark = scanViewLoadingbarBackground["dark"] as? String {
            customTheme.scanView.loadingbarBackground = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let scanViewLoadingbarBackground = customizations["scanViewLoadingbarBackground"] as? String {
            customTheme.scanView.loadingbarBackground = Jumio.Theme.Value(UIColor(hexString: scanViewLoadingbarBackground))
        }

        // Search Bubble
        if let searchBubbleBackground = customizations["searchBubbleBackground"] as? [String: String?], let light = searchBubbleBackground["light"] as? String, let dark = searchBubbleBackground["dark"] as? String {
            customTheme.searchBubble.background = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let searchBubbleBackground = customizations["searchBubbleBackground"] as? String {
            customTheme.searchBubble.background = Jumio.Theme.Value(UIColor(hexString: searchBubbleBackground))
        }

        if let searchBubbleForeground = customizations["searchBubbleForeground"] as? [String: String?], let light = searchBubbleForeground["light"] as? String, let dark = searchBubbleForeground["dark"] as? String {
            customTheme.searchBubble.foreground = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let searchBubbleForeground = customizations["searchBubbleForeground"] as? String {
            customTheme.searchBubble.foreground = Jumio.Theme.Value(UIColor(hexString: searchBubbleForeground))
        }

        if let searchBubbleOutline = customizations["searchBubbleOutline"] as? [String: String?], let light = searchBubbleOutline["light"] as? String, let dark = searchBubbleOutline["dark"] as? String {
            customTheme.searchBubble.outline = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let searchBubbleOutline = customizations["searchBubbleOutline"] as? String {
            customTheme.searchBubble.outline = Jumio.Theme.Value(UIColor(hexString: searchBubbleOutline))
        }

        // Confirmation
        if let confirmationImageBackground = customizations["confirmationImageBackground"] as? [String: String?], let light = confirmationImageBackground["light"] as? String, let dark = confirmationImageBackground["dark"] as? String {
            customTheme.confirmation.imageBackground = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let confirmationImageBackground = customizations["confirmationImageBackground"] as? String {
            customTheme.confirmation.imageBackground = Jumio.Theme.Value(UIColor(hexString: confirmationImageBackground))
        }

        if let confirmationImageBackgroundBorder = customizations["confirmationImageBackgroundBorder"] as? [String: String?], let light = confirmationImageBackgroundBorder["light"] as? String, let dark = confirmationImageBackgroundBorder["dark"] as? String {
            customTheme.confirmation.imageBackgroundBorder = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let confirmationImageBackgroundBorder = customizations["confirmationImageBackgroundBorder"] as? String {
            customTheme.confirmation.imageBackgroundBorder = Jumio.Theme.Value(UIColor(hexString: confirmationImageBackgroundBorder))
        }

        if let confirmationIndicatorActive = customizations["confirmationIndicatorActive"] as? [String: String?], let light = confirmationIndicatorActive["light"] as? String, let dark = confirmationIndicatorActive["dark"] as? String {
            customTheme.confirmation.indicatorActive = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let confirmationIndicatorActive = customizations["confirmationIndicatorActive"] as? String {
            customTheme.confirmation.indicatorActive = Jumio.Theme.Value(UIColor(hexString: confirmationIndicatorActive))
        }

        if let confirmationIndicatorDefault = customizations["confirmationIndicatorDefault"] as? [String: String?], let light = confirmationIndicatorDefault["light"] as? String, let dark = confirmationIndicatorDefault["dark"] as? String {
            customTheme.confirmation.indicatorDefault = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let confirmationIndicatorDefault = customizations["confirmationIndicatorDefault"] as? String {
            customTheme.confirmation.indicatorDefault = Jumio.Theme.Value(UIColor(hexString: confirmationIndicatorDefault))
        }

        if let confirmationImageBorder = customizations["confirmationImageBorder"] as? [String: String?], let light = confirmationImageBorder["light"] as? String, let dark = confirmationImageBorder["dark"] as? String {
            customTheme.confirmation.imageBorder = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let confirmationImageBorder = customizations["confirmationImageBorder"] as? String {
            customTheme.confirmation.imageBorder = Jumio.Theme.Value(UIColor(hexString: confirmationImageBorder))
        }

        // Global
        if let background = customizations["background"] as? [String: String?], let light = background["light"] as? String, let dark = background["dark"] as? String {
            customTheme.background = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let background = customizations["background"] as? String {
            customTheme.background = Jumio.Theme.Value(UIColor(hexString: background))
        }

        if let navigationIconColor = customizations["navigationIconColor"] as? [String: String?], let light = navigationIconColor["light"] as? String, let dark = navigationIconColor["dark"] as? String {
            customTheme.navigationIconColor = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let navigationIconColor = customizations["navigationIconColor"] as? String {
            customTheme.navigationIconColor = Jumio.Theme.Value(UIColor(hexString: navigationIconColor))
        }

        if let textForegroundColor = customizations["textForegroundColor"] as? [String: String?], let light = textForegroundColor["light"] as? String, let dark = textForegroundColor["dark"] as? String {
            customTheme.textForegroundColor = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let textForegroundColor = customizations["textForegroundColor"] as? String {
            customTheme.textForegroundColor = Jumio.Theme.Value(UIColor(hexString: textForegroundColor))
        }

        if let primaryColor = customizations["primaryColor"] as? [String: String?], let light = primaryColor["light"] as? String, let dark = primaryColor["dark"] as? String {
            customTheme.primaryColor = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let primaryColor = customizations["primaryColor"] as? String {
            customTheme.primaryColor = Jumio.Theme.Value(UIColor(hexString: primaryColor))
        }

        if let selectionIconForeground = customizations["selectionIconForeground"] as? [String: String?], let light = selectionIconForeground["light"] as? String, let dark = selectionIconForeground["dark"] as? String {
            customTheme.selectionIconForeground = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let selectionIconForeground = customizations["selectionIconForeground"] as? String {
            customTheme.selectionIconForeground = Jumio.Theme.Value(UIColor(hexString: selectionIconForeground))
        }

        // Faster Verification
        if let fasterVerificationBackCardBackground = customizations["fasterVerificationBackCardBackground"] as? [String: String?], let light = fasterVerificationBackCardBackground["light"] as? String, let dark = fasterVerificationBackCardBackground["dark"] as? String {
            customTheme.fasterVerification.backCardBackground = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let fasterVerificationBackCardBackground = customizations["fasterVerificationBackCardBackground"] as? String {
            customTheme.fasterVerification.backCardBackground = Jumio.Theme.Value(UIColor(hexString: fasterVerificationBackCardBackground))
        }

        if let fasterVerificationBackCardOutline = customizations["fasterVerificationBackCardOutline"] as? [String: String?], let light = fasterVerificationBackCardOutline["light"] as? String, let dark = fasterVerificationBackCardOutline["dark"] as? String {
            customTheme.fasterVerification.backCardOutline = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let fasterVerificationBackCardOutline = customizations["fasterVerificationBackCardOutline"] as? String {
            customTheme.fasterVerification.backCardOutline = Jumio.Theme.Value(UIColor(hexString: fasterVerificationBackCardOutline))
        }

        if let fasterVerificationBackCardAvatar = customizations["fasterVerificationBackCardAvatar"] as? [String: String?], let light = fasterVerificationBackCardAvatar["light"] as? String, let dark = fasterVerificationBackCardAvatar["dark"] as? String {
            customTheme.fasterVerification.backCardAvatar = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let fasterVerificationBackCardAvatar = customizations["fasterVerificationBackCardAvatar"] as? String {
            customTheme.fasterVerification.backCardAvatar = Jumio.Theme.Value(UIColor(hexString: fasterVerificationBackCardAvatar))
        }

        if let fasterVerificationBackCardDetailLine = customizations["fasterVerificationBackCardDetailLine"] as? [String: String?], let light = fasterVerificationBackCardDetailLine["light"] as? String, let dark = fasterVerificationBackCardDetailLine["dark"] as? String {
            customTheme.fasterVerification.backCardDetailLine = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let fasterVerificationBackCardDetailLine = customizations["fasterVerificationBackCardDetailLine"] as? String {
            customTheme.fasterVerification.backCardDetailLine = Jumio.Theme.Value(UIColor(hexString: fasterVerificationBackCardDetailLine))
        }

        if let fasterVerificationFrontCardBackground = customizations["fasterVerificationFrontCardBackground"] as? [String: String?], let light = fasterVerificationFrontCardBackground["light"] as? String, let dark = fasterVerificationFrontCardBackground["dark"] as? String {
            customTheme.fasterVerification.frontCardBackground = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let fasterVerificationFrontCardBackground = customizations["fasterVerificationFrontCardBackground"] as? String {
            customTheme.fasterVerification.frontCardBackground = Jumio.Theme.Value(UIColor(hexString: fasterVerificationFrontCardBackground))
        }

        if let fasterVerificationFrontCardOutline = customizations["fasterVerificationFrontCardOutline"] as? [String: String?], let light = fasterVerificationFrontCardOutline["light"] as? String, let dark = fasterVerificationFrontCardOutline["dark"] as? String {
            customTheme.fasterVerification.frontCardOutline = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let fasterVerificationFrontCardOutline = customizations["fasterVerificationFrontCardOutline"] as? String {
            customTheme.fasterVerification.frontCardOutline = Jumio.Theme.Value(UIColor(hexString: fasterVerificationFrontCardOutline))
        }

        if let fasterVerificationFrontCardPhotoBackground = customizations["fasterVerificationFrontCardPhotoBackground"] as? [String: String?], let light = fasterVerificationFrontCardPhotoBackground["light"] as? String, let dark = fasterVerificationFrontCardPhotoBackground["dark"] as? String {
            customTheme.fasterVerification.frontCardPhotoBackground = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let fasterVerificationFrontCardPhotoBackground = customizations["fasterVerificationFrontCardPhotoBackground"] as? String {
            customTheme.fasterVerification.frontCardPhotoBackground = Jumio.Theme.Value(UIColor(hexString: fasterVerificationFrontCardPhotoBackground))
        }

        if let fasterVerificationFrontCardPhotoAvatar = customizations["fasterVerificationFrontCardPhotoAvatar"] as? [String: String?], let light = fasterVerificationFrontCardPhotoAvatar["light"] as? String, let dark = fasterVerificationFrontCardPhotoAvatar["dark"] as? String {
            customTheme.fasterVerification.frontCardPhotoAvatar = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let fasterVerificationFrontCardPhotoAvatar = customizations["fasterVerificationFrontCardPhotoAvatar"] as? String {
            customTheme.fasterVerification.frontCardPhotoAvatar = Jumio.Theme.Value(UIColor(hexString: fasterVerificationFrontCardPhotoAvatar))
        }

        if let fasterVerificationFrontCardDetailLine = customizations["fasterVerificationFrontCardDetailLine"] as? [String: String?], let light = fasterVerificationFrontCardDetailLine["light"] as? String, let dark = fasterVerificationFrontCardDetailLine["dark"] as? String {
            customTheme.fasterVerification.frontCardDetailLine = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let fasterVerificationFrontCardDetailLine = customizations["fasterVerificationFrontCardDetailLine"] as? String {
            customTheme.fasterVerification.frontCardDetailLine = Jumio.Theme.Value(UIColor(hexString: fasterVerificationFrontCardDetailLine))
        }

        if let fasterVerificationVerifiedAccent = customizations["fasterVerificationVerifiedAccent"] as? [String: String?], let light = fasterVerificationVerifiedAccent["light"] as? String, let dark = fasterVerificationVerifiedAccent["dark"] as? String {
            customTheme.fasterVerification.verifiedAccent = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let fasterVerificationVerifiedAccent = customizations["fasterVerificationVerifiedAccent"] as? String {
            customTheme.fasterVerification.verifiedAccent = Jumio.Theme.Value(UIColor(hexString: fasterVerificationVerifiedAccent))
        }

        if let fasterVerificationVerifiedBadgeBackground = customizations["fasterVerificationVerifiedBadgeBackground"] as? [String: String?], let light = fasterVerificationVerifiedBadgeBackground["light"] as? String, let dark = fasterVerificationVerifiedBadgeBackground["dark"] as? String {
            customTheme.fasterVerification.verifiedBadgeBackground = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let fasterVerificationVerifiedBadgeBackground = customizations["fasterVerificationVerifiedBadgeBackground"] as? String {
            customTheme.fasterVerification.verifiedBadgeBackground = Jumio.Theme.Value(UIColor(hexString: fasterVerificationVerifiedBadgeBackground))
        }

        // TermOfUse
        if let termsOfUseForeground = customizations["termsOfUseForeground"] as? [String: String?], let light = termsOfUseForeground["light"] as? String, let dark = termsOfUseForeground["dark"] as? String {
            customTheme.termsOfUseForeground = Jumio.Theme.Value(light: UIColor(hexString: light), dark: UIColor(hexString: dark))
        } else if let termsOfUseForeground = customizations["termsOfUseForeground"] as? String {
            customTheme.termsOfUseForeground = Jumio.Theme.Value(UIColor(hexString: termsOfUseForeground))
        }
        return customTheme
    }
}

extension UIColor {
    convenience init(hexString: String) {
        let hex = hexString.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int = UInt64()
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3: // RGB (12-bit)
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6: // RGB (24-bit)
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8: // ARGB (32-bit)
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: CGFloat(a) / 255)
    }
}
