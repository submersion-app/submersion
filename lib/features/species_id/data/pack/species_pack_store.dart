import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:equatable/equatable.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/species_id/domain/entities/pack_candidate.dart';
import 'package:submersion/features/species_id/domain/entities/pack_names.dart';
import 'package:submersion/features/species_id/domain/entities/species_pack_manifest.dart';
import 'package:submersion/features/species_id/domain/services/float16.dart';
import 'package:submersion/features/species_id/domain/services/region_grid.dart';

/// A model pack on disk, ready to load.
class InstalledPack extends Equatable {
  const InstalledPack({
    required this.manifest,
    required this.directory,
    required this.detectorPaths,
    required this.classifierPath,
    this.peopleDetectorPath,
  });

  final SpeciesPackManifest manifest;
  final String directory;

  /// One model per detector, in the manifest's order.
  final List<String> detectorPaths;
  final String classifierPath;

  /// The people detector's model (issue #5887); null when the pack has none
  /// for this engine, or its model is not on disk.
  final String? peopleDetectorPath;

  @override
  List<Object?> get props => [
    manifest,
    directory,
    detectorPaths,
    classifierPath,
    peopleDetectorPath,
  ];
}

/// An installed pack's naming tables, read into memory.
class LoadedPack {
  const LoadedPack({
    required this.pack,
    required this.candidates,
    required this.textEmbeddings,
    required this.regions,
  });

  final InstalledPack pack;
  final List<PackCandidate> candidates;
  final Float32List textEmbeddings;
  final RegionTable regions;
}

/// The installed model pack, in
/// `<application support>/species_id/pack/<pack version>/`. One version is installed at a time; a newer one replaces it
/// only once every file has verified. The pack directory is excluded from
/// device backups: it is large and can be downloaded again.
class SpeciesPackStore {
  SpeciesPackStore({
    required Future<String> Function() supportPath,
    required this.engine,
    Future<void> Function(String directory)? excludeFromBackup,
    Future<void> Function(String zipPath, String outPath)? unpack,
  }) : _supportPath = supportPath,
       _excludeFromBackup = excludeFromBackup,
       _unpack = unpack ?? _unpackOffIsolate;

  final Future<String> Function() _supportPath;

  /// The engine whose model files this device uses.
  final String engine;
  final Future<void> Function(String directory)? _excludeFromBackup;

  /// Unpacks a model zip into a folder; tests count it.
  final Future<void> Function(String zipPath, String outPath) _unpack;

  /// [unpackModelZip] off the UI isolate: a model is hundreds of megabytes.
  static Future<void> _unpackOffIsolate(String zipPath, String outPath) =>
      Isolate.run(() => unpackModelZip(zipPath, outPath));

  static const _manifestName = 'manifest.json';
  static final _log = LoggerService.forClass(SpeciesPackStore);
  static const _stagingSuffix = '.staging';

  /// Each pack folder's repair of a people model an older app left zipped,
  /// once per store, so concurrent and later reads share it.
  final Map<String, Future<void>> _peopleRepairs = {};

  /// Pack folders whose unreadable people detector block has been logged,
  /// once per store.
  final Set<String> _peopleProblemsLogged = {};

  Future<Directory> root() async =>
      Directory(p.join(await _supportPath(), 'species_id', 'pack'));

