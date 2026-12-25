/// Whether [listing], the output of `ffmpeg -encoders` or `ffmpeg -decoders`,
/// has a codec named exactly [name].
///
/// Each line is a column of flags, the name, then a description, which can
/// mention other codecs: only the name counts.
bool ffmpegLists(String listing, String name) =>
    listing.split('\n').any((line) {
      final columns = line.trim().split(RegExp(r'\s+'));
      return columns.length > 1 && columns[1] == name;
    });
