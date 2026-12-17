#!/usr/bin/env python3
"""Regenerates Lumina.xcodeproj. Uses file-system-synchronized groups, so adding a
source file to a folder is enough; this only needs rerunning if targets change."""
import os
root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
P = os.path.join(root, "Lumina.xcodeproj")
os.makedirs(os.path.join(P, "xcshareddata/xcschemes"), exist_ok=True)
n = [0]
def uid():
    n[0] += 1
    return "1A%022X" % n[0]
objs = []
def add(body, i=None):
    i = i or uid(); objs.append(f"\t\t{i} = {{{body}}};"); return i
def settings(d):
    out = []
    for k, v in d.items():
        key = f'"{k}"' if "[" in k else k
        if isinstance(v, list): out.append(f"{key} = (" + " ".join(f'"{x}",' for x in v) + ");")
        else: out.append(f'{key} = "{v}";')
    return " ".join(out)
def configs(common, debug={}, release={}):
    a = add(f"isa = XCBuildConfiguration; name = Debug; buildSettings = {{{settings({**common, **debug})}}};")
    b = add(f"isa = XCBuildConfiguration; name = Release; buildSettings = {{{settings({**common, **release})}}};")
    return add(f"isa = XCConfigurationList; buildConfigurations = ({a}, {b}); defaultConfigurationName = Release;")

proj_id, app_id, wid_id, unit_id, ui_id = [uid() for _ in range(5)]
g = {k: add(f'isa = PBXFileSystemSynchronizedRootGroup; path = {k}; sourceTree = "<group>";')
     for k in ["Lumina", "Shared", "Widgets", "LuminaTests", "LuminaUITests"]}
prod = {
 "app": add('isa = PBXFileReference; explicitFileType = wrapper.application; path = Lumina.app; sourceTree = BUILT_PRODUCTS_DIR;'),
 "wid": add('isa = PBXFileReference; explicitFileType = "wrapper.app-extension"; path = LuminaWidgets.appex; sourceTree = BUILT_PRODUCTS_DIR;'),
 "unit": add('isa = PBXFileReference; explicitFileType = wrapper.cfbundle; path = LuminaTests.xctest; sourceTree = BUILT_PRODUCTS_DIR;'),
 "ui": add('isa = PBXFileReference; explicitFileType = wrapper.cfbundle; path = LuminaUITests.xctest; sourceTree = BUILT_PRODUCTS_DIR;'),
}
products = add(f'isa = PBXGroup; name = Products; sourceTree = "<group>"; children = ({", ".join(prod.values())});')
main = add(f'isa = PBXGroup; sourceTree = "<group>"; children = ({", ".join(g.values())}, {products});')
def phases(extra=""):
    s = add("isa = PBXSourcesBuildPhase; files = ();")
    f = add("isa = PBXFrameworksBuildPhase; files = ();")
    r = add("isa = PBXResourcesBuildPhase; files = ();")
    return f"({s}, {f}, {r}{extra})"
def dep(target, filt=""):
    px = add(f"isa = PBXContainerItemProxy; containerPortal = {proj_id}; proxyType = 1; remoteGlobalIDString = {target};")
    return add(f"isa = PBXTargetDependency; target = {target}; targetProxy = {px}; {filt}")

multi = {"SUPPORTED_PLATFORMS": "iphoneos iphonesimulator macosx", "SDKROOT": "auto",
         "TARGETED_DEVICE_FAMILY": "1,2", "PRODUCT_NAME": "$(TARGET_NAME)", "GENERATE_INFOPLIST_FILE": "YES",
         "CODE_SIGN_STYLE": "Automatic", "CODE_SIGN_IDENTITY[sdk=macosx*]": "-",
         "CURRENT_PROJECT_VERSION": "1", "MARKETING_VERSION": "1.0"}
