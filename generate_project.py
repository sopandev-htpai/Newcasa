#!/usr/bin/env python3
"""
Generates Newcasa.xcodeproj/project.pbxproj from the source tree.
Run once after cloning:  python3 generate_project.py
"""

import os
import hashlib
import re

# ── Configuration ──────────────────────────────────────────────────────────────
APP_NAME        = "Newcasa"
SWIFT_VERSION   = "5.9"
DEPLOYMENT_TARGET = "13.0"
PRODUCT_MODULE  = "Newcasa"

# Paths are relative to the repo root (where this script lives)
SOURCE_ROOT = os.path.dirname(os.path.abspath(__file__))
SOURCES_DIR = os.path.join(SOURCE_ROOT, APP_NAME)   # Newcasa/
XCODEPROJ   = os.path.join(SOURCE_ROOT, f"{APP_NAME}.xcodeproj")


# ── UUID helpers ───────────────────────────────────────────────────────────────
def uid(seed: str) -> str:
    """Deterministic 24-char uppercase hex UID from a seed string."""
    return hashlib.md5(seed.encode()).hexdigest()[:24].upper()


# ── Collect source files ───────────────────────────────────────────────────────
def collect_sources():
    """Return list of (abs_path, rel_path_from_SOURCES_DIR) for all Swift files."""
    results = []
    for root, dirs, files in os.walk(SOURCES_DIR):
        dirs[:] = [d for d in sorted(dirs) if not d.startswith('.')]
        for f in sorted(files):
            if f.endswith('.swift'):
                abs_path = os.path.join(root, f)
                rel = os.path.relpath(abs_path, SOURCES_DIR)
                results.append((abs_path, rel))
    return results


def collect_resources():
    """Return list of (abs_path, rel_path) for resource files."""
    results = []
    xcassets_root = os.path.join(SOURCES_DIR, "Resources", "Assets.xcassets")
    if os.path.isdir(xcassets_root):
        results.append((xcassets_root, os.path.relpath(xcassets_root, SOURCES_DIR)))

    plist = os.path.join(SOURCES_DIR, "Info.plist")
    if os.path.isfile(plist):
        results.append((plist, "Info.plist"))

    return results


