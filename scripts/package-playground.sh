#!/bin/bash
set -euo pipefail

project_dir=$(cd "$(dirname "$0")/.." && pwd)
output=${1:-$project_dir/dist/Noesis-iPad-0.6.0.zip}
case "$output" in /*) ;; *) output="$PWD/$output" ;; esac
staging=$(mktemp -d)
trap 'rm -rf "$staging"' EXIT

package="$staging/Noesis.swiftpm"
mkdir -p "$package/App"
cp "$project_dir/playground/LocalTutor.plist" "$package/"
cp "$project_dir/playground/Package.swift" "$package/Package.swift"
cp "$project_dir"/App/*.swift "$project_dir"/Sources/NoesisCore/*.swift "$package/App/"
cp -R "$project_dir/App/StudyUI" "$package/App/"
cp -R "$project_dir/App/Assets.xcassets" "$package/App/"
ditto -c -k --norsrc --keepParent "$package" "$staging/Noesis-iPad.zip"
mkdir -p "$(dirname "$output")"
mv "$staging/Noesis-iPad.zip" "$output"
printf '%s\n' "$output"
