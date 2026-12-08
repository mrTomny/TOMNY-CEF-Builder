# Version management — target design

Discovery from official CEF metadata and upstream Git refs is planned. A display version must resolve to immutable CEF commit, compatible Chromium revision, depot_tools revision, toolchain requirements and effective configuration; never guess compatibility from major version alone.

Plans are separate from live state. The prepared planner allows manual revision and directories but does not download or change active builds. Validate paths, reject overlap with protected workspaces and distinguish output/cache roots. Cache reuse must preserve correctness and toolchain compatibility.

Workspace identity includes source revisions, architecture, configuration, patch set and toolchain fingerprint. Lock each workspace against concurrent writers. Do not automatically apply existing locale/MIDL workarounds to unrelated revisions. Version changes create or explicitly select isolated workspaces; no silent checkout in an active build.