app_cfg = configs({**multi,
  "PRODUCT_BUNDLE_IDENTIFIER": "app.lumina.photos",
  "INFOPLIST_FILE": "Config/Lumina-Info.plist",
  "CODE_SIGN_ENTITLEMENTS": "Config/Lumina-iOS.entitlements",
  "CODE_SIGN_ENTITLEMENTS[sdk=macosx*]": "Config/Lumina-macOS.entitlements",
  "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
  "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
  "INFOPLIST_KEY_NSPhotoLibraryUsageDescription": "Lumina reads your photo library to organize and search it on this device, and deletes photos only after you review and confirm.",
  "INFOPLIST_KEY_NSPhotoLibraryAddUsageDescription": "Lumina saves memory videos you export to your photo library.",
  "INFOPLIST_KEY_NSCameraUsageDescription": "Lumina uses the camera so you can take photos and videos that are saved privately inside Lumina.",
  "INFOPLIST_KEY_NSSpeechRecognitionUsageDescription": "Lumina can transcribe speech in your videos on this device so you can search for what was said.",
  "INFOPLIST_KEY_NSMicrophoneUsageDescription": "Lumina uses the microphone to record sound in videos you take with its camera.",
  "INFOPLIST_KEY_NSFaceIDUsageDescription": "Lumina uses Face ID to unlock the app when you turn on App Lock.",
  "INFOPLIST_KEY_UILaunchScreen_Generation": "YES",
  "INFOPLIST_KEY_UISupportedInterfaceOrientations": "UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight",
  "INFOPLIST_KEY_UISupportedInterfaceOrientations_iPad": "UIInterfaceOrientationPortrait UIInterfaceOrientationPortraitUpsideDown UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight",
  "INFOPLIST_KEY_LSApplicationCategoryType": "public.app-category.photography",
  "ENABLE_HARDENED_RUNTIME": "$(LUMINA_HARDENED)",
  "LD_RUNPATH_SEARCH_PATHS": "@executable_path/Frameworks",
  "LD_RUNPATH_SEARCH_PATHS[sdk=macosx*]": "@executable_path/../Frameworks"})
wid_cfg = configs({**multi, "SUPPORTED_PLATFORMS": "iphoneos iphonesimulator", "SDKROOT": "iphoneos",
  "PRODUCT_BUNDLE_IDENTIFIER": "app.lumina.photos.widgets", "INFOPLIST_FILE": "Config/Widgets-Info.plist",
  "CODE_SIGN_ENTITLEMENTS": "Config/Widgets.entitlements", "SKIP_INSTALL": "YES",
  "APPLICATION_EXTENSION_API_ONLY": "YES",
  "LD_RUNPATH_SEARCH_PATHS": "@executable_path/Frameworks @executable_path/../../Frameworks"})
unit_cfg = configs({**multi, "PRODUCT_BUNDLE_IDENTIFIER": "app.lumina.photos.tests",
  "TEST_HOST": "$(BUILT_PRODUCTS_DIR)/Lumina.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/Lumina", "BUNDLE_LOADER": "$(TEST_HOST)"})
ui_cfg = configs({**multi, "SUPPORTED_PLATFORMS": "iphoneos iphonesimulator", "SDKROOT": "iphoneos",
  "PRODUCT_BUNDLE_IDENTIFIER": "app.lumina.photos.uitests", "TEST_TARGET_NAME": "Lumina"})

embed_file = add(f"isa = PBXBuildFile; fileRef = {prod['wid']}; platformFilter = ios; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }};")
embed = add(f'isa = PBXCopyFilesBuildPhase; name = "Embed Foundation Extensions"; dstPath = ""; dstSubfolderSpec = 13; files = ({embed_file});')
def target(i, name, groups, cfg, product, ptype, deps, extra=""):
    add(f'isa = PBXNativeTarget; name = {name}; productName = {name}; productType = "{ptype}"; productReference = {product}; '
        f'buildConfigurationList = {cfg}; buildPhases = {phases(extra)}; buildRules = (); dependencies = ({", ".join(deps)}); '
        f'fileSystemSynchronizedGroups = ({", ".join(g[x] for x in groups)});', i)
