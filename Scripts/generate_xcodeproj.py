#!/usr/bin/env python3
"""Regenerates MacWallpaper.xcodeproj/project.pbxproj from the folders on disk. Run from the project root."""
import os, hashlib, sys
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
os.chdir(root)

def uid(s): return hashlib.md5(s.encode()).hexdigest()[:24].upper()
def walk(d, ext):
    out = []
    for dp, _, fs in os.walk(d):
        for f in fs:
            if f.endswith(ext): out.append(os.path.join(dp, f))
    return sorted(out)

app_src = walk("Sources", ".swift")
saver_src = walk("ScreenSaver", ".swift")
test_src = walk("Tests", ".swift")
objs = {}
def add(i, body): objs[i] = body

def fileref(path, typ=None):
    i = uid("fr:" + path)
    t = typ or {"swift": "sourcecode.swift", "plist": "text.plist.xml", "xcassets": "folder.assetcatalog",
                "entitlements": "text.plist.entitlements", "png": "image.png"}.get(path.rsplit(".", 1)[-1], "text")
    add(i, f'{{isa = PBXFileReference; lastKnownFileType = {t}; name = "{os.path.basename(path)}"; path = "{path}"; sourceTree = SOURCE_ROOT; }}')
    return i
def buildfile(ref, tag): 
    i = uid("bf:" + tag + ref); add(i, f'{{isa = PBXBuildFile; fileRef = {ref}; }}'); return i

refs = {p: fileref(p) for p in app_src + saver_src + test_src}
assets = fileref("Resources/Assets.xcassets")
app_info = fileref("Resources/Info.plist"); ent = fileref("Resources/MacWallpaper.entitlements")
saver_info = fileref("ScreenSaver/Info.plist")

app_prod = uid("prod:app"); saver_prod = uid("prod:saver"); test_prod = uid("prod:test")
add(app_prod, '{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = MacWallpaper.app; sourceTree = BUILT_PRODUCTS_DIR; }')
add(saver_prod, '{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = MacWallpaperSaver.saver; sourceTree = BUILT_PRODUCTS_DIR; }')
add(test_prod, '{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = MacWallpaperTests.xctest; sourceTree = BUILT_PRODUCTS_DIR; }')

ss_fw = uid("fw:ScreenSaver"); add(ss_fw, '{isa = PBXFileReference; lastKnownFileType = wrapper.framework; name = ScreenSaver.framework; path = System/Library/Frameworks/ScreenSaver.framework; sourceTree = SDKROOT; }')
ss_fw_app = buildfile(ss_fw, "app"); ss_fw_saver = buildfile(ss_fw, "saver")

# phases
def sources_phase(tag, files):
    i = uid("ph:src:" + tag)
    add(i, "{isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = (" + ", ".join(buildfile(refs[f], tag) for f in files) + "); runOnlyForDeploymentPostprocessing = 0; }")
    return i
def frameworks_phase(tag, bfs):
    i = uid("ph:fw:" + tag)
    add(i, "{isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (" + ", ".join(bfs) + "); runOnlyForDeploymentPostprocessing = 0; }")
    return i
def resources_phase(tag, bfs):
    i = uid("ph:res:" + tag)
    add(i, "{isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = (" + ", ".join(bfs) + "); runOnlyForDeploymentPostprocessing = 0; }")
    return i

app_src_ph = sources_phase("app", app_src + saver_src)
app_fw_ph = frameworks_phase("app", [ss_fw_app])
app_res_ph = resources_phase("app", [buildfile(assets, "app")])
saver_src_ph = sources_phase("saver", saver_src)
saver_fw_ph = frameworks_phase("saver", [ss_fw_saver])
saver_res_ph = resources_phase("saver", [])
test_src_ph = sources_phase("test", test_src)
test_fw_ph = frameworks_phase("test", [])
test_res_ph = resources_phase("test", [])

# embed saver into app Resources
saver_embed_bf = uid("bf:embed:saver"); add(saver_embed_bf, f'{{isa = PBXBuildFile; fileRef = {saver_prod}; }}')
embed_ph = uid("ph:embed"); add(embed_ph, f'{{isa = PBXCopyFilesBuildPhase; buildActionMask = 2147483647; dstPath = ""; dstSubfolderSpec = 7; files = ({saver_embed_bf}); name = "Embed Screen Saver"; runOnlyForDeploymentPostprocessing = 0; }}')

# project / configs
def cfg(tag, name, settings):
    i = uid(f"cfg:{tag}:{name}")
    body = "; ".join(f'{k} = {v}' for k, v in settings.items())
    add(i, f'{{isa = XCBuildConfiguration; buildSettings = {{{body}; }}; name = {name}; }}')
    return i