  /// Where a version's files are downloaded before it is installed. The
  /// pack folder is kept out of device backups from the first file on.
  Future<Directory> staging(String packVersion) async {
    final base = await root();
    final dir = Directory(p.join(base.path, '$packVersion$_stagingSuffix'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
      await _excludeFromBackup?.call(base.path);
    }
    return dir;
  }

  Future<InstalledPack?> installed() async {
    final base = await root();
    if (!await base.exists()) return null;
    final candidates = <Directory>[
      await for (final entity in base.list(followLinks: false))
        if (entity is Directory && !entity.path.endsWith(_stagingSuffix))
          entity,
    ];
    final modified = {
      for (final dir in candidates) dir.path: (await dir.stat()).modified,
    };
    candidates.sort((a, b) => modified[b.path]!.compareTo(modified[a.path]!));
    for (final dir in candidates) {
      final pack = await _read(dir);
      if (pack == null) continue;
      await _dropLeftAside(dir);
      return _withPeopleRepaired(pack, dir);
    }
    return null;
  }

  /// Removes a people model a diver model take set aside and never put
  /// back or deleted, because the app stopped mid-take (issue #5887): the
  /// pack runs the model its manifest lists or none, never the one set
  /// aside, and the folder would count toward its size until the next
  /// version. Left alone while a take runs in [dir], whose failure would
  /// put it back. Never throws.
  Future<void> _dropLeftAside(Directory dir) async {
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! Directory || !entity.path.endsWith(_keptSuffix)) {
          continue;
        }
        // Asked at each one: a take may begin while the folder is listed.
        if (_taking.contains(dir.path)) return;
        await entity.delete(recursive: true);
      }
    } on FileSystemException catch (e) {
      _log.warning('Could not remove a people model set aside', error: e);
    }
  }

  /// Pack folders with a diver model take under way ([adoptPeopleModel]).
  final Set<String> _taking = {};

  /// [pack] with its people model unpacked when an older app installed it
  /// and left the model zipped beside it, since it unpacks only the models
  /// it knows (issue #5887). Tried once per store; never throws.
  Future<InstalledPack> _withPeopleRepaired(
    InstalledPack pack,
    Directory dir,
  ) async {
    final config = pack.manifest.peopleDetectorFor(engine);
    if (config == null) return pack;
    final name = SpeciesPackManifest.modelFile(config.detector.file, engine);
    final zip = File(p.join(dir.path, name));
    // The zip is removed only after a good unpack, so while it is here the
    // model's folder is not to be trusted, whatever it holds: a repair cut
    // short leaves part of a model in it.
    if (!await zip.exists()) {
      // Another read may have repaired the folder after [pack] was read,
      // which then has no people model: wait for it and read again.
      final repair = _peopleRepairs[dir.path];
      if (repair == null || pack.peopleDetectorPath != null) return pack;
      await repair;
      return await _read(dir) ?? pack;
    }
    await _peopleRepairs.putIfAbsent(
      dir.path,
      () => _repairPeople(zip, pack.manifest.fileNamed(name, engine)!, dir),
    );
    final read = await _read(dir) ?? pack;
    // A repair that did not verify leaves the zip, and with it a folder no
    // zip has vouched for: no people model, rather than a stale or partial
    // one.
    if (!await zip.exists()) return read;
    return InstalledPack(
      manifest: read.manifest,
      directory: read.directory,
      detectorPaths: read.detectorPaths,
      classifierPath: read.classifierPath,
    );
  }

  /// Unpacks [zip] into the people model's folder when it is the file
  /// [entry] lists, by size and SHA-256, and removes it after. A zip that
  /// is not, or does not unpack, is left and logged.
  Future<void> _repairPeople(File zip, PackFile entry, Directory dir) async {
    final stem = p.basenameWithoutExtension(
      p.basenameWithoutExtension(zip.path),
    );
    final out = Directory(p.join(dir.path, stem));
    try {
      if (await zip.length() != entry.size ||
          (await sha256.bind(zip.openRead()).first).toString() !=
              entry.sha256) {
        _log.warning('The leftover people model is not the one listed');
        return;
      }
      await _unpackPeople(zip, out);
    } on Object catch (e) {
      _log.warning('Could not unpack the leftover people model', error: e);
    }
  }

  /// Unpacks the people model [zip] into [out] and removes the zip. It is
  /// unpacked beside [out] and renamed into place only once it holds a
  /// model, so a repair cut short never leaves part of a model where the
  /// model goes. A zip holding no model fails like one that will not
  /// unpack: the partial folder is removed and the failure rethrown.
  Future<void> _unpackPeople(File zip, Directory out) async {
    final temp = Directory('${out.path}$_unpackingSuffix');
    if (await temp.exists()) await temp.delete(recursive: true);
    try {
      await _unpack(zip.path, temp.path);
      if (await _model(temp) == null) {
        throw const PackManifestException(
          PackManifestFailure.malformed,
          'the people model zip holds no model',
        );
      }
      if (await out.exists()) await out.delete(recursive: true);
      await temp.rename(out.path);
    } on Object {
      if (await temp.exists()) await temp.delete(recursive: true);
      rethrow;
    }
    await zip.delete();
  }

  static const _unpackingSuffix = '.unpacking';

  /// Installs the version in staging, whose files the caller has verified:
  /// unpacks every model (each detector's and the classifier), writes the
  /// manifest, swaps the version into place and removes any other. A model
  /// that does not unpack in full (the disk filled) throws, and nothing is
  /// swapped in.
  Future<InstalledPack> install(SpeciesPackManifest manifest) async {
    final stage = await staging(manifest.packVersion);
    for (final kind in _modelStems(manifest)) {
      final zip = File(
        p.join(stage.path, SpeciesPackManifest.modelFile(kind, engine)),
      );
      final out = Directory(p.join(stage.path, kind));
      if (await out.exists()) await out.delete(recursive: true);
      // Plain strings into the worker: nothing else of this scope.
      final zipPath = zip.path;
      final outPath = out.path;
      try {
        await _unpack(zipPath, outPath);
      } on Object {
        if (await out.exists()) await out.delete(recursive: true);
        rethrow;
      }
      await zip.delete();
    }
    // The people model never stops a pack from installing (issue #5887).
    final people = manifest.peopleDetectorFor(engine);
    if (people != null) {
      final file = people.detector.file;
      try {
        await _unpackPeople(
          File(p.join(stage.path, SpeciesPackManifest.modelFile(file, engine))),
          Directory(p.join(stage.path, file)),
        );
      } on Object catch (e) {
        _log.warning('Could not unpack the people model', error: e);
      }
    }
    await File(
      p.join(stage.path, _manifestName),
    ).writeAsString(manifest.source, flush: true);

    final base = await root();
    final target = Directory(p.join(base.path, manifest.packVersion));
    if (await target.exists()) await target.delete(recursive: true);
    await stage.rename(target.path);
    await for (final entity in base.list(followLinks: false)) {
      if (entity is Directory && entity.path != target.path) {
        await entity.delete(recursive: true);
      }
    }
    final pack = await _read(target);
    if (pack == null) {
      throw const PackManifestException(
        PackManifestFailure.malformed,
        'the installed pack has no models',
      );
    }
    return pack;
  }

  /// Replaces [pack]'s manifest with [manifest], a republished one the
  /// installed files already satisfy (issue #4721;
  /// [SpeciesPackManifest.adoptableFrom]). Written beside it and renamed
  /// over it, so a reader sees the old manifest or the new one, never half
  /// of one.
  ///
  /// [names], a names file downloaded and verified for [manifest] (issue
  /// #5448), is moved into the pack first, so the new manifest never lists
  /// a names file the pack lacks. A manifest without one removes the pack's.
  Future<InstalledPack> adoptManifest(
    InstalledPack pack,
    SpeciesPackManifest manifest, {
    File? names,
  }) async {
    // A people model other than the one the new manifest lists is never run
    // with its numbers (issue #5887): it goes before the manifest is
    // written, so a stop between leaves no stale model under a new block.
    final peopleChanged =
        _peopleEntry(pack.manifest)?.sha256 != _peopleEntry(manifest)?.sha256;
    final oldPeople = pack.manifest.peopleDetectorFor(engine);
    if (peopleChanged && oldPeople != null) {
      final folder = Directory(p.join(pack.directory, oldPeople.detector.file));
      if (await folder.exists()) await folder.delete(recursive: true);
    }
    final namesFile = File(_namesPath(pack));
    if (names != null) await names.rename(namesFile.path);
    final target = File(p.join(pack.directory, _manifestName));
    final temp = File('${target.path}.tmp');
    try {
      await temp.writeAsString(manifest.source, flush: true);
      await temp.rename(target.path);
    } on FileSystemException {
      // Nothing half-written is left in the pack, where it would count
      // toward its size and never be cleared.
      if (await temp.exists()) await temp.delete();
      rethrow;
    }
    if (manifest.namesEntry == null && await namesFile.exists()) {
      await namesFile.delete();
    }
    return InstalledPack(
      manifest: manifest,
      directory: pack.directory,
      detectorPaths: pack.detectorPaths,
      classifierPath: pack.classifierPath,
      peopleDetectorPath:
          manifest.peopleDetectorFor(engine) == null || peopleChanged
          ? null
          : pack.peopleDetectorPath,
    );
  }

  /// This engine's people model file in [manifest], when it lists a people
  /// detector this engine runs.
  PackFile? _peopleEntry(SpeciesPackManifest manifest) {
    final people = manifest.peopleDetectorFor(engine);
    if (people == null) return null;
    return manifest.fileNamed(
      SpeciesPackManifest.modelFile(people.detector.file, engine),
      engine,
    );
  }

  /// Where the diver model [manifest] lists is downloaded beside [pack]
  /// before [adoptPeopleModel] takes it (issue #5887). Not the name the
  /// model's zip has once placed, so a partial download is never taken for
  /// it.
  String peopleModelDownloadPath(
    InstalledPack pack,
    SpeciesPackManifest manifest,
  ) {
    final people = manifest.peopleDetectorFor(engine);
    if (people == null) {
      throw ArgumentError('the manifest lists no people detector for $engine');
    }
    return p.join(
      pack.directory,
      '${SpeciesPackManifest.modelFile(people.detector.file, engine)}.download',
    );
  }

  /// Takes the diver model the diver asked for into [pack] (issue #5887):
  /// [zip], downloaded for [manifest], is checked against the size and
  /// SHA-256 it lists, [manifest] is adopted, and the model is unpacked
  /// beside the others. A zip that is not the one listed is removed and
  /// refused, and the pack keeps its manifest. A model that does not unpack
  /// throws a [FileSystemException]: the pack keeps the manifest and the
  /// model it had, and the zip waits for the next try
  /// ([peopleModelInPack]).
  Future<InstalledPack> adoptPeopleModel(
    InstalledPack pack,
    SpeciesPackManifest manifest,
    File zip,
  ) async {
    final entry = _peopleEntry(manifest);
    if (entry == null) {
      throw ArgumentError('the manifest lists no people model for $engine');
    }
    if (await zip.length() != entry.size ||
        (await sha256.bind(zip.openRead()).first).toString() != entry.sha256) {
      await zip.delete();
      throw const PackManifestException(
        PackManifestFailure.malformed,
        'the downloaded people model is not the one listed',
      );
    }
    // Marked first: a read beside the take leaves what it sets aside.
    _taking.add(pack.directory);
    try {
      return await _takePeopleModel(pack, manifest, entry, zip);
    } finally {
      _taking.remove(pack.directory);
    }
  }

  /// [adoptPeopleModel] once [zip] has checked out as [entry].
  Future<InstalledPack> _takePeopleModel(
    InstalledPack pack,
    SpeciesPackManifest manifest,
    PackFile entry,
    File zip,
  ) async {
    // The model the pack runs now is set aside rather than deleted until
    // the new one is in, so a take that fails puts it back.
    final kept = await _setPeopleAside(pack);
    final placed = p.join(pack.directory, entry.name);
    InstalledPack? adopted;
    final InstalledPack taken;
    try {
      adopted = await adoptManifest(pack, manifest);
      await zip.rename(placed);
      // Placed as an older app leaves it: the repair unpacks it, once more.
      _peopleRepairs.remove(pack.directory);
      final dir = Directory(pack.directory);
      taken = await _withPeopleRepaired(await _read(dir) ?? adopted, dir);
      // A repair that could not unpack it (a full disk) leaves the pack
      // without the model.
      if (taken.peopleDetectorPath == null) {
        throw FileSystemException('the people model would not unpack', placed);
      }
    } on Object {
      // The pack goes back to the manifest it had, so it never lists a
      // model it cannot load and no other change of the republish is
      // taken; adopting it drops whatever of the new model was unpacked.
      if (adopted != null) await adoptManifest(adopted, pack.manifest);
      // The zip waits where a download leaves it: under the model's own
      // name it would shadow the model put back ([_withPeopleRepaired]).
      final left = File(placed);
      if (await left.exists()) {
        await left.rename(peopleModelDownloadPath(pack, manifest));
      }
      if (kept != null) await kept.aside.rename(kept.home);
      rethrow;
    }
    // The new model is in: the old one goes, and a failure to delete it
    // only leaves it for the next take ([_setPeopleAside]).
    if (kept != null) {
      try {
        await kept.aside.delete(recursive: true);
      } on FileSystemException catch (e) {
        _log.warning('Could not remove the replaced people model', error: e);
      }
    }
    return taken;
  }

  /// Moves [pack]'s people model folder aside while a new model is taken,
  /// replacing one a take cut short left there; null when the pack runs no
  /// people model.
  Future<({Directory aside, String home})?> _setPeopleAside(
    InstalledPack pack,
  ) async {
    final people = pack.manifest.peopleDetectorFor(engine);
    if (people == null) return null;
    final home = p.join(pack.directory, people.detector.file);
    // One a take cut short left goes first, whether or not a model is home:
    // a take stopped just after setting its model aside left none there.
    final aside = Directory('$home$_keptSuffix');
    if (await aside.exists()) await aside.delete(recursive: true);
    final folder = Directory(home);
    if (pack.peopleDetectorPath == null || !await folder.exists()) return null;
    return (aside: await folder.rename(aside.path), home: home);
  }

  static const _keptSuffix = '.kept';

  /// The people model's zip a take whose unpack failed left in [pack]'s
  /// folder, where a download of it ends, so a retry need not download it
  /// again; null when there is none, or only part of one (a download cut
  /// short, which the next download carries on). [adoptPeopleModel] checks
  /// it as it would a download.
  File? peopleModelInPack(InstalledPack pack, SpeciesPackManifest manifest) {
    final entry = _peopleEntry(manifest);
    if (entry == null) return null;
    final zip = File(peopleModelDownloadPath(pack, manifest));
    return zip.existsSync() && zip.lengthSync() == entry.size ? zip : null;
  }

  /// Where a names file for [pack] is downloaded before
  /// [adoptManifest] moves it in.
  String namesDownloadPath(InstalledPack pack) =>
      '${_namesPath(pack)}.download';

  String _namesPath(InstalledPack pack) =>
      p.join(pack.directory, SpeciesPackManifest.namesFile);

  /// Whether [pack]'s names file is on disk as its manifest lists it, by
  /// size and SHA-256: one missing, damaged or of another manifest counts
  /// as absent, so a check downloads it again. Never throws.
  Future<bool> hasNames(InstalledPack pack) async {
    try {
      return await _listedNames(pack) != null;
    } on Object catch (e) {
      _log.warning('Could not read the pack names', error: e);
      return false;
    }
  }

  /// [pack]'s names in the app's other languages (issue #5448). None when
  /// its manifest lists no names file, or the file on disk is not the one
  /// it lists (by size and SHA-256: one left behind, or moved in for a
  /// manifest whose write then failed), or it is missing or broken: names
  /// are a nicety, and the pack still names crops in English. Never throws.
  Future<PackNames> readNames(InstalledPack pack) async {
    try {
      final bytes = await _listedNames(pack);
      if (bytes == null) return PackNames.empty;
      return parsePackNames(utf8.decode(bytes));
    } on Object catch (e) {
      _log.warning('Could not read the pack names', error: e);
      return PackNames.empty;
    }
  }

  /// The bytes of [pack]'s names file when it is the one its manifest
  /// lists; null without a listed file, or with a file that is not it.
  Future<Uint8List?> _listedNames(InstalledPack pack) async {
    final entry = pack.manifest.namesEntry;
    if (entry == null) return null;
    final file = File(_namesPath(pack));
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    return bytes.length == entry.size &&
            sha256.convert(bytes).toString() == entry.sha256
        ? bytes
        : null;
  }

  /// [pack]'s candidates, without the rest of [load].
  Future<List<PackCandidate>> readCandidates(InstalledPack pack) async =>
      parseCandidates(
        await File(
          p.join(pack.directory, SpeciesPackManifest.candidatesFile),
        ).readAsString(),
      );

  Future<LoadedPack> load(InstalledPack pack) async {
    final dir = pack.directory;
    final manifest = pack.manifest;
    final candidates = await readCandidates(pack);
    final embeddings = decodeFloat16(
      await File(
        p.join(dir, SpeciesPackManifest.textEmbeddingsFile),
      ).readAsBytes(),
    );
    if (embeddings.length !=
        candidates.length * manifest.classifier.embeddingSize) {
      throw const PackManifestException(
        PackManifestFailure.malformed,
        'text embeddings do not fit the candidates',
      );
    }
    final grid = RegionGrid(cellDegrees: manifest.region.cellDegrees);
    final RegionTable regions;
    try {
      regions = RegionTable(
        grid: grid,
        bits: await File(
          p.join(dir, SpeciesPackManifest.regionsFile),
        ).readAsBytes(),
        candidateCount: candidates.length,
      );
    } on ArgumentError {
      throw const PackManifestException(
        PackManifestFailure.malformed,
        'the region table does not fit the candidates',
      );
    }
    return LoadedPack(
      pack: pack,
      candidates: candidates,
      textEmbeddings: embeddings,
      regions: regions,
    );
  }

  Future<void> remove() async {
    final base = await root();
    if (await base.exists()) await base.delete(recursive: true);
  }

  Future<int> sizeBytes() async {
    final base = await root();
    if (!await base.exists()) return 0;
    var total = 0;
    await for (final entity in base.list(recursive: true, followLinks: false)) {
      if (entity is File) total += await entity.length();
    }
    return total;
  }

  Future<InstalledPack?> _read(Directory dir) async {
    final manifestFile = File(p.join(dir.path, _manifestName));
    if (!await manifestFile.exists()) return null;
    final SpeciesPackManifest manifest;
    try {
      manifest = SpeciesPackManifest.parse(await manifestFile.readAsString());
    } on PackManifestException {
      return null;
    }
    final problem = manifest.peopleDetectorProblem;
    if (problem != null && _peopleProblemsLogged.add(dir.path)) {
      _log.warning(
        'The pack\'s people detector block cannot be read: $problem',
      );
    }
    final detectors = <String>[];
    for (final detector in manifest.detectors) {
      final path = await _model(Directory(p.join(dir.path, detector.file)));
      if (path == null) return null;
      detectors.add(path);
    }
    final classifier = await _model(
      Directory(p.join(dir.path, SpeciesPackManifest.classifierStem)),
    );
    if (classifier == null) return null;
    final people = manifest.peopleDetectorFor(engine);
    return InstalledPack(
      manifest: manifest,
      directory: dir.path,
      detectorPaths: List.unmodifiable(detectors),
      classifierPath: classifier,
      peopleDetectorPath: people == null
          ? null
          : await _model(Directory(p.join(dir.path, people.detector.file))),
    );
  }

  /// The folder (and zip) stem of every model the pack carries.
  static List<String> _modelStems(SpeciesPackManifest manifest) => [
    for (final detector in manifest.detectors) detector.file,
    SpeciesPackManifest.classifierStem,
  ];

  /// The model inside an unpacked folder: a compiled Core ML model when one
  /// was made beside the package, else an ONNX model, else the package or
  /// file as unpacked.
  static Future<String?> _model(Directory dir) async {
    if (!await dir.exists()) return null;
    final names = [
      await for (final entity in dir.list(followLinks: false))
        if (!p.basename(entity.path).startsWith('.')) entity.path,
    ]..sort();
    if (names.isEmpty) return null;
    for (final path in names) {
      if (path.endsWith('.mlmodelc')) return path;
    }
    // An ONNX model may keep its weights in a data file beside it.
    for (final path in names) {
      if (path.endsWith('.onnx')) return path;
    }
    return names.first;
  }
}