# ── Build the pbxproj ──────────────────────────────────────────────────────────
def build_pbxproj():
    swift_files  = collect_sources()
    resource_files = collect_resources()

    # ── UIDs for fixed entities
    PROJECT_UID       = uid("project")
    MAIN_GROUP_UID    = uid("mainGroup")
    PRODUCTS_GROUP_UID = uid("productsGroup")
    SOURCE_FILES_GROUP = uid("sourceFilesGroup")
    RESOURCES_GROUP   = uid("resourcesGroup")
    APP_TARGET_UID    = uid("appTarget")
    SOURCES_PHASE_UID = uid("sourcesPhase")
    RESOURCES_PHASE_UID = uid("resourcesPhase")
    FRAMEWORKS_PHASE_UID = uid("frameworksPhase")
    APP_PRODUCT_UID   = uid("appProduct")
    APP_FILE_REF_UID  = uid("appFileRef")
    CONFIG_LIST_PROJECT_UID = uid("configListProject")
    CONFIG_LIST_TARGET_UID  = uid("configListTarget")
    CONFIG_DEBUG_PROJECT_UID   = uid("configDebugProject")
    CONFIG_RELEASE_PROJECT_UID = uid("configReleaseProject")
    CONFIG_DEBUG_TARGET_UID    = uid("configDebugTarget")
    CONFIG_RELEASE_TARGET_UID  = uid("configReleaseTarget")
    ENTITLEMENTS_FILE_UID = uid("entitlementsFile")
    SIGNING_XCCONFIG_UID = uid("signingXcconfig")
    CONFIG_GROUP_UID = uid("configGroup")

    # ── Per-file UIDs
    file_refs   = {}   # rel_path → fileRef UID
    build_files = {}   # rel_path → buildFile UID
    for (_, rel) in swift_files:
        file_refs[rel]   = uid(f"fileRef_{rel}")
        build_files[rel] = uid(f"buildFile_{rel}")

    res_refs   = {}
    res_builds = {}
    for (_, rel) in resource_files:
        res_refs[rel]   = uid(f"resRef_{rel}")
        res_builds[rel] = uid(f"resBuild_{rel}")

    # ── Group structure: map subdirectory → group UID
    groups = {}   # subdir name (or "") → UID
    for (_, rel) in swift_files:
        parts = rel.split(os.sep)
        if len(parts) > 1:
            subdir = parts[0]
            if subdir not in groups:
                groups[subdir] = uid(f"group_{subdir}")

    # ── Assemble pbxproj text
    lines = []
    w = lines.append

    w("// !$*UTF8*$!")
    w("{")
    w("\tarchiveVersion = 1;")
    w("\tclasses = {")
    w("\t};")
    w("\tobjectVersion = 56;")
    w("\tobjects = {")
    w("")

    # ── PBXBuildFile (Swift sources)
    w("/* Begin PBXBuildFile section */")
    for (_, rel) in swift_files:
        name = os.path.basename(rel)
        w(f"\t\t{build_files[rel]} /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {file_refs[rel]} /* {name} */; }};")
    # Resources
    for (_, rel) in resource_files:
        name = os.path.basename(rel)
        phase = "Resources"
        w(f"\t\t{res_builds[rel]} /* {name} in {phase} */ = {{isa = PBXBuildFile; fileRef = {res_refs[rel]} /* {name} */; }};")
    w("/* End PBXBuildFile section */")
    w("")

    # ── PBXFileReference
    w("/* Begin PBXFileReference section */")
    w(f"\t\t{APP_FILE_REF_UID} /* {APP_NAME}.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = {APP_NAME}.app; sourceTree = BUILT_PRODUCTS_DIR; }};")
    for (abs_path, rel) in swift_files:
        name = os.path.basename(rel)
        w(f"\t\t{file_refs[rel]} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {name}; sourceTree = \"<group>\"; }};")
    for (abs_path, rel) in resource_files:
        name = os.path.basename(rel)
        if rel.endswith(".xcassets"):
            ft = "folder.assetcatalog"
        elif rel.endswith(".plist"):
            ft = "text.plist.xml"
        else:
            ft = "file"
        rel_posix = rel.replace(os.sep, "/")
        w(f"\t\t{res_refs[rel]} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = {ft}; path = {rel_posix}; sourceTree = \"<group>\"; }};")
    # Entitlements
    w(f"\t\t{ENTITLEMENTS_FILE_UID} /* {APP_NAME}.entitlements */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.entitlements; path = {APP_NAME}.entitlements; sourceTree = \"<group>\"; }};")
    # Signing xcconfig (bundle ID, team; see Config/Signing.xcconfig)
    w(f"\t\t{SIGNING_XCCONFIG_UID} /* Signing.xcconfig */ = {{isa = PBXFileReference; lastKnownFileType = text.xcconfig; path = Signing.xcconfig; sourceTree = \"<group>\"; }};")
    w("/* End PBXFileReference section */")
    w("")

    # ── PBXFrameworksBuildPhase
    w("/* Begin PBXFrameworksBuildPhase section */")
    w(f"\t\t{FRAMEWORKS_PHASE_UID} /* Frameworks */ = {{")
    w("\t\t\tisa = PBXFrameworksBuildPhase;")
    w("\t\t\tbuildActionMask = 2147483647;")
    w("\t\t\tfiles = (")
    w("\t\t\t);")
    w("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    w("\t\t};")
    w("/* End PBXFrameworksBuildPhase section */")
    w("")

    # ── PBXGroup
    w("/* Begin PBXGroup section */")

    # Main group
    w(f"\t\t{MAIN_GROUP_UID} = {{")
    w("\t\t\tisa = PBXGroup;")
    w("\t\t\tchildren = (")
    w(f"\t\t\t\t{SOURCE_FILES_GROUP} /* {APP_NAME} */,")
    w(f"\t\t\t\t{CONFIG_GROUP_UID} /* Config */,")
    w(f"\t\t\t\t{PRODUCTS_GROUP_UID} /* Products */,")
    w("\t\t\t);")
    w("\t\t\tsourceTree = \"<group>\";")
    w("\t\t};")

    # Config group
    w(f"\t\t{CONFIG_GROUP_UID} /* Config */ = {{")
    w("\t\t\tisa = PBXGroup;")
    w("\t\t\tchildren = (")
    w(f"\t\t\t\t{SIGNING_XCCONFIG_UID} /* Signing.xcconfig */,")
    w("\t\t\t);")
    w("\t\t\tpath = Config;")
    w("\t\t\tsourceTree = \"<group>\";")
    w("\t\t};")

    # Products group
    w(f"\t\t{PRODUCTS_GROUP_UID} /* Products */ = {{")
    w("\t\t\tisa = PBXGroup;")
    w("\t\t\tchildren = (")
    w(f"\t\t\t\t{APP_FILE_REF_UID} /* {APP_NAME}.app */,")
    w("\t\t\t);")
    w("\t\t\tname = Products;")
    w("\t\t\tsourceTree = \"<group>\";")
    w("\t\t};")

    # Source root group — top-level Swift files + sub-groups + resources + entitlements
    top_level_swift = [(abs, rel) for (abs, rel) in swift_files if os.sep not in rel]
    subdirs         = sorted(groups.keys())

    w(f"\t\t{SOURCE_FILES_GROUP} /* {APP_NAME} */ = {{")
    w("\t\t\tisa = PBXGroup;")
    w("\t\t\tchildren = (")
    for (_, rel) in top_level_swift:
        name = os.path.basename(rel)
        w(f"\t\t\t\t{file_refs[rel]} /* {name} */,")
    for sub in subdirs:
        w(f"\t\t\t\t{groups[sub]} /* {sub} */,")
    for (_, rel) in resource_files:
        name = os.path.basename(rel)
        w(f"\t\t\t\t{res_refs[rel]} /* {name} */,")
    w(f"\t\t\t\t{ENTITLEMENTS_FILE_UID} /* {APP_NAME}.entitlements */,")
    w("\t\t\t);")
    w(f"\t\t\tpath = {APP_NAME};")
    w("\t\t\tsourceTree = \"<group>\";")
    w("\t\t};")

    # Sub-directory groups
    for sub in subdirs:
        sub_files = [(abs, rel) for (abs, rel) in swift_files if rel.startswith(sub + os.sep)]
        w(f"\t\t{groups[sub]} /* {sub} */ = {{")
        w("\t\t\tisa = PBXGroup;")
        w("\t\t\tchildren = (")
        for (_, rel) in sub_files:
            name = os.path.basename(rel)
            w(f"\t\t\t\t{file_refs[rel]} /* {name} */,")
        w("\t\t\t);")
        w(f"\t\t\tpath = {sub};")
        w("\t\t\tsourceTree = \"<group>\";")
        w("\t\t};")

    w("/* End PBXGroup section */")
    w("")

    # ── PBXNativeTarget
    w("/* Begin PBXNativeTarget section */")
    w(f"\t\t{APP_TARGET_UID} /* {APP_NAME} */ = {{")
    w("\t\t\tisa = PBXNativeTarget;")
    w(f"\t\t\tbuildConfigurationList = {CONFIG_LIST_TARGET_UID} /* Build configuration list for PBXNativeTarget \"{APP_NAME}\" */;")
    w("\t\t\tbuildPhases = (")
    w(f"\t\t\t\t{SOURCES_PHASE_UID} /* Sources */,")
    w(f"\t\t\t\t{FRAMEWORKS_PHASE_UID} /* Frameworks */,")
    w(f"\t\t\t\t{RESOURCES_PHASE_UID} /* Resources */,")
    w("\t\t\t);")
    w("\t\t\tbuildRules = (")
    w("\t\t\t);")
    w("\t\t\tdependencies = (")
    w("\t\t\t);")
    w(f"\t\t\tname = {APP_NAME};")
    w(f"\t\t\tpackageProductDependencies = (")
    w("\t\t\t);")
    w(f"\t\t\tproductName = {APP_NAME};")
    w(f"\t\t\tproductReference = {APP_FILE_REF_UID} /* {APP_NAME}.app */;")
    w("\t\t\tproductType = \"com.apple.product-type.application\";")
    w("\t\t};")
    w("/* End PBXNativeTarget section */")
    w("")

    # ── PBXProject
    w("/* Begin PBXProject section */")
    w(f"\t\t{PROJECT_UID} /* Project object */ = {{")
    w("\t\t\tisa = PBXProject;")
    w("\t\t\tattributes = {")
    w("\t\t\t\tBuildIndependentTargetsInParallel = 1;")
    w(f"\t\t\t\tLastSwiftUpdateCheck = 1500;")
    w(f"\t\t\t\tLastUpgradeCheck = 1500;")
    w(f"\t\t\t\tTargetAttributes = {{")
    w(f"\t\t\t\t\t{APP_TARGET_UID} = {{")
    w(f"\t\t\t\t\t\tCreatedOnToolsVersion = 15.0;")
    w(f"\t\t\t\t\t}};")
    w(f"\t\t\t\t}};")
    w("\t\t\t};")
    w(f"\t\t\tbuildConfigurationList = {CONFIG_LIST_PROJECT_UID} /* Build configuration list for PBXProject \"{APP_NAME}\" */;")
    w(f"\t\t\tcompatibilityVersion = \"Xcode 14.0\";")
    w("\t\t\tdevelopmentRegion = en;")
    w("\t\t\thasScannedForEncodings = 0;")
    w("\t\t\tknownRegions = (")
    w("\t\t\t\ten,")
    w("\t\t\t\tBase,")
    w("\t\t\t);")
    w(f"\t\t\tmainGroup = {MAIN_GROUP_UID};")
    w(f"\t\t\tproductsGroup = {PRODUCTS_GROUP_UID} /* Products */;")
    w(f"\t\t\tprojectDirPath = \"\";")
    w(f"\t\t\tprojectRoot = \"\";")
    w("\t\t\ttargets = (")
    w(f"\t\t\t\t{APP_TARGET_UID} /* {APP_NAME} */,")
    w("\t\t\t);")
    w("\t\t};")
    w("/* End PBXProject section */")
    w("")

    # ── PBXResourcesBuildPhase
    w("/* Begin PBXResourcesBuildPhase section */")
    w(f"\t\t{RESOURCES_PHASE_UID} /* Resources */ = {{")
    w("\t\t\tisa = PBXResourcesBuildPhase;")
    w("\t\t\tbuildActionMask = 2147483647;")
    w("\t\t\tfiles = (")
    for (_, rel) in resource_files:
        if not rel.endswith(".plist"):   # plist is not a copy resource; it's set in build settings
            name = os.path.basename(rel)
            w(f"\t\t\t\t{res_builds[rel]} /* {name} in Resources */,")
    w("\t\t\t);")
    w("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    w("\t\t};")
    w("/* End PBXResourcesBuildPhase section */")
    w("")

    # ── PBXSourcesBuildPhase
    w("/* Begin PBXSourcesBuildPhase section */")
    w(f"\t\t{SOURCES_PHASE_UID} /* Sources */ = {{")
    w("\t\t\tisa = PBXSourcesBuildPhase;")
    w("\t\t\tbuildActionMask = 2147483647;")
    w("\t\t\tfiles = (")
    for (_, rel) in swift_files:
        name = os.path.basename(rel)
        w(f"\t\t\t\t{build_files[rel]} /* {name} in Sources */,")
    w("\t\t\t);")
    w("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    w("\t\t};")
    w("/* End PBXSourcesBuildPhase section */")
    w("")

    # ── XCBuildConfiguration
    def build_settings(is_debug: bool, is_target: bool) -> dict:
        settings = {}
        if is_target:
            settings["ALWAYS_SEARCH_USER_PATHS"] = "NO"
            settings["ASSETCATALOG_COMPILER_APPICON_NAME"] = "AppIcon"
            settings["ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME"] = "AccentColor"
            settings["CODE_SIGN_ENTITLEMENTS"] = f"{APP_NAME}/{APP_NAME}.entitlements"
            # Signing style, team and bundle ID come from Config/Signing.xcconfig
            settings["COMBINE_HIDPI_IMAGES"] = "YES"
            settings["CURRENT_PROJECT_VERSION"] = "7"
            settings["GENERATE_INFOPLIST_FILE"] = "NO"
            settings["INFOPLIST_FILE"] = f"{APP_NAME}/Info.plist"
            settings["LD_RUNPATH_SEARCH_PATHS"] = "\"$(inherited) @executable_path/../Frameworks\""
            settings["MACOSX_DEPLOYMENT_TARGET"] = DEPLOYMENT_TARGET
            settings["MARKETING_VERSION"] = "1.3.0"
            settings["PRODUCT_NAME"] = "\"$(TARGET_NAME)\""
            settings["SWIFT_EMIT_LOC_STRINGS"] = "YES"
            settings["SWIFT_VERSION"] = SWIFT_VERSION
        else:
            settings["ALWAYS_SEARCH_USER_PATHS"] = "NO"
            settings["CLANG_ANALYZER_NONNULL"] = "YES"
            settings["CLANG_ANALYZER_NUMBER_OBJECT_CONVERSION"] = "YES_AGGRESSIVE"
            settings["CLANG_CXX_LANGUAGE_STANDARD"] = "\"gnu++20\""
            settings["CLANG_ENABLE_MODULES"] = "YES"
            settings["CLANG_ENABLE_OBJC_ARC"] = "YES"
            settings["CLANG_ENABLE_OBJC_WEAK"] = "YES"
            settings["CLANG_WARN_BLOCK_CAPTURE_AUTORELEASING"] = "YES"
            settings["CLANG_WARN_BOOL_CONVERSION"] = "YES"
            settings["CLANG_WARN_COMMA"] = "YES"
            settings["CLANG_WARN_CONSTANT_CONVERSION"] = "YES"
            settings["CLANG_WARN_DEPRECATED_OBJC_IMPLEMENTATIONS"] = "YES"
            settings["CLANG_WARN_DIRECT_OBJC_ISA_USAGE"] = "YES_ERROR"
            settings["CLANG_WARN_DOCUMENTATION_COMMENTS"] = "YES"
            settings["CLANG_WARN_EMPTY_BODY"] = "YES"
            settings["CLANG_WARN_ENUM_CONVERSION"] = "YES"
            settings["CLANG_WARN_INFINITE_RECURSION"] = "YES"
            settings["CLANG_WARN_INT_CONVERSION"] = "YES"
            settings["CLANG_WARN_NON_LITERAL_NULL_CONVERSION"] = "YES"
            settings["CLANG_WARN_OBJC_IMPLICIT_RETAIN_SELF"] = "YES"
            settings["CLANG_WARN_OBJC_LITERAL_CONVERSION"] = "YES"
            settings["CLANG_WARN_OBJC_ROOT_CLASS"] = "YES_ERROR"
            settings["CLANG_WARN_QUOTED_INCLUDE_IN_FRAMEWORK_HEADER"] = "YES"
            settings["CLANG_WARN_RANGE_LOOP_ANALYSIS"] = "YES"
            settings["CLANG_WARN_STRICT_PROTOTYPES"] = "YES"
            settings["CLANG_WARN_SUSPICIOUS_MOVE"] = "YES"
            settings["CLANG_WARN_UNGUARDED_AVAILABILITY"] = "YES_AGGRESSIVE"
            settings["CLANG_WARN_UNREACHABLE_CODE"] = "YES"
            settings["CLANG_WARN__DUPLICATE_METHOD_MATCH"] = "YES"
            settings["COPY_PHASE_STRIP"] = "NO"
            settings["ENABLE_STRICT_OBJC_MSGSEND"] = "YES"
            settings["GCC_C_LANGUAGE_STANDARD"] = "gnu17"
            settings["GCC_NO_COMMON_BLOCKS"] = "YES"
            settings["GCC_WARN_64_TO_32_BIT_CONVERSION"] = "YES"
            settings["GCC_WARN_ABOUT_RETURN_TYPE"] = "YES_ERROR"
            settings["GCC_WARN_UNDECLARED_SELECTOR"] = "YES"
            settings["GCC_WARN_UNINITIALIZED_AUTOS"] = "YES_AGGRESSIVE"
            settings["GCC_WARN_UNUSED_FUNCTION"] = "YES"
            settings["GCC_WARN_UNUSED_VARIABLE"] = "YES"
            settings["MACOSX_DEPLOYMENT_TARGET"] = DEPLOYMENT_TARGET
            settings["MTL_FAST_MATH"] = "YES"
            settings["SDKROOT"] = "macosx"
            settings["SWIFT_ACTIVE_COMPILATION_CONDITIONS"] = "DEBUG" if is_debug else "\"\""

        if is_debug:
            settings["DEBUG_INFORMATION_FORMAT"] = "dwarf"
            settings["ENABLE_TESTABILITY"] = "YES"
            settings["GCC_DYNAMIC_NO_PIC"] = "NO"
            settings["GCC_OPTIMIZATION_LEVEL"] = "0"
            settings["GCC_PREPROCESSOR_DEFINITIONS"] = "\"DEBUG=1 $(inherited)\""
            settings["MTL_ENABLE_DEBUG_INFO"] = "INCLUDE_SOURCE"
            settings["ONLY_ACTIVE_ARCH"] = "YES"
            if not is_target:
                settings["SWIFT_ACTIVE_COMPILATION_CONDITIONS"] = "DEBUG"
        else:
            settings["DEBUG_INFORMATION_FORMAT"] = "\"dwarf-with-dsym\""
            settings["ENABLE_NS_ASSERTIONS"] = "NO"
            settings["GCC_OPTIMIZATION_LEVEL"] = "s"
            settings["MTL_ENABLE_DEBUG_INFO"] = "NO"
            settings["VALIDATE_PRODUCT"] = "YES"
            if is_target:
                settings["SWIFT_OPTIMIZATION_LEVEL"] = "\"-Owholemodule\""

        return settings

    def write_build_config(uid_val, name, settings, base_xcconfig=None):
        w(f"\t\t{uid_val} /* {name} */ = {{")
        w("\t\t\tisa = XCBuildConfiguration;")
        if base_xcconfig:
            w(f"\t\t\tbaseConfigurationReference = {base_xcconfig} /* Signing.xcconfig */;")
        w("\t\t\tbuildSettings = {")
        for k, v in sorted(settings.items()):
            w(f"\t\t\t\t{k} = {v};")
        w("\t\t\t};")
        w(f"\t\t\tname = {name};")
        w("\t\t};")

    w("/* Begin XCBuildConfiguration section */")
    write_build_config(CONFIG_DEBUG_PROJECT_UID,   "Debug",   build_settings(True,  False))
    write_build_config(CONFIG_RELEASE_PROJECT_UID, "Release", build_settings(False, False))
    write_build_config(CONFIG_DEBUG_TARGET_UID,    "Debug",   build_settings(True,  True), SIGNING_XCCONFIG_UID)
    write_build_config(CONFIG_RELEASE_TARGET_UID,  "Release", build_settings(False, True), SIGNING_XCCONFIG_UID)
    w("/* End XCBuildConfiguration section */")
    w("")

    # ── XCConfigurationList
    w("/* Begin XCConfigurationList section */")
    w(f"\t\t{CONFIG_LIST_PROJECT_UID} /* Build configuration list for PBXProject \"{APP_NAME}\" */ = {{")
    w("\t\t\tisa = XCConfigurationList;")
    w("\t\t\tbuildConfigurations = (")
    w(f"\t\t\t\t{CONFIG_DEBUG_PROJECT_UID} /* Debug */,")
    w(f"\t\t\t\t{CONFIG_RELEASE_PROJECT_UID} /* Release */,")
    w("\t\t\t);")
    w("\t\t\tdefaultConfigurationIsVisible = 0;")
    w("\t\t\tdefaultConfigurationName = Release;")
    w("\t\t};")

    w(f"\t\t{CONFIG_LIST_TARGET_UID} /* Build configuration list for PBXNativeTarget \"{APP_NAME}\" */ = {{")
    w("\t\t\tisa = XCConfigurationList;")
    w("\t\t\tbuildConfigurations = (")
    w(f"\t\t\t\t{CONFIG_DEBUG_TARGET_UID} /* Debug */,")
    w(f"\t\t\t\t{CONFIG_RELEASE_TARGET_UID} /* Release */,")
    w("\t\t\t);")
    w("\t\t\tdefaultConfigurationIsVisible = 0;")
    w("\t\t\tdefaultConfigurationName = Release;")
    w("\t\t};")
    w("/* End XCConfigurationList section */")
    w("")

    # ── Close objects + root
    w("\t};")
    w(f"\trootObject = {PROJECT_UID} /* Project object */;")
    w("}")

    return "\n".join(lines)


# ── Entry point ────────────────────────────────────────────────────────────────
if __name__ == "__main__":
    os.makedirs(XCODEPROJ, exist_ok=True)
    pbxproj_path = os.path.join(XCODEPROJ, "project.pbxproj")
    content = build_pbxproj()
    with open(pbxproj_path, "w") as f:
        f.write(content)
    print(f"✅  Generated {pbxproj_path}")
    print(f"    Open with:  open {os.path.join(SOURCE_ROOT, APP_NAME + '.xcodeproj')}")
