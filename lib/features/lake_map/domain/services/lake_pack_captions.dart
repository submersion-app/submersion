/// Captions for lake pack sources (issue #1511), from the manifest: each
/// source names its survey and licence holder, and new lakes may bring new
/// ones. Filled by LakePackSource when it reads a manifest; read by the
/// bathymetry provenance captions.
final Map<String, String> lakePackSourceCaptions = {};
