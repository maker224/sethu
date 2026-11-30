//! Resumable, checksum-verified file and folder transfer primitives.
//!
//! A transfer is described by a manifest of relative paths. Data is sent in
//! fixed-size chunks, each on its own QUIC stream, so a dropped connection can
//! be resumed from the last acknowledged offset without restarting a file.

use serde::{Deserialize, Serialize};
use std::{
    collections::BTreeMap,
    io,
    path::{Component, Path, PathBuf},
    time::{SystemTime, UNIX_EPOCH},
};

/// 256 KiB works well with QUIC and keeps memory use bounded even for huge files.
pub const CHUNK_SIZE: usize = 256 * 1024;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct TransferId(#[serde(with = "super::identity::hex_array")] pub [u8; 16]);

impl TransferId {
    pub fn random() -> Self {
        let mut bytes = [0u8; 16];
        rand::RngCore::fill_bytes(&mut rand::thread_rng(), &mut bytes);
        Self(bytes)
    }

    pub fn to_hex(self) -> String {
        let mut out = String::with_capacity(32);
        for b in self.0 {
            out.push_str(&format!("{b:02x}"));
        }
        out
    }

    pub fn from_hex(s: &str) -> Result<Self, String> {
        let s = s.trim();
        if s.len() != 32 {
            return Err(format!("transfer id must be 32 hex chars, got {}", s.len()));
        }
        let mut bytes = [0u8; 16];
        for (i, chunk) in s.as_bytes().chunks(2).enumerate() {
            let text = std::str::from_utf8(chunk).map_err(|_| "invalid hex")?;
            bytes[i] = u8::from_str_radix(text, 16).map_err(|_| "invalid hex")?;
        }
        Ok(Self(bytes))
    }
}

impl std::fmt::Display for TransferId {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(&self.to_hex())
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ManifestEntry {
    /// Relative path using `/` separators, never absolute and never containing `..`.
    pub path: String,
    pub size: u64,
    pub is_dir: bool,
    /// CRC32 of the whole file. Zero while incomplete / for directories.
    pub checksum: u32,
}

/// Description of one file or an entire directory tree.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct FileManifest {
    pub id: TransferId,
    /// User-facing name (file name or directory name).
    pub name: String,
    pub size: u64,
    pub file_count: usize,
    pub entries: Vec<ManifestEntry>,
    pub created_ms: i64,
}

impl FileManifest {
    /// Build a manifest for a file or directory tree.
    ///
    /// Empty directories are included so the receiver can recreate the tree.
    /// Files are read once here to compute checksums; transfer streams are
    /// reopened later, which also makes resume simple.
    pub fn from_path(path: &Path) -> io::Result<Self> {
        let name = path
            .file_name()
            .map(|s| s.to_string_lossy().into_owned())
            .unwrap_or_else(|| "transfer".to_string());

        let mut entries = Vec::new();
        let mut size = 0u64;
        let mut file_count = 0usize;

        if path.is_dir() {
            visit_dir(path, Path::new(""), &mut entries, &mut size, &mut file_count)?;
        } else if path.is_file() {
            let checksum = checksum_file(path)?;
            let file_size = std::fs::metadata(path)?.len();
            size += file_size;
            file_count += 1;
            entries.push(ManifestEntry {
                path: name.clone(),
                size: file_size,
                is_dir: false,
                checksum,
            });
        } else {
            return Err(io::Error::new(
                io::ErrorKind::NotFound,
                format!("not a file or directory: {}", path.display()),
            ));
        }

        Ok(Self {
            id: TransferId::random(),
            name,
            size,
            file_count,
            entries,
            created_ms: now_ms(),
        })
    }

    pub fn total_chunks(&self) -> u64 {
        self.entries
            .iter()
            .filter(|e| !e.is_dir)
            .map(|e| e.size.div_ceil(CHUNK_SIZE as u64))
            .sum()
    }

    /// Reject a manifest whose entries could escape the destination directory.
    pub fn validate(&self) -> Result<(), String> {
        if self.entries.is_empty() {
            return Err("manifest has no entries".to_string());
        }
        if self.size > u64::MAX / 2 {
            return Err("manifest size overflows".to_string());
        }
        for entry in &self.entries {
            if safe_rel_path(&entry.path).is_none() {
                return Err(format!("unsafe path in manifest: {}", entry.path));
            }
        }
        Ok(())
    }
}

fn visit_dir(
    root: &Path,
    rel: &Path,
    entries: &mut Vec<ManifestEntry>,
    size: &mut u64,
    file_count: &mut usize,
) -> io::Result<()> {
    let abs = root.join(rel);
    let mut children: Vec<_> = std::fs::read_dir(&abs)?.filter_map(Result::ok).collect();
    children.sort_by_key(|e| e.file_name());

    for child in children {
        let name = child.file_name();
        let child_rel = rel.join(&name);
        let rel_string = child_rel.to_string_lossy().replace('\\', "/");
        let ty = child.file_type()?;
        if ty.is_dir() {
            entries.push(ManifestEntry {
                path: rel_string,
                size: 0,
                is_dir: true,
                checksum: 0,
            });
            visit_dir(root, &child_rel, entries, size, file_count)?;
        } else if ty.is_file() {
            let file_size = child.metadata()?.len();
            let checksum = checksum_file(&abs.join(&name))?;
            *size += file_size;
            *file_count += 1;
            entries.push(ManifestEntry {
                path: rel_string,
                size: file_size,
                is_dir: false,
                checksum,
            });
        }
        // Symlinks are deliberately skipped: transferring them would either
        // leak data outside the tree or create unsafe links on the receiver.
    }
    Ok(())
}

pub fn checksum_file(path: &Path) -> io::Result<u32> {
    use std::io::Read;
    let mut file = std::fs::File::open(path)?;
    let mut hasher = crc32fast::Hasher::new();
    let mut buf = vec![0u8; CHUNK_SIZE];
    loop {
        let n = file.read(&mut buf)?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
    }
    Ok(hasher.finalize())
}

pub fn checksum(data: &[u8]) -> u32 {
    let mut h = crc32fast::Hasher::new();
    h.update(data);
    h.finalize()
}

/// Normalize a manifest path for use inside a destination directory.
/// Returns `None` for absolute paths, `..`, empty components, etc.
pub fn safe_rel_path(rel: &str) -> Option<PathBuf> {
    if rel.is_empty() || rel.starts_with('/') || rel.contains('\\') {
        return None;
    }
    let mut out = PathBuf::new();
    for component in Path::new(rel).components() {
        match component {
            Component::Normal(part) => {
                if part == ".." || part == "." || part.as_encoded_bytes().is_empty() {
                    return None;
                }
                out.push(part);
            }
            _ => return None,
        }
    }
    (!out.as_os_str().is_empty()).then_some(out)
}

/// Persistent progress record for resuming an interrupted transfer.
#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct TransferProgress {
    /// Bytes received for each relative path. Directories are absent.
    pub offsets: BTreeMap<String, u64>,
    pub completed: bool,
}

