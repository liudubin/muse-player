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
    iPhone 17 Pro (04487FFD-F77F-4376-ADA2-C8C444A909F0) (Shutdown) 
    iPhone 17 Pro Max (87301251-DB3F-44DC-9821-6427A2A2DB90) (Shutdown) 
    iPhone Air (C498583A-243D-4648-BAFA-D12A6D269C84) (Shutdown) 
    iPhone 17 (C3264C78-CD07-4FF8-A030-61B600DD0F01) (Shutdown) 
    iPhone 16e (4C9BE871-7F26-4E9B-A796-E113372DC092) (Shutdown) 
    iPad Pro 13-inch (M5) (3C95AAB1-4ACA-4BFA-A8BE-35BB43FB4683) (Shutdown) 
    iPad Pro 11-inch (M5) (043F3644-5102-494A-A897-D3E446432DBA) (Shutdown) 
    iPad mini (A17 Pro) (263C793A-6B2B-425D-9C7F-C88517BA2B05) (Shutdown) 
    iPad (A16) (FA49AEB5-16C9-4568-AAD8-9AA03B330D71) (Shutdown) 
    iPad Air 13-inch (M3) (5F275AC0-4828-4DCF-AF48-855C44215ADA) (Shutdown) 
    iPad Air 11-inch (M3) (7F91C059-C614-4CFC-AECB-F1124342CC03) (Shutdown) 
-- iOS 26.4 --
    iPhone 17 Pro (FE61C4DB-7440-4613-A51B-6AC55AECDDB9) (Shutdown) 
    iPhone 17 Pro Max (8074DAEB-414E-4DA5-A2E3-2C28394FE656) (Shutdown) 
    iPhone 17e (9A7091AB-29D2-4368-A8DD-19547C1E1BD9) (Shutdown) 
    iPhone Air (DD912123-670B-4429-926D-CFDEE09E5683) (Shutdown) 
    iPhone 17 (921B1E95-0D47-4899-B345-C38E20EC02B2) (Shutdown) 
    iPad Pro 13-inch (M5) (E0052F94-498F-4163-A55A-438ACD3E9DB1) (Shutdown) 
    iPad Pro 11-inch (M5) (424C43AF-653C-43CB-ABBF-0629C0A86D91) (Shutdown) 
    iPad mini (A17 Pro) (EA8D03DE-B36B-4B78-9217-74A60637B0D4) (Shutdown) 
    iPad Air 13-inch (M4) (BA9A999E-2E95-4260-89E6-F5D7D2B9E0BA) (Shutdown) 
    iPad Air 11-inch (M4) (A925DA89-82D8-4A47-8CF3-9E67753F4262) (Shutdown) 
    iPad (A16) (8FE71A12-0A60-460D-A513-89F15FA75714) (Shutdown) 
-- iOS 26.5 --
    iPhone 17 Pro (8670E6AF-5319-4748-8377-A0562972F623) (Shutdown) 
    iPhone 17 Pro Max (53F06185-FD9D-4901-B900-E241B9D45EB6) (Shutdown) 
    iPhone 17e (D549B314-B6F9-409C-96DA-7AB35CD691EC) (Shutdown) 
    iPhone Air (FE492FA2-F2FC-4F9E-8CE6-718CA3FCF76F) (Shutdown) 
    iPhone 17 (C231B9E7-0AAD-424B-AE62-E5FDB90E8C57) (Shutdown) 
    iPad Pro 13-inch (M5) (F754BFB7-815D-4761-8044-930E28C68D71) (Shutdown) 
    iPad Pro 11-inch (M5) (EC361ABE-55A8-4DB5-ABC2-ECA9423CC4D6) (Shutdown) 
    iPad mini (A17 Pro) (6EA69F07-A251-492F-8BB5-78044D3A9174) (Shutdown) 
    iPad Air 13-inch (M4) (C31C3271-C52E-403F-8C71-FF47C509F3D6) (Shutdown) 
    iPad Air 11-inch (M4) (1A4B6AAF-F2FF-4094-A6D5-1EB17E44CCFD) (Shutdown) 
    iPad (A16) (4C133111-CA8D-47FF-B78F-6EA11B72BA1B) (Shutdown) 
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