target(app_id, "Lumina", ["Lumina", "Shared"], app_cfg, prod["app"], "com.apple.product-type.application", [dep(wid_id, "platformFilter = ios;")], ", " + embed)
target(wid_id, "LuminaWidgets", ["Widgets", "Shared"], wid_cfg, prod["wid"], "com.apple.product-type.app-extension", [])
target(unit_id, "LuminaTests", ["LuminaTests"], unit_cfg, prod["unit"], "com.apple.product-type.bundle.unit-test", [dep(app_id)])
target(ui_id, "LuminaUITests", ["LuminaUITests"], ui_cfg, prod["ui"], "com.apple.product-type.bundle.ui-testing", [dep(app_id)])
base = {"LUMINA_HARDENED": "YES", "SWIFT_VERSION": "6.0", "SWIFT_STRICT_CONCURRENCY": "complete",
        "IPHONEOS_DEPLOYMENT_TARGET": "26.0", "MACOSX_DEPLOYMENT_TARGET": "26.0",
        "CLANG_ENABLE_MODULES": "YES", "ENABLE_USER_SCRIPT_SANDBOXING": "YES", "SWIFT_EMIT_LOC_STRINGS": "YES"}
proj_cfg = configs(base,
  {"ONLY_ACTIVE_ARCH": "YES", "DEBUG_INFORMATION_FORMAT": "dwarf", "ENABLE_TESTABILITY": "YES",
   "SWIFT_OPTIMIZATION_LEVEL": "-Onone", "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG"},
  {"SWIFT_COMPILATION_MODE": "wholemodule", "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym"})
add(f'isa = PBXProject; buildConfigurationList = {proj_cfg}; mainGroup = {main}; productRefGroup = {products}; '
    f'developmentRegion = en; knownRegions = (en, Base); minimizedProjectReferenceProxies = 1; preferredProjectObjectVersion = 77; '
    f'projectDirPath = ""; projectRoot = ""; attributes = {{LastSwiftUpdateCheck = 2700; LastUpgradeCheck = 2700; '
    f'TargetAttributes = {{{ui_id} = {{TestTargetID = {app_id};}}; {unit_id} = {{TestTargetID = {app_id};}};}};}}; '
    f'targets = ({app_id}, {wid_id}, {unit_id}, {ui_id});', proj_id)
open(os.path.join(P, "project.pbxproj"), "w").write(
  "// !$*UTF8*$!\n{\n\tarchiveVersion = 1;\n\tclasses = {};\n\tobjectVersion = 77;\n\tobjects = {\n"
  + "\n".join(objs) + f"\n\t}};\n\trootObject = {proj_id};\n}}\n")
def ref(i, name, buildable):
    return f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{i}" BuildableName="{buildable}" BlueprintName="{name}" ReferencedContainer="container:Lumina.xcodeproj"/>'
A = ref(app_id, "Lumina", "Lumina.app")
def scheme(name, testable): open(os.path.join(P, f"xcshareddata/xcschemes/{name}.xcscheme"), "w").write(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2700" version="1.7">
 <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries>
  <BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{A}</BuildActionEntry>
 </BuildActionEntries></BuildAction>
 <TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES">
  <Testables>
   <TestableReference skipped="NO">{testable}</TestableReference>
  </Testables></TestAction>
 <LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle="0">
  <BuildableProductRunnable runnableDebuggingMode="0">{A}</BuildableProductRunnable>
  <CommandLineArguments><CommandLineArgument argument="-LuminaDemo" isEnabled="NO"/></CommandLineArguments>
 </LaunchAction>
 <ProfileAction buildConfiguration="Release"><BuildableProductRunnable runnableDebuggingMode="0">{A}</BuildableProductRunnable></ProfileAction>
 <AnalyzeAction buildConfiguration="Debug"/>
 <ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>
''')
scheme("Lumina", ref(unit_id, "LuminaTests", "LuminaTests.xctest"))
scheme("LuminaUITests", ref(ui_id, "LuminaUITests", "LuminaUITests.xctest"))
print("ok")
