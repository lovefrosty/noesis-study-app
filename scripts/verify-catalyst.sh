#!/bin/bash
# Build the iPad controllers against the Mac Catalyst SDK and exercise them
# with fixture data in named bundles. A physical Apple Pencil is a separate check.
set -euo pipefail
cd "$(dirname "$0")/.."
sdk=$(xcrun --sdk macosx --show-sdk-path)
sdk=$(cd "$sdk" && pwd -P)
support="$sdk/System/iOSSupport"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
flags=(-swift-version 5 -target arm64-apple-ios18.0-macabi -sdk "$sdk"
  -Fsystem "$support/System/Library/Frameworks" -I "$support/usr/include"
  -L "$support/usr/lib" -L "$support/usr/lib/swift" -module-cache-path "${NOESIS_QA_MODULE_CACHE:-$scratch/cache}")
# Some CLT installations include two identical system module maps. Mask the
# duplicate only for this compiler invocation, leaving the toolchain untouched.
includes="$(xcode-select -p)/usr/include/swift"
if [[ -f "$includes/bridging.modulemap" && -f "$includes/module.modulemap" ]] &&
   cmp -s <(sed '/^\/\//d' "$includes/bridging.modulemap") <(sed '/^\/\//d' "$includes/module.modulemap"); then
  touch "$scratch/empty"
  python3 - "$includes" "$scratch" <<'PY'
import json, pathlib, sys
inc, temp = map(pathlib.Path, sys.argv[1:])
(temp/'vfs.json').write_text(json.dumps({'version':0,'roots':[{'type':'file','name':str(inc/'module.modulemap'),'external-contents':str(temp/'empty')}]}))
PY
  flags+=(-vfsoverlay "$scratch/vfs.json" -Xcc -ivfsoverlay -Xcc "$scratch/vfs.json")
fi
swiftc -typecheck "${flags[@]}" App/*.swift Sources/NoesisCore/*.swift
controllers=(App/DraftStore.swift App/InkCodec.swift App/StudyCapture.swift)
checks=(StudyInkCheck WorkspaceCheck LibraryCheck)
if [[ -n "${NOESIS_LIVE_INVITE:-}" ]]; then checks+=(LiveTutorCheck); fi
for check in "${checks[@]}"; do
  bundle="$scratch/$check.app/Contents"
  mkdir -p "$bundle/MacOS" "$bundle/Resources"
  cp -R App/StudyUI "$bundle/Resources/"
  python3 - "$bundle" "$check" <<'PY'
import pathlib, plistlib, sys
folder, name = sys.argv[1:]
(pathlib.Path(folder)/'Info.plist').write_bytes(plistlib.dumps(dict(
 CFBundleIdentifier='app.noesis.qa.'+name.lower(),CFBundleName=name,CFBundleExecutable=name,
 NSLocalNetworkUsageDescription='Verify a user-selected private tutor relay.',
 CFBundleVersion='2',CFBundlePackageType='APPL',UIDeviceFamily=[2])))
PY
  if [[ "$check" == "WorkspaceCheck" ]]; then
    flags+=(-D NOESIS_UI_QA)
    controllers+=(App/StudyAppearance.swift App/NoesisApp.swift App/LocalLibrary.swift App/TutorConnection.swift App/StudyVoice.swift App/StudyWorkspace.swift App/PencilBoardController.swift)
  fi
  swiftc "${flags[@]}" "${controllers[@]}" Sources/NoesisCore/*.swift "Tests/Native/$check.swift" -o "$bundle/MacOS/$check"
  codesign -s - --force "$scratch/$check.app"
  if [[ "$check" == WorkspaceCheck && -n "${NOESIS_QA_SCREENSHOTS:-}" ]]; then
    for layout in landscape portrait narrow large-type; do
      NOESIS_QA_LAYOUT="$layout" NOESIS_QA_SCREENSHOTS="$NOESIS_QA_SCREENSHOTS/$layout" "$bundle/MacOS/$check"
    done
  else
    "$bundle/MacOS/$check"
  fi
done
