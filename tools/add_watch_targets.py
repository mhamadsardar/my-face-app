#!/usr/bin/env python3
"""Add MyFacesWatch (watchOS app) + MyFacesComplications (WidgetKit extension)
targets to Runner.xcodeproj, embed watch app in Runner (Watch folder) and
extension in watch app (PlugIns). Idempotent."""
import pathlib, sys
P = pathlib.Path(__file__).resolve().parent.parent / "ios/Runner.xcodeproj/project.pbxproj"
s = P.read_text()
import re
if "MyFacesWatch" in s:
    # Repair mode: ensure project targets list registers both targets
    # (earlier version's replace pattern silently failed to match).
    wt, ct = "BB000000000000000000000F", "BB0000000000000000000010"
    m = re.search(r"(\t\t\ttargets = \(\n)(.*?)(\t\t\t\);)", s, re.S)
    assert m, "PBXProject targets list not found"
    body = m.group(2)
    if wt not in body:
        body += f"\t\t\t\t{wt} /* MyFacesWatch */,\n"
    if ct not in body:
        body += f"\t\t\t\t{ct} /* MyFacesComplications */,\n"
    s = s[:m.start()] + m.group(1) + body + m.group(3) + s[m.end():]
    assert wt in re.search(r"\t\t\ttargets = \((.*?)\)", s, re.S).group(1)
    P.write_text(s); print("watch targets present, targets list verified/repaired"); sys.exit(0)

def I(n): return f"BB{n:022X}"  # 24-char id
# ids
watch_src, comp_src = I(1), I(2)
watch_app_ref, comp_appex_ref = I(3), I(4)
watch_swift_ref, comp_swift_ref = I(5), I(6)
watch_info_ref, comp_info_ref = I(7), I(8)
watch_ent_ref, comp_ent_ref = I(9), I(10)
watch_assets_ref, watch_assets_bf = I(11), I(12)
watch_group, comp_group = I(13), I(14)
watch_target, comp_target = I(15), I(16)
watch_sources, watch_frameworks, watch_resources = I(17), I(18), I(19)
comp_sources, comp_frameworks, comp_resources = I(20), I(21), I(22)
embed_watch, embed_ext = I(23), I(24)
embed_watch_bf, embed_ext_bf = I(25), I(26)
dep_watch, dep_comp = I(27), I(28)
proxy_watch, proxy_comp = I(29), I(30)
watch_cfg = [I(31), I(32), I(33)]; comp_cfg = [I(34), I(35), I(36)]
watch_cfglist, comp_cfglist = I(37), I(38)
PROJECT = "97C146E61CF9000F007C117D"; RUNNER = "97C146ED1CF9000F007C117D"

def ins(marker, text):
    global s; assert marker in s, marker; s = s.replace(marker, text + marker, 1)