impl TransferProgress {
    pub fn load_or_new(path: &Path) -> Self {
        std::fs::read(path)
            .ok()
            .and_then(|bytes| serde_json::from_slice(&bytes).ok())
            .unwrap_or_default()
    }

    pub fn save(&self, path: &Path) -> io::Result<()> {
        if let Some(parent) = path.parent() {
            std::fs::create_dir_all(parent)?;
        }
        let bytes = serde_json::to_vec_pretty(self)
            .map_err(|e| io::Error::new(io::ErrorKind::InvalidData, e))?;
        std::fs::write(path, bytes)
    }

    pub fn offset_for(&self, rel: &str) -> u64 {
        self.offsets.get(rel).copied().unwrap_or(0)
    }
}

fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn safe_paths() {
        assert!(safe_rel_path("a/b/c.txt").is_some());
        assert!(safe_rel_path("../secret").is_none());
        assert!(safe_rel_path("/etc/passwd").is_none());
        assert!(safe_rel_path("a/../b").is_none());
        assert!(safe_rel_path(r"a\b").is_none());
    }

    #[test]
    fn manifest_from_directory() {
        let dir = std::env::temp_dir().join(format!("sethu-test-{}", TransferId::random()));
        std::fs::create_dir_all(dir.join("sub")).unwrap();
        std::fs::write(dir.join("a.txt"), b"hello").unwrap();
        std::fs::write(dir.join("sub/b.txt"), vec![7u8; CHUNK_SIZE + 10]).unwrap();

        let manifest = FileManifest::from_path(&dir).unwrap();
        manifest.validate().unwrap();
        assert_eq!(manifest.file_count, 2);
        assert_eq!(manifest.total_chunks(), 3);
        assert_eq!(manifest.entries.len(), 3); // dir + 2 files

        std::fs::remove_dir_all(dir).unwrap();
    }
}
