#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Extracts a .zip archive into destination (created if missing).
/// Supports stored (method 0) and deflated (method 8) entries, which covers
/// macOS Finder / `zip` archives of the mockup resource pack.
BOOL WCUnzipFile(NSString *zipPath, NSString *destination, NSError * _Nullable * _Nullable error);

/// Extracts a .deb (ar container) payload into destination (created if missing).
/// Supports data.tar, data.tar.gz, data.tar.xz and data.tar.lzma payloads;
/// other compressions (zstd/bzip2) fail with an explicit message.
BOOL WCExtractDebFile(NSString *debPath, NSString *destination, NSError * _Nullable * _Nullable error);

NS_ASSUME_NONNULL_END
