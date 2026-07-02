# cmake/sbom.cmake
#
# Provides generate_project_sbom() which, as a post-build step, collects the
# vcpkg.spdx.json files that vcpkg writes per port into
#   <vcpkg_installed_dir>/<triplet>/share/<port>/vcpkg.spdx.json
# and merges them into a single SPDX 2.3 JSON document at OUTPUT_FILE.
#
# JFrog Xray can ingest that file directly via the JFrog CLI:
#   jf rt upload build/sbom.spdx.json my-repo/
#   jf xr build-scan <build-name> <build-number>

cmake_minimum_required(VERSION 3.25)

set(_MERGE_SBOM_SCRIPT_CONTENT [==[
#!/usr/bin/env python3
"""
Collect vcpkg per-port vcpkg.spdx.json files and merge them into one
SPDX 2.3 document that JFrog Xray can scan.
"""
import json, glob, sys, os, datetime, uuid

vcpkg_installed_dir = sys.argv[1]   # …/build/vcpkg_installed
output_file         = sys.argv[2]   # build/sbom.spdx.json
project_name        = sys.argv[3]
project_version     = sys.argv[4]

# vcpkg writes one vcpkg.spdx.json per installed port under:
#   <installed>/<triplet>/share/<port>/vcpkg.spdx.json
pattern = os.path.join(vcpkg_installed_dir, "*", "share", "*", "vcpkg.spdx.json")
spdx_files = sorted(glob.glob(pattern))

if not spdx_files:
    print(f"[sbom] WARNING: no vcpkg.spdx.json files found under {vcpkg_installed_dir}")
    print(f"[sbom]   Expected pattern: {pattern}")

packages    = []
rel_entries = []
files_list  = []
seen_pkg_ids = set()
seen_file_ids = set()
pkg_counter  = 0
file_counter = 0

for path in spdx_files:
    try:
        with open(path) as f:
            port_doc = json.load(f)
    except Exception as e:
        print(f"[sbom] warning: could not read {path}: {e}")
        continue

    port_name = os.path.basename(os.path.dirname(path))  # the <port> segment

    # Pull packages, renaming IDs to avoid collisions across ports
    for pkg in port_doc.get("packages", []):
        old_id = pkg.get("SPDXID", "")
        new_id = f"SPDXRef-pkg-{port_name}-{pkg_counter}"
        pkg_counter += 1

        new_pkg = dict(pkg)
        new_pkg["SPDXID"] = new_id
        packages.append(new_pkg)
        seen_pkg_ids.add(new_id)

        # Only the port-level package (not file entries) links to the app
        if old_id == "SPDXRef-port":
            rel_entries.append({
                "spdxElementId":      "SPDXRef-Application",
                "relationshipType":   "DEPENDS_ON",
                "relatedSpdxElement": new_id
            })

    # Pull file entries
    for file_entry in port_doc.get("files", []):
        new_fid = f"SPDXRef-file-{port_name}-{file_counter}"
        file_counter += 1
        new_file = dict(file_entry)
        new_file["SPDXID"] = new_fid
        files_list.append(new_file)

# Application package at the top
app_id = "SPDXRef-Application"
packages.insert(0, {
    "SPDXID":           app_id,
    "name":             project_name,
    "versionInfo":      project_version,
    "downloadLocation": "NOASSERTION",
    "filesAnalyzed":    False,
    "licenseConcluded": "NOASSERTION",
    "licenseDeclared":  "NOASSERTION",
    "copyrightText":    "NOASSERTION"
})

now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")

doc = {
    "SPDXID":            "SPDXRef-DOCUMENT",
    "spdxVersion":       "SPDX-2.3",
    "dataLicense":       "CC0-1.0",
    "name":              f"SBOM-{project_name}-{project_version}",
    "documentNamespace": f"https://example.com/sbom/{project_name}/{project_version}/{uuid.uuid4()}",
    "creationInfo": {
        "created":  now,
        "creators": ["Tool: vcpkg", "Tool: cmake/sbom.cmake"]
    },
    "documentDescribes": [app_id],
    "packages":          packages,
    "files":             files_list,
    "relationships": [{
        "spdxElementId":      "SPDXRef-DOCUMENT",
        "relationshipType":   "DESCRIBES",
        "relatedSpdxElement": app_id
    }] + rel_entries
}

os.makedirs(os.path.dirname(os.path.abspath(output_file)), exist_ok=True)
with open(output_file, "w") as f:
    json.dump(doc, f, indent=2)

dep_count = len(rel_entries)
print(f"[sbom] Wrote {dep_count} direct dependencies ({len(packages)} packages total) to {output_file}")
]==])

function(generate_project_sbom)
    cmake_parse_arguments(ARG "" "TARGET;OUTPUT_FILE;PROJECT;VERSION;VCPKG_INSTALLED_DIR" "" ${ARGN})

    if(NOT ARG_TARGET OR NOT ARG_OUTPUT_FILE)
        message(FATAL_ERROR "generate_project_sbom: TARGET and OUTPUT_FILE are required")
    endif()

    set(_script_path "${CMAKE_BINARY_DIR}/cmake_sbom_merge.py")
    file(WRITE "${_script_path}" "${_MERGE_SBOM_SCRIPT_CONTENT}")

    # vcpkg places its installed tree inside the binary dir by default when
    # using the toolchain in manifest mode
    if(ARG_VCPKG_INSTALLED_DIR)
        set(_installed_dir "${ARG_VCPKG_INSTALLED_DIR}")
    elseif(VCPKG_INSTALLED_DIR)
        set(_installed_dir "${VCPKG_INSTALLED_DIR}")
    else()
        set(_installed_dir "${CMAKE_BINARY_DIR}/vcpkg_installed")
    endif()

    find_program(_PYTHON3_EXE NAMES python3 python REQUIRED)

    add_custom_command(
        TARGET  ${ARG_TARGET}
        POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E echo "[sbom] Generating project SBOM..."
        COMMAND "${_PYTHON3_EXE}" "${_script_path}"
                    "${_installed_dir}"
                    "${ARG_OUTPUT_FILE}"
                    "${ARG_PROJECT}"
                    "${ARG_VERSION}"
        COMMENT "Merging vcpkg SBOM files → ${ARG_OUTPUT_FILE}"
        VERBATIM
    )

    message(STATUS "SBOM: will be written to ${ARG_OUTPUT_FILE} after build")
    message(STATUS "SBOM: scanning ${_installed_dir} for vcpkg.spdx.json files")
endfunction()
