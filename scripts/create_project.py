"""Regenerate the small Xcode project. No third-party project generator needed."""
from pathlib import Path

root = Path(__file__).resolve().parent.parent
project = root / 'RentalGuide.xcodeproj'
project.mkdir(exist_ok=True)
objects = []

def obj(key, text):
    objects.append(f'\t\t{key} = {{ {text} }};')

project_id = 'A00000000000000000000001'
group_id = 'A00000000000000000000002'
source_group = 'A00000000000000000000003'
products_group = 'A00000000000000000000004'
project_configs = 'A00000000000000000000005'
# Phone photo settings hold a secret, so the file is not in git. Without it, build with the feature off.
secrets = root / 'RentalGuide' / 'PhoneUploadSecrets.swift'
if not secrets.exists():
    secrets.write_text('// Not in git. Run scripts/configure_phone_upload.sh to fill these in; empty values turn phone photos off.\n'
                       'enum PhoneUploadSecrets {\n    static let address = ""\n    static let deviceKey = ""\n}\n')
files = sorted(p.name for p in (root / 'RentalGuide').glob('*.swift'))
refs = ['B' + f'{i+1:023X}' for i in range(len(files))]
for ref, name in zip(refs, files):
    obj(ref, f'isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {name}; sourceTree = "<group>";')