ins("/* End PBXBuildFile section */", f"""\t\t{watch_src} /* MyFacesWatchApp.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {watch_swift_ref} /* MyFacesWatchApp.swift */; }};
\t\t{comp_src} /* Complications.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {comp_swift_ref} /* Complications.swift */; }};
\t\t{watch_assets_bf} /* Assets.xcassets in Resources */ = {{isa = PBXBuildFile; fileRef = {watch_assets_ref} /* Assets.xcassets */; }};
\t\t{embed_watch_bf} /* MyFacesWatch.app in Embed Watch Content */ = {{isa = PBXBuildFile; fileRef = {watch_app_ref} /* MyFacesWatch.app */; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};
\t\t{embed_ext_bf} /* MyFacesComplications.appex in Embed Foundation Extensions */ = {{isa = PBXBuildFile; fileRef = {comp_appex_ref} /* MyFacesComplications.appex */; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};
""")
ins("/* End PBXContainerItemProxy section */", f"""\t\t{proxy_watch} /* PBXContainerItemProxy */ = {{
\t\t\tisa = PBXContainerItemProxy; containerPortal = {PROJECT} /* Project object */;
\t\t\tproxyType = 1; remoteGlobalIDString = {watch_target}; remoteInfo = MyFacesWatch;
\t\t}};
\t\t{proxy_comp} /* PBXContainerItemProxy */ = {{
\t\t\tisa = PBXContainerItemProxy; containerPortal = {PROJECT} /* Project object */;
\t\t\tproxyType = 1; remoteGlobalIDString = {comp_target}; remoteInfo = MyFacesComplications;
\t\t}};
""")
ins("/* End PBXCopyFilesBuildPhase section */", f"""\t\t{embed_watch} /* Embed Watch Content */ = {{
\t\t\tisa = PBXCopyFilesBuildPhase; buildActionMask = 2147483647;
\t\t\tdstPath = "$(CONTENTS_FOLDER_PATH)/Watch"; dstSubfolderSpec = 16;
\t\t\tfiles = ( {embed_watch_bf} /* MyFacesWatch.app in Embed Watch Content */, );
\t\t\tname = "Embed Watch Content"; runOnlyForDeploymentPostprocessing = 0;
\t\t}};
\t\t{embed_ext} /* Embed Foundation Extensions */ = {{
\t\t\tisa = PBXCopyFilesBuildPhase; buildActionMask = 2147483647;
\t\t\tdstPath = ""; dstSubfolderSpec = 13;
\t\t\tfiles = ( {embed_ext_bf} /* MyFacesComplications.appex in Embed Foundation Extensions */, );
\t\t\tname = "Embed Foundation Extensions"; runOnlyForDeploymentPostprocessing = 0;
\t\t}};
""")
ins("/* End PBXFileReference section */", f"""\t\t{watch_app_ref} /* MyFacesWatch.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = MyFacesWatch.app; sourceTree = BUILT_PRODUCTS_DIR; }};
\t\t{comp_appex_ref} /* MyFacesComplications.appex */ = {{isa = PBXFileReference; explicitFileType = "wrapper.app-extension"; includeInIndex = 0; path = MyFacesComplications.appex; sourceTree = BUILT_PRODUCTS_DIR; }};
\t\t{watch_swift_ref} /* MyFacesWatchApp.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = MyFacesWatchApp.swift; sourceTree = "<group>"; }};
\t\t{comp_swift_ref} /* Complications.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = Complications.swift; sourceTree = "<group>"; }};
\t\t{watch_info_ref} /* Info.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = "<group>"; }};
\t\t{comp_info_ref} /* Info.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = "<group>"; }};
\t\t{watch_ent_ref} /* MyFacesWatch.entitlements */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.entitlements; path = MyFacesWatch.entitlements; sourceTree = "<group>"; }};
\t\t{comp_ent_ref} /* MyFacesComplications.entitlements */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.entitlements; path = MyFacesComplications.entitlements; sourceTree = "<group>"; }};
\t\t{watch_assets_ref} /* Assets.xcassets */ = {{isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = Assets.xcassets; sourceTree = "<group>"; }};
""")
ins("/* End PBXFrameworksBuildPhase section */", f"""\t\t{watch_frameworks} /* Frameworks */ = {{isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; }};
\t\t{comp_frameworks} /* Frameworks */ = {{isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; }};
""")
ins("/* End PBXGroup section */", f"""\t\t{watch_group} /* MyFacesWatch */ = {{
\t\t\tisa = PBXGroup; children = ( {watch_swift_ref}, {watch_assets_ref}, {watch_info_ref}, {watch_ent_ref}, );
\t\t\tpath = MyFacesWatch; sourceTree = "<group>";
\t\t}};
\t\t{comp_group} /* MyFacesComplications */ = {{
\t\t\tisa = PBXGroup; children = ( {comp_swift_ref}, {comp_info_ref}, {comp_ent_ref}, );
\t\t\tpath = MyFacesComplications; sourceTree = "<group>";
\t\t}};
""")
# main group + products children
s = s.replace("\t\t\t\t331C8082294A63A400263BE5 /* RunnerTests */,\n",
              f"\t\t\t\t331C8082294A63A400263BE5 /* RunnerTests */,\n\t\t\t\t{watch_group} /* MyFacesWatch */,\n\t\t\t\t{comp_group} /* MyFacesComplications */,\n", 1)
