import AppKit
// Sets a custom Finder icon so macOS doesn't add a tile behind the block.
let a = CommandLine.arguments
exit(NSWorkspace.shared.setIcon(NSImage(contentsOfFile: a[1])!, forFile: a[2]) ? 0 : 1)
