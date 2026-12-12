# CI 环境探测

runner：macos-latest（内容变化时才会更新本文件，生成时间见流水线日志）

## Xcode

```
Xcode 26.6
Build version 17F113
/Applications/Xcode_26.6.app/Contents/Developer
```

## exportOptions 可用键

```
Available keys for -exportOptionsPlist:

	destination : String

		Determines whether the app is exported locally or uploaded to Apple. Options are export or upload. The available options vary based on the selected distribution method. Defaults to export.

	distributionBundleIdentifier : String

		Reformat archive to focus on eligible target bundle identifier. Defaults to top level bundle identifier.

	embedOnDemandResourcesAssetPacksInBundle : Bool

		For non-App Store exports, if the app uses On Demand Resources and this is YES, asset packs are embedded in the app bundle so that the app can be tested without a server to host asset packs. Defaults to YES unless onDemandResourcesAssetPacksBaseURL is specified.

	generateAppStoreInformation : Bool

		For App Store exports, should Xcode generate App Store Information for uploading with iTMSTransporter? Defaults to NO.

	iCloudContainerEnvironment : String

		If the app is using CloudKit, this configures the "com.apple.developer.icloud-container-environment" entitlement. Available options vary depending on the type of provisioning profile used, but may include: Development and Production. If not specified, this defaults to Development when development signing or Production when distribution signing

	installerSigningCertificate : String

		For manual signing only. Provide a certificate name, SHA-1 hash, or automatic selector to use for signing. Automatic selectors allow Xcode to pick the newest installed certificate of a particular type. The available automatic selectors are "Developer ID Installer" and "Mac Installer Distribution". Defaults to an automatic certificate selector matching the current distribution method.

	manageAppVersionAndBuildNumber : Bool

		Should Xcode manage the app's build number when uploading to App Store Connect? Defaults to YES.

	manifest : Dictionary

		For non-App Store exports, users can download your app over the web by opening your distribution manifest file in a web browser. To generate a distribution manifest, the value of this key should be a dictionary with three sub-keys: appURL, displayImageURL, fullSizeImageURL. The additional sub-key assetPackManifestURL is required when using on-demand resources.

	method : String

		Describes how Xcode should export the archive. Available options: app-store-connect, release-testing, enterprise, debugging, developer-id, mac-application, and validation. The list of options varies based on the type of archive. Defaults to debugging. Additional options include app-store (deprecated: use app-store-connect), ad-hoc (deprecated: use release-testing), and development (deprecated: use debugging).

	onDemandResourcesAssetPacksBaseURL : String

		For non-App Store exports, if the app uses On Demand Resources and embedOnDemandResourcesAssetPacksInBundle isn't YES, this should be a base URL specifying where asset packs are going to be hosted. This configures the app to download asset packs from the specified URL.

	provisioningProfiles : Dictionary

		For manual signing only. Specify the provisioning profile to use for each executable in your app. Keys in this dictionary are either the bundle identifiers of executables or their paths relative to the Archive's Products directory; values are the provisioning profile name or UUID to use.

	signingCertificate : String

		For manual signing only. Provide a certificate name, SHA-1 hash, or automatic selector to use for signing. Automatic selectors allow Xcode to pick the newest installed certificate of a particular type. The available automatic selectors are "Apple Development", "Apple Distribution", "Developer ID Application", "iOS Developer", "iOS Distribution", "Mac App Distribution", and "Mac Developer". Defaults to an automatic certificate selector matching the current distribution method.

	signingStyle : String

		The signing style to use when re-signing the app for distribution. Options are manual or automatic. Apps that were automatically signed when archived default to automatic. Apps that were manually signed when archived default to manual. If your archive is manually signed and you choose to automatically sign when distributing, then Xcode will create provisioning profiles and managed cloud signing certificates as necessary, but will not register devices, register app IDs, or modify app ID settings.

	stripSwiftSymbols : Bool

		Should symbols be stripped from Swift libraries in your IPA? Defaults to YES.

	teamID : String

		The Developer team to use for this export. Defaults to the team used to build the archive.

	testFlightInternalTestingOnly : Bool

		When enabled, this build cannot be distributed via external TestFlight or the App Store. This is recommended for pull requests, development branches, and other builds that are not suitable for external distribution.

	thinning : String

		For non-App Store exports, should Xcode thin the package for one or more device variants? Available options: <none> (Xcode produces a non-thinned universal app), <thin-for-all-variants> (Xcode produces a universal app and all available thinned variants), or a model identifier for a specific device (e.g. "iPhone7,1"). Defaults to <none>.

	uploadSymbols : Bool

		For App Store exports, should the package include symbols? Defaults to YES.

```

## 可用模拟器（iPhone / iPad）