s = s.replace("\t\t\t\t331C8081294A63A400263BE5 /* RunnerTests.xctest */,\n",
              f"\t\t\t\t331C8081294A63A400263BE5 /* RunnerTests.xctest */,\n\t\t\t\t{watch_app_ref} /* MyFacesWatch.app */,\n\t\t\t\t{comp_appex_ref} /* MyFacesComplications.appex */,\n", 1)

ins("/* End PBXNativeTarget section */", f"""\t\t{watch_target} /* MyFacesWatch */ = {{
\t\t\tisa = PBXNativeTarget; buildConfigurationList = {watch_cfglist};
\t\t\tbuildPhases = ( {watch_sources}, {watch_frameworks}, {watch_resources}, {embed_ext}, );
\t\t\tbuildRules = (); dependencies = ( {dep_comp}, );
\t\t\tname = MyFacesWatch; productName = MyFacesWatch;
\t\t\tproductReference = {watch_app_ref} /* MyFacesWatch.app */;
\t\t\tproductType = "com.apple.product-type.application";
\t\t}};
\t\t{comp_target} /* MyFacesComplications */ = {{
\t\t\tisa = PBXNativeTarget; buildConfigurationList = {comp_cfglist};
\t\t\tbuildPhases = ( {comp_sources}, {comp_frameworks}, {comp_resources}, );
\t\t\tbuildRules = (); dependencies = ();
\t\t\tname = MyFacesComplications; productName = MyFacesComplications;
\t\t\tproductReference = {comp_appex_ref} /* MyFacesComplications.appex */;
\t\t\tproductType = "com.apple.product-type.app-extension";
\t\t}};
""")
# Runner: embed watch phase + dependency
s = s.replace("\t\t\t\t3B06AD1E1E4923F5004D2608 /* Thin Binary */,\n",
              f"\t\t\t\t{embed_watch} /* Embed Watch Content */,\n\t\t\t\t3B06AD1E1E4923F5004D2608 /* Thin Binary */,\n", 1)
# Runner dependencies empty -> watch (first occurrence after Runner target name)
s = s.replace("\t\t\tdependencies = (\n\t\t\t);\n\t\t\tname = Runner;",
              f"\t\t\tdependencies = ( {dep_watch}, );\n\t\t\tname = Runner;", 1)
# project targets + TargetAttributes
_old = "\t\t\t\t331C8080294A63A400263BE5 /* RunnerTests */,\n\t\t\t);"
assert _old in s, "PBXProject targets list pattern not found"
s = s.replace(_old,
              f"\t\t\t\t331C8080294A63A400263BE5 /* RunnerTests */,\n\t\t\t\t{watch_target} /* MyFacesWatch */,\n\t\t\t\t{comp_target} /* MyFacesComplications */,\n\t\t\t);", 1)
s = s.replace("\t\t\t\t97C146ED1CF9000F007C117D = {\n\t\t\t\t\tCreatedOnToolsVersion = 7.3.1;\n\t\t\t\t\tLastSwiftMigration = 1100;\n\t\t\t\t};",
              "\t\t\t\t97C146ED1CF9000F007C117D = {\n\t\t\t\t\tCreatedOnToolsVersion = 7.3.1;\n\t\t\t\t\tLastSwiftMigration = 1100;\n\t\t\t\t};\n"
              f"\t\t\t\t{watch_target} = {{ CreatedOnToolsVersion = 15.0; }};\n\t\t\t\t{comp_target} = {{ CreatedOnToolsVersion = 15.0; }};", 1)