photo_ref = 'B000000000000000000000FF'
obj(photo_ref, 'isa = PBXFileReference; lastKnownFileType = folder; path = Photos; sourceTree = "<group>";')
video_ref = 'B000000000000000000000FE'
obj(video_ref, 'isa = PBXFileReference; lastKnownFileType = folder; path = Videos; sourceTree = "<group>";')
obj(source_group, 'isa = PBXGroup; children = (' + ','.join(refs + [photo_ref, video_ref]) + ',); path = RentalGuide; sourceTree = "<group>";')
targets = []
products = []
for number, name, platform in [(1, 'RentalGuide', 'ios'), (2, 'RentalGuideMacPreview', 'mac')]:
    prefix = f'C{number}'
    def id(n): return prefix + f'{n:022X}'
    target, product, sources, frameworks, resources, configs = [id(i) for i in range(1, 7)]
    build_refs = [id(i) for i in range(100, 100 + len(files))]
    for b, r in zip(build_refs, refs):
        obj(b, f'isa = PBXBuildFile; fileRef = {r};')
    obj(product, f'isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = {name}.app; sourceTree = BUILT_PRODUCTS_DIR;')
    obj(sources, 'isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = (' + ','.join(build_refs) + ',); runOnlyForDeploymentPostprocessing = 0;')
    obj(frameworks, 'isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0;')
    obj(id(200), f'isa = PBXBuildFile; fileRef = {photo_ref};')
    obj(id(201), f'isa = PBXBuildFile; fileRef = {video_ref};')
    obj(resources, f'isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = ({id(200)},{id(201)},); runOnlyForDeploymentPostprocessing = 0;')
    for j, config in enumerate(['Debug', 'Release']):
        settings = {
            'CODE_SIGN_STYLE': 'Automatic',
            'GENERATE_INFOPLIST_FILE': 'YES',
            'CURRENT_PROJECT_VERSION': '1',
            'MARKETING_VERSION': '0.1',
            'PRODUCT_BUNDLE_IDENTIFIER': f'com.bai.{name.lower()}',
            'PRODUCT_NAME': '"$(TARGET_NAME)"',
            'SWIFT_VERSION': '5.0',
            'ENABLE_USER_SCRIPT_SANDBOXING': 'YES',
            'INFOPLIST_KEY_CFBundleDisplayName': '"BAI Guest Guide"',
            'INFOPLIST_KEY_NSSpeechRecognitionUsageDescription': '"Make captions for guide videos on this device."',
            'SWIFT_OPTIMIZATION_LEVEL': '"-Onone"' if config == 'Debug' else '"-O"',
            'LD_RUNPATH_SEARCH_PATHS': '"$(inherited) @executable_path/Frameworks"' if platform == 'ios' else '"$(inherited) @executable_path/../Frameworks"',
        }
        if platform == 'ios':
            settings.update({
                'SDKROOT': 'iphoneos',
                'SUPPORTED_PLATFORMS': '"iphoneos iphonesimulator"',
                'IPHONEOS_DEPLOYMENT_TARGET': '15.0',
                'TARGETED_DEVICE_FAMILY': '2',
                'SUPPORTS_MACCATALYST': 'NO',
                'INFOPLIST_KEY_UIApplicationSceneManifest_Generation': 'YES',
                'INFOPLIST_KEY_UILaunchScreen_Generation': 'YES',
                'INFOPLIST_KEY_UISupportedInterfaceOrientations_iPad': '"UIInterfaceOrientationPortrait UIInterfaceOrientationPortraitUpsideDown UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight"',
                'INFOPLIST_KEY_UIRequiresFullScreen': 'NO',
                'INFOPLIST_KEY_NSCameraUsageDescription': '"Record a video guide for your guests."',
                'INFOPLIST_KEY_NSMicrophoneUsageDescription': '"Include audio in your recorded guide."',
            })
        else:
            settings.update({
                'SDKROOT': 'macosx',
                'CODE_SIGN_STYLE': 'Manual',
                'CODE_SIGN_IDENTITY': '"-"',
                'SUPPORTED_PLATFORMS': 'macosx',
                'MACOSX_DEPLOYMENT_TARGET': '13.0',
                'ENABLE_APP_SANDBOX': 'YES',
                'ENABLE_USER_SELECTED_FILES': 'readonly',
                'INFOPLIST_KEY_LSApplicationCategoryType': '"public.app-category.travel"',
            })
        obj(id(20+j), 'isa = XCBuildConfiguration; buildSettings = {' + ' '.join(f'{k} = {v};' for k,v in settings.items()) + f'}}; name = {config};')
    obj(configs, f'isa = XCConfigurationList; buildConfigurations = ({id(20)}, {id(21)},); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
    obj(target, f'isa = PBXNativeTarget; buildConfigurationList = {configs}; buildPhases = ({sources}, {frameworks}, {resources},); buildRules = (); dependencies = (); name = {name}; productName = {name}; productReference = {product}; productType = "com.apple.product-type.application";')
    targets.append(target)
    products.append(product)
    scheme_dir = project / 'xcshareddata/xcschemes'
    scheme_dir.mkdir(parents=True, exist_ok=True)
    ref = f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{target}" BuildableName="{name}.app" BlueprintName="{name}" ReferencedContainer="container:RentalGuide.xcodeproj"/>'
    (scheme_dir / f'{name}.xcscheme').write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2660" version="1.3">
 <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{ref}</BuildActionEntry></BuildActionEntries></BuildAction>
 <LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0">{ref}</BuildableProductRunnable></LaunchAction>
 <ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0">{ref}</BuildableProductRunnable></ProfileAction>
 <AnalyzeAction buildConfiguration="Debug"/>
 <ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>
''')

obj(products_group, 'isa = PBXGroup; children = (' + ','.join(products) + ',); name = Products; sourceTree = "<group>";')
obj(group_id, f'isa = PBXGroup; children = ({source_group}, {products_group},); sourceTree = "<group>";')
for i, name in enumerate(['Debug', 'Release']):
    obj(f'D0000000000000000000000{i+1}', f'isa = XCBuildConfiguration; buildSettings = {{ CLANG_ENABLE_MODULES = YES; CLANG_ENABLE_OBJC_ARC = YES; SWIFT_EMIT_LOC_STRINGS = YES; }}; name = {name};')
obj(project_configs, 'isa = XCConfigurationList; buildConfigurations = (D00000000000000000000001, D00000000000000000000002,); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
obj(project_id, f'isa = PBXProject; attributes = {{ BuildIndependentTargetsInParallel = YES; LastUpgradeCheck = 2660; }}; buildConfigurationList = {project_configs}; compatibilityVersion = "Xcode 14.0"; developmentRegion = en; hasScannedForEncodings = 0; knownRegions = (en, Base,); mainGroup = {group_id}; productRefGroup = {products_group}; projectDirPath = ""; projectRoot = ""; targets = (' + ','.join(targets) + ',);')
(project / 'project.pbxproj').write_text('// !$*UTF8*$!\n{\n archiveVersion = 1;\n classes = {};\n objectVersion = 56;\n objects = {\n' + '\n'.join(objects) + f'\n }};\n rootObject = {project_id};\n}}\n')
print(project)
