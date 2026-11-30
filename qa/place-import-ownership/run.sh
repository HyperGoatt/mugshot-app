#!/bin/bash
set -euo pipefail
repo_root="$(cd "$(dirname "$0")/../.." && pwd)"
task_build="$(mktemp -d "${TMPDIR:-/tmp}/mugshot-place-import.XXXXXX")"
trap 'rm -rf "$task_build"' EXIT
xcrun swiftc -emit-module -emit-library -module-name Supabase \
  "$repo_root/qa/place-import-ownership/SupabaseStub.swift" \
  -o "$task_build/libSupabase.dylib" -emit-module-path "$task_build/Supabase.swiftmodule"
xcrun swiftc -parse-as-library -I "$task_build" -L "$task_build" -lSupabase \
  -Xlinker -rpath -Xlinker "$task_build" \
  "$repo_root/testMugshot/Models/Cafe.swift" \
  "$repo_root/testMugshot/Models/SupabaseCafe.swift" \
  "$repo_root/testMugshot/Models/PendingPlaceImport.swift" \
  "$repo_root/testMugshot/Services/PendingPlaceImportCoordinator.swift" \
  "$repo_root/qa/place-import-ownership/Fixtures.swift" \
  "$repo_root/qa/place-import-ownership/Check.swift" \
  -o "$task_build/check"
"$task_build/check"