ins("/* End PBXResourcesBuildPhase section */", f"""\t\t{watch_resources} /* Resources */ = {{isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = ( {watch_assets_bf}, ); runOnlyForDeploymentPostprocessing = 0; }};
\t\t{comp_resources} /* Resources */ = {{isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; }};
""")
ins("/* End PBXSourcesBuildPhase section */", f"""\t\t{watch_sources} /* Sources */ = {{isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = ( {watch_src}, ); runOnlyForDeploymentPostprocessing = 0; }};
\t\t{comp_sources} /* Sources */ = {{isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = ( {comp_src}, ); runOnlyForDeploymentPostprocessing = 0; }};
""")
ins("/* End PBXTargetDependency section */", f"""\t\t{dep_watch} /* PBXTargetDependency */ = {{isa = PBXTargetDependency; target = {watch_target} /* MyFacesWatch */; targetProxy = {proxy_watch}; }};
\t\t{dep_comp} /* PBXTargetDependency */ = {{isa = PBXTargetDependency; target = {comp_target} /* MyFacesComplications */; targetProxy = {proxy_comp}; }};
""")

def cfg(cid, name, bundle, info, ent, extra=""):
    return f"""\t\t{cid} /* {name} */ = {{
\t\t\tisa = XCBuildConfiguration; buildSettings = {{
\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
\t\t\t\tCODE_SIGN_ENTITLEMENTS = {ent};
\t\t\t\tCODE_SIGN_STYLE = Automatic;
\t\t\t\tCURRENT_PROJECT_VERSION = 1;
\t\t\t\tGENERATE_INFOPLIST_FILE = NO;
\t\t\t\tINFOPLIST_FILE = {info};
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = ( "$(inherited)", "@executable_path/Frameworks", "@executable_path/../../Frameworks", );
\t\t\t\tMARKETING_VERSION = 1.0;
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = {bundle};
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tSDKROOT = watchos;
\t\t\t\tSKIP_INSTALL = YES;
\t\t\t\tSUPPORTED_PLATFORMS = "watchos watchsimulator";
\t\t\t\tSWIFT_EMIT_LOC_STRINGS = YES;
\t\t\t\tSWIFT_VERSION = 5.0;
\t\t\t\tTARGETED_DEVICE_FAMILY = 4;
\t\t\t\tWATCHOS_DEPLOYMENT_TARGET = 10.0;
{extra}\t\t\t}}; name = {name};
\t\t}};
"""
cfgs = ""
for cid, name in zip(watch_cfg, ["Debug", "Release", "Profile"]):
    cfgs += cfg(cid, name, "com.mohammed.myfaces.watchkitapp",
                "MyFacesWatch/Info.plist", "MyFacesWatch/MyFacesWatch.entitlements")
for cid, name in zip(comp_cfg, ["Debug", "Release", "Profile"]):
    cfgs += cfg(cid, name, "com.mohammed.myfaces.watchkitapp.watchkitextension",
                "MyFacesComplications/Info.plist", "MyFacesComplications/MyFacesComplications.entitlements",
                "\t\t\t\tAPPLICATION_EXTENSION_API_ONLY = YES;\n")
ins("/* End XCBuildConfiguration section */", cfgs)
ins("/* End XCConfigurationList section */", f"""\t\t{watch_cfglist} /* Build configuration list for PBXNativeTarget "MyFacesWatch" */ = {{
\t\t\tisa = XCConfigurationList; buildConfigurations = ( {watch_cfg[0]}, {watch_cfg[1]}, {watch_cfg[2]}, );
\t\t\tdefaultConfigurationIsVisible = 0; defaultConfigurationName = Release;
\t\t}};
\t\t{comp_cfglist} /* Build configuration list for PBXNativeTarget "MyFacesComplications" */ = {{
\t\t\tisa = XCConfigurationList; buildConfigurations = ( {comp_cfg[0]}, {comp_cfg[1]}, {comp_cfg[2]}, );
\t\t\tdefaultConfigurationIsVisible = 0; defaultConfigurationName = Release;
\t\t}};
""")
import re as _re
_t = _re.search(r"\t\t\ttargets = \((.*?)\)", s, _re.S).group(1)
assert watch_target in _t and comp_target in _t, "targets not registered in PBXProject"
P.write_text(s)
print("watch targets added and registered")