def cfglist(tag, cfgs):
    i = uid("cl:" + tag)
    add(i, "{isa = XCConfigurationList; buildConfigurations = (" + ", ".join(cfgs) + "); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; }")
    return i

common = {"SDKROOT": "macosx", "MACOSX_DEPLOYMENT_TARGET": "14.0", "SWIFT_VERSION": "5.0", "CLANG_ENABLE_MODULES": "YES",
          "ENABLE_HARDENED_RUNTIME": "YES", "ONLY_ACTIVE_ARCH": "NO", "ARCHS": '"arm64 x86_64"', "COMBINE_HIDPI_IMAGES": "YES"}
proj_dbg = cfg("proj", "Debug", {**common, "SWIFT_OPTIMIZATION_LEVEL": '"-Onone"', "ONLY_ACTIVE_ARCH": "YES", "ARCHS": "\"$(ARCHS_STANDARD)\"", "GCC_OPTIMIZATION_LEVEL": "0", "DEBUG_INFORMATION_FORMAT": "dwarf", "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG"})
proj_rel = cfg("proj", "Release", {**common, "SWIFT_OPTIMIZATION_LEVEL": '"-O"', "SWIFT_COMPILATION_MODE": "wholemodule", "DEBUG_INFORMATION_FORMAT": '"dwarf-with-dsym"'})
proj_cl = cfglist("proj", [proj_dbg, proj_rel])

BID = "com.manish.MacWallpaper"
def app_cfg(n): return cfg("app", n, {"PRODUCT_NAME": "MacWallpaper", "PRODUCT_BUNDLE_IDENTIFIER": BID, "INFOPLIST_FILE": "Resources/Info.plist",
    "GENERATE_INFOPLIST_FILE": "YES", "INFOPLIST_KEY_CFBundleDisplayName": "MacWallpaper", "INFOPLIST_KEY_NSHumanReadableCopyright": '"Copyright © Manish"',
    "INFOPLIST_KEY_LSApplicationCategoryType": '"public.app-category.graphics-design"',
    "MARKETING_VERSION": "1.0.0", "CURRENT_PROJECT_VERSION": "1", "CODE_SIGN_ENTITLEMENTS": "Resources/MacWallpaper.entitlements",
    "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon", "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
    "CODE_SIGN_STYLE": "Automatic", "CODE_SIGN_IDENTITY": '"-"', "ENABLE_APP_SANDBOX": "NO", "LD_RUNPATH_SEARCH_PATHS": '"$(inherited) @executable_path/../Frameworks"'})
app_cl = cfglist("app", [app_cfg("Debug"), app_cfg("Release")])
def saver_cfg(n): return cfg("saver", n, {"PRODUCT_NAME": "MacWallpaperSaver", "PRODUCT_BUNDLE_IDENTIFIER": BID + ".saver", "INFOPLIST_FILE": "ScreenSaver/Info.plist",
    "WRAPPER_EXTENSION": "saver", "MARKETING_VERSION": "1.0.0", "CURRENT_PROJECT_VERSION": "1", "CODE_SIGN_STYLE": "Automatic", "CODE_SIGN_IDENTITY": '"-"',
    "MACH_O_TYPE": "mh_bundle", "GENERATE_INFOPLIST_FILE": "NO", "SKIP_INSTALL": "YES"})
saver_cl = cfglist("saver", [saver_cfg("Debug"), saver_cfg("Release")])
def test_cfg(n): return cfg("test", n, {"PRODUCT_NAME": "MacWallpaperTests", "PRODUCT_BUNDLE_IDENTIFIER": BID + ".tests", "GENERATE_INFOPLIST_FILE": "YES",
    "TEST_HOST": '"$(BUILT_PRODUCTS_DIR)/MacWallpaper.app/Contents/MacOS/MacWallpaper"', "BUNDLE_LOADER": '"$(TEST_HOST)"', "CODE_SIGN_STYLE": "Automatic", "CODE_SIGN_IDENTITY": '"-"',
    "ENABLE_TESTING_SEARCH_PATHS": "YES", "LD_RUNPATH_SEARCH_PATHS": '"$(inherited) @loader_path/../Frameworks @executable_path/../Frameworks"'})
test_cl = cfglist("test", [test_cfg("Debug"), test_cfg("Release")])

def target_dep(tag, target):
    proxy = uid("px:" + tag); dep = uid("td:" + tag)
    add(proxy, f'{{isa = PBXContainerItemProxy; containerPortal = PROJECT_ID; proxyType = 1; remoteGlobalIDString = {target}; remoteInfo = {tag}; }}')
    add(dep, f'{{isa = PBXTargetDependency; target = {target}; targetProxy = {proxy}; }}')
    return dep