/// Unpacks the model zip at [zipPath] into [outPath], checking each file
/// against the size the zip records. Synchronous: run it on another
/// isolate.
///
/// Throws [PackManifestException] for an entry that would land outside
/// [outPath] or a file that did not unpack in full, and lets a
/// [FileSystemException] (a full disk) through rather than swallowing it.
void unpackModelZip(String zipPath, String outPath) {
  final input = InputFileStream(zipPath);
  try {
    final archive = ZipDecoder().decodeStream(input);
    final root = p.normalize(p.absolute(outPath));
    for (final entry in archive) {
      final target = p.normalize(p.join(root, entry.name));
      if (!p.isWithin(root, target)) {
        throw const PackManifestException(
          PackManifestFailure.malformed,
          'a model file would land outside its folder',
        );
      }
      if (!entry.isFile) {
        Directory(target).createSync(recursive: true);
        continue;
      }
      File(target).parent.createSync(recursive: true);
      final output = OutputFileStream(target);
      try {
        entry.writeContent(output);
      } finally {
        output.closeSync();
      }
      if (File(target).lengthSync() != entry.size) {
        throw PackManifestException(
          PackManifestFailure.malformed,
          '${entry.name} did not unpack in full',
        );
      }
    }
  } finally {
    input.closeSync();
  }
}
