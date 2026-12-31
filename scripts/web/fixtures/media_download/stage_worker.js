// Writes the asked number of MiB to a file in private storage through a sync
// access handle, the one write path every supported browser has.
onmessage = async (event) => {
  try {
    const root = await navigator.storage.getDirectory();
    const folder = await root.getDirectoryHandle('submersion-download-tmp', {create: true});
    const file = await folder.getFileHandle('staged', {create: true});
    const access = await file.createSyncAccessHandle();
    access.truncate(0);
    const piece = new Uint8Array(1024 * 1024).fill(7);
    for (let i = 0; i < event.data; i++) access.write(piece, {at: i * piece.length});
    access.flush();
    access.close();
    postMessage({});
  } catch (error) {
    postMessage({error: String(error)});
  }
};