app_t = uid("t:app"); saver_t = uid("t:saver"); test_t = uid("t:test")
saver_dep = target_dep("MacWallpaperSaver", saver_t)
app_dep_for_test = target_dep("MacWallpaper", app_t)
add(app_t, f'{{isa = PBXNativeTarget; buildConfigurationList = {app_cl}; buildPhases = ({app_src_ph}, {app_fw_ph}, {app_res_ph}, {embed_ph}); buildRules = (); dependencies = ({saver_dep}); name = MacWallpaper; productName = MacWallpaper; productReference = {app_prod}; productType = "com.apple.product-type.application"; }}')
add(saver_t, f'{{isa = PBXNativeTarget; buildConfigurationList = {saver_cl}; buildPhases = ({saver_src_ph}, {saver_fw_ph}, {saver_res_ph}); buildRules = (); dependencies = (); name = MacWallpaperSaver; productName = MacWallpaperSaver; productReference = {saver_prod}; productType = "com.apple.product-type.bundle"; }}')
add(test_t, f'{{isa = PBXNativeTarget; buildConfigurationList = {test_cl}; buildPhases = ({test_src_ph}, {test_fw_ph}, {test_res_ph}); buildRules = (); dependencies = ({app_dep_for_test}); name = MacWallpaperTests; productName = MacWallpaperTests; productReference = {test_prod}; productType = "com.apple.product-type.bundle.unit-test"; }}')

# groups
def group(name, children, tag):
    i = uid("g:" + tag); add(i, f'{{isa = PBXGroup; children = ({", ".join(children)}); name = "{name}"; sourceTree = "<group>"; }}'); return i
src_g = group("Sources", [refs[p] for p in app_src], "src")
saver_g = group("ScreenSaver", [refs[p] for p in saver_src] + [saver_info], "saver")
res_g = group("Resources", [assets, app_info, ent], "res")
test_g = group("Tests", [refs[p] for p in test_src], "tests")
fw_g = group("Frameworks", [ss_fw], "fw")
prod_g = group("Products", [app_prod, saver_prod, test_prod], "prod")
main_g = group("MacWallpaper", [src_g, saver_g, res_g, test_g, fw_g, prod_g], "main")
proj = uid("project")
add(proj, f'{{isa = PBXProject; attributes = {{BuildIndependentTargetsInParallel = 1; LastSwiftUpdateCheck = 1500; LastUpgradeCheck = 1500; }}; buildConfigurationList = {proj_cl}; compatibilityVersion = "Xcode 14.0"; developmentRegion = en; hasScannedForEncodings = 0; knownRegions = (en, Base); mainGroup = {main_g}; productRefGroup = {prod_g}; projectDirPath = ""; projectRoot = ""; targets = ({app_t}, {saver_t}, {test_t}); }}')

out = ["// !$*UTF8*$!", "{", "\tarchiveVersion = 1;", "\tclasses = {", "\t};", "\tobjectVersion = 56;", "\tobjects = {"]
for k in sorted(objs): out.append(f"\t\t{k} = {objs[k].replace('PROJECT_ID', proj)};")
out += ["\t};", f"\trootObject = {proj};", "}"]
os.makedirs("MacWallpaper.xcodeproj/xcshareddata/xcschemes", exist_ok=True)
open("MacWallpaper.xcodeproj/project.pbxproj", "w").write("\n".join(out) + "\n")

scheme = f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion = "1500" version = "1.7">
   <BuildAction parallelizeBuildables = "YES" buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting = "YES" buildForRunning = "YES" buildForProfiling = "YES" buildForArchiving = "YES" buildForAnalyzing = "YES">
            <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{app_t}" BuildableName = "MacWallpaper.app" BlueprintName = "MacWallpaper" ReferencedContainer = "container:MacWallpaper.xcodeproj"/>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
         <TestableReference skipped = "NO">
            <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{test_t}" BuildableName = "MacWallpaperTests.xctest" BlueprintName = "MacWallpaperTests" ReferencedContainer = "container:MacWallpaper.xcodeproj"/>
         </TestableReference>
      </Testables>
   </TestAction>
   <LaunchAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle = "0" useCustomWorkingDirectory = "NO" ignoresPersistentStateOnLaunch = "NO" debugDocumentVersioning = "YES" debugServiceExtension = "internal" allowLocationSimulation = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{app_t}" BuildableName = "MacWallpaper.app" BlueprintName = "MacWallpaper" ReferencedContainer = "container:MacWallpaper.xcodeproj"/>
      </BuildableProductRunnable>
   </LaunchAction>
   <ArchiveAction buildConfiguration = "Release" revealArchiveInOrganizer = "YES"/>
</Scheme>
'''
open("MacWallpaper.xcodeproj/xcshareddata/xcschemes/MacWallpaper.xcscheme", "w").write(scheme)
print("wrote project with", len(app_src), "app sources,", len(test_src), "test files")