```
-- iOS 26.2 --
    iPhone 17 Pro (3A3833F0-9ECC-41F1-AACC-C86662581AFB) (Shutdown) 
    iPhone 17 Pro Max (261B5627-D05B-49B7-B58C-4721D84B9573) (Shutdown) 
    iPhone Air (2A9448AD-BAE0-4F70-A052-B0D6C22D55CD) (Shutdown) 
    iPhone 17 (363C65B2-A30C-46C7-ABF7-ED35C51822BA) (Shutdown) 
    iPhone 16e (F44E0745-27DF-4470-AF55-AD2ACEDB136E) (Shutdown) 
    iPad Pro 13-inch (M5) (6F1562FE-DE61-43B7-99BF-8F3D17BDC84E) (Shutdown) 
    iPad Pro 11-inch (M5) (21AF8653-4EC0-4629-8A4E-F573B09885B7) (Shutdown) 
    iPad mini (A17 Pro) (0E4257D5-23D5-4501-8C63-1F6B2AE06460) (Shutdown) 
    iPad (A16) (F57BA9A0-8FF6-48B4-93FC-F51161B3585E) (Shutdown) 
    iPad Air 13-inch (M3) (E7B889AA-1828-44DE-BBD7-F93B00843245) (Shutdown) 
    iPad Air 11-inch (M3) (ECAE9837-7CB2-4B78-AF2A-416867EF4293) (Shutdown) 
-- iOS 26.4 --
    iPhone 17 Pro (A697B9C3-3CC8-4939-A437-E57AAF0BA3D6) (Shutdown) 
    iPhone 17 Pro Max (85A84BE2-9C51-4DE9-804A-96A6268A2413) (Shutdown) 
    iPhone 17e (8EAA4A8F-2ABA-430F-A6E4-06781BB3DE75) (Shutdown) 
    iPhone Air (A2DE75B1-5621-4CC1-A2B2-D857DDD379E6) (Shutdown) 
    iPhone 17 (47240278-CA3B-4929-AE9D-D7A759437D64) (Shutdown) 
    iPad Pro 13-inch (M5) (2D40465C-228B-490D-B971-4BCE1530B378) (Shutdown) 
    iPad Pro 11-inch (M5) (EF035F48-FCE8-44FD-B01D-929268EC62EE) (Shutdown) 
    iPad mini (A17 Pro) (F6111147-5DC4-4394-A328-E58516C620B9) (Shutdown) 
    iPad Air 13-inch (M4) (255C9DA3-B8FC-48CD-A552-60732C39E8E5) (Shutdown) 
    iPad Air 11-inch (M4) (09BD1E35-B0C4-4BEB-A483-7266482EA286) (Shutdown) 
    iPad (A16) (2CCE2210-607B-49E1-ABE7-F521E41BFC73) (Shutdown) 
-- iOS 26.5 --
    iPhone 17 Pro (EDC6EEC2-B004-4673-96EA-C5EA1FF59B25) (Shutdown) 
    iPhone 17 Pro Max (F3A058CD-8CF0-4931-8843-878665A783D7) (Shutdown) 
    iPhone 17e (0E283D87-5481-47A6-BFFB-F060825BDF23) (Shutdown) 
    iPhone Air (CFF9FD38-50BA-4527-BB8C-320110FAA465) (Shutdown) 
    iPhone 17 (7A654C94-4A1D-4F23-8C91-662448C37039) (Shutdown) 
    iPad Pro 13-inch (M5) (766C11E0-B3A0-4752-A89C-13EB6F38825C) (Shutdown) 
    iPad Pro 11-inch (M5) (14D9462D-DC12-4135-8D00-0B33D2C4D804) (Shutdown) 
    iPad mini (A17 Pro) (2FE929A0-E39C-4CBC-8794-B446D5FAFBAE) (Shutdown) 
    iPad Air 13-inch (M4) (8E89B90D-0D5F-443E-B898-DD7BEE1CC4D8) (Shutdown) 
    iPad Air 11-inch (M4) (B83D03E8-F33D-4BDB-B527-D18A922AE4CA) (Shutdown) 
    iPad (A16) (E2C08F44-2D5D-4A9A-B5F7-3DAF6957D896) (Shutdown) 
-- tvOS 26.2 --
-- tvOS 26.4 --
-- tvOS 26.5 --
-- watchOS 26.2 --
-- watchOS 26.4 --
-- watchOS 26.5 --
-- visionOS 26.2 --
-- visionOS 26.4 --
-- visionOS 26.5 --
```

## 工具版本

```
swift-driver version: 1.148.6 Apple Swift version 6.3.3 (swiftlang-6.3.3.1.3 clang-2100.1.1.101)
Target: arm64-apple-macosx26.0
1.17.0
#######################################################################
rustc 1.100.1 (20ddd0171 2026-11-25)
Python 3.15.2
```
