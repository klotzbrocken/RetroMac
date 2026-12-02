The Windows 3.1 File Manager's icons, from Microsoft's own File Manager source, released under the
MIT licence: github.com/microsoft/winfile, src/bitmap.bmp (© Microsoft Corporation).

The bitmap's second row (16 x 16 each, on the magenta key) and its drive row (27 x 14 each) are
cut out unchanged; only the magenta became transparent. Order in the bitmap, as winfile.h and
GetDriveOffset() name it:

files   app, doc, file, readonly, dirup, folder, folderplus, folderopen, folderopenplus,
        folderopenminus, folderminus
drives  drive-cd, drive-floppy, drive-hard, drive-ram, drive-net
